/// Step and core logic tests ported from Swift and extended.

fn ready() -> @core.World {
  let w = @core.World::new()
  { ..w, voice: @core.Ready }
}

fn run(events : Array[@core.Event], start? : @core.World) -> (@core.World, Array[@core.Effect]) {
  let start = match start {
    Some(s) => s
    None => ready()
  }
  let mut w = start
  let effects : Array[@core.Effect] = []
  for e in events {
    let (next_w, fx) = @core.step(w, e)
    w = next_w
    for f in fx {
      effects.push(f)
    }
  }
  (w, effects)
}

test "typed note lands in active stack" {
  let (w, fx) = run([
    @core.Select(2),
    @core.Capture(selection="quoted"),
    @core.Edit("thought"),
    @core.Commit,
  ])
  assert_eq(w.mode, @core.Idle)
  assert_eq(w.stacks[2], [{ quote: "quoted", body: "thought" }])
  assert_eq(fx, [@core.Save, @core.ExpireReadout(1), @core.Save])
}

test "switching stack while drafting moves the destination" {
  let (w, _) = run([
    @core.Capture(selection="q"),
    @core.Select(3),
    @core.Edit("b"),
    @core.Commit,
  ])
  assert_true(w.stacks[0].is_empty())
  assert_eq(w.stacks[3], [{ quote: "q", body: "b" }])
}

test "late selection fills an empty quote but never replaces one" {
  let (w, _) = run([
    @core.Capture(selection=""),
    @core.Edit("b"),
    @core.Quoted("late"),
    @core.Quoted("later"),
    @core.Commit,
  ])
  assert_eq(w.stacks[0], [{ quote: "late", body: "b" }])
  let (idle, _) = run([@core.Quoted("stray")])
  assert_eq(idle.mode, @core.Idle)
}

test "empty note is dropped" {
  let (w, fx) = run([
    @core.Capture(selection="  "),
    @core.Edit("\n"),
    @core.Commit,
  ])
  assert_true(w.stacks[0].is_empty())
  assert_true(fx.is_empty())
}

fn tap_mode() -> @core.World {
  let w = ready()
  { ..w, config: { ..w.config, voice: @core.VoiceMode::Tap } }
}

test "hold talks while down and saves on release" {
  let (_, _) = run([
    @core.SpeakDown(selection="sel"),
    @core.Final(take=1, "hel"),
  ])
  let (w2, fx2) = run([
    @core.SpeakDown(selection="sel"),
    @core.SpeakUp,
    @core.Final(take=1, "hello there"),
  ])
  assert_eq(w2.mode, @core.Idle)
  assert_eq(w2.stacks[0], [{ quote: "sel", body: "hello there" }])
  assert_eq(fx2, [@core.MicStart(take=1), @core.MicStop(take=1, quote="sel"), @core.Save])
}

test "tap starts and the next tap stops and saves" {
  let (w, fx) = run([@core.SpeakDown(selection="sel"), @core.SpeakUp], start=tap_mode())
  assert_eq(fx, [@core.MicStart(take=1)])
  assert_eq(w.mode, @core.Recording(@core.Draft::new(quote="sel", body=""), save=true))

  let (done, more) = run([@core.SpeakDown(selection=""), @core.SpeakUp, @core.Final(take=1, "said")], start=w)
  assert_eq(more, [@core.MicStop(take=1, quote="sel"), @core.Save])
  assert_eq(done.mode, @core.Idle)
  assert_eq(done.stacks[0], [{ quote: "sel", body: "said" }])
}

test "speaking into an open card appends and keeps it open" {
  let (w, fx) = run([
    @core.Capture(selection="q"),
    @core.Edit("typed"),
    @core.SpeakDown(selection="ignored"),
    @core.SpeakUp,
    @core.Final(take=1, "hello there"),
  ])
  assert_eq(w.mode, @core.Drafting(@core.Draft::new(quote="q", body="typed hello there")))
  assert_true(w.stacks[0].is_empty())
  assert_eq(fx, [@core.MicStart(take=1), @core.MicStop(take=1, quote="q")])
}

test "hearing nothing leaves the card open instead of saving" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel"),
    @core.SpeakUp,
    @core.Final(take=1, " "),
  ])
  assert_eq(w.mode, @core.Drafting(@core.Draft::new(quote="sel", body="")))
  assert_true(w.stacks[0].is_empty())
  assert_eq(fx, [@core.MicStart(take=1), @core.MicStop(take=1, quote="sel")])
}

test "speaking before the model is in opens the card for typing" {
  let (w, fx) = run([
    @core.VoiceChanged(@core.Downloading(42)),
    @core.SpeakDown(selection="sel"),
    @core.SpeakUp,
    @core.SpeakDown(selection=""),
  ], start=@core.World::new())
  assert_eq(w.voice, @core.Downloading(42))
  assert_eq(w.mode, @core.Drafting(@core.Draft::new(quote="sel", body="")))
  assert_true(fx.is_empty())

  let (later, more) = run([@core.VoiceChanged(@core.Ready), @core.SpeakDown(selection="")], start=w)
  assert_eq(later.mode, @core.Recording(@core.Draft::new(quote="sel", body=""), save=false))
  assert_eq(more, [@core.MicStart(take=1)])
}

test "voice mode comes from config" {
  assert_eq(@core.parse_config("[voice]\nmode = \"tap\"").voice, @core.VoiceMode::Tap)
  assert_eq(@core.parse_config("[voice]\nmode = \"toggle\"").problems.length() == 0, false)
}

test "stale speech results are ignored" {
  let (w, fx) = run([
    @core.SpeakDown(selection=""),
    @core.Cancel,
    @core.SpeakDown(selection=""),
    @core.Final(take=1, "old"),
    @core.Final(take=2, "new"),
  ])
  assert_eq(w.stacks[0], [{ quote: "", body: "new" }])
  assert_eq(fx, [@core.MicStart(take=1), @core.MicCancel, @core.MicStart(take=2), @core.Save])
}

test "results after cancel do nothing" {
  let (w, _) = run([
    @core.SpeakDown(selection=""),
    @core.Cancel,
    @core.Final(take=1, "late"),
  ])
  assert_eq(w.mode, @core.Idle)
  assert_true(w.stacks[0].is_empty())
}

test "invalid transitions are no-ops" {
  let start = @core.World::new()
  let events : Array[@core.Event] = [
    @core.Commit,
    @core.Cancel,
    @core.Edit("x"),
    @core.SpeakUp,
    @core.Final(take=0, "x"),
    @core.Select(9),
    @core.Select(-1),
    @core.Paste,
  ]
  for e in events {
    let (w, fx) = run([e], start=start)
    assert_eq(w, start)
    assert_true(fx.is_empty())
  }
}

test "edits are ignored while listening" {
  let (w, _) = run([
    @core.SpeakDown(selection=""),
    @core.Edit("x"),
    @core.Commit,
  ])
  assert_eq(w.mode, @core.Recording(@core.Draft::new(quote="", body=""), save=true))
}

test "paste composes and clears only the active stack" {
  let start = @core.World::new()
  let notes1 : Array[@core.Note] = [{ quote: "a\n\nb", body: "one" }, { quote: "", body: "two" }]
  let notes2 : Array[@core.Note] = [{ quote: "", body: "keep" }]
  start.stacks[0] = notes1
  start.stacks[1] = notes2
  let (w, fx) = run([@core.Paste], start=start)
  assert_eq(fx, [@core.PasteText("> a\n>\n> b\n\none\n\n---\n\ntwo"), @core.Save])
  assert_true(w.stacks[0].is_empty())
  assert_eq(w.stacks[1].length(), 1)
}

test "paste is blocked while drafting" {
  let start = @core.World::new()
  let notes1 : Array[@core.Note] = [{ quote: "", body: "x" }]
  start.stacks[0] = notes1
  let (w, fx) = run([@core.Capture(selection=""), @core.Paste], start=start)
  assert_true(fx.is_empty())
  assert_eq(w.stacks[0].length(), 1)
}

test "default config file parses to the built-in defaults" {
  assert_eq(@core.parse_config(@core.default_config_text), @core.Config::default())
}

test "config reads keys names and card" {
  let c = @core.parse_config(
    "[keys]\nnote = \"ctrl+shift+n\"   # comment\npaste = \"\"\n[stacks]\n2 = \"Papers # to read\"\n[card]\nlines = 99\nopacity = 0.5\n"
  )
  assert_eq(c.keys[@core.Action::Note.index()], Some(@core.Shortcut::{ code: 45, mods: 4608 }))
  assert_true(c.keys[@core.Action::Paste.index()] is None)
  assert_eq(c.names[1], "Papers # to read")
  assert_eq(c.lines, 12)
  assert_eq(c.opacity, 0.5)
  assert_true(c.problems.length() == 0)
}

test "config reports mistakes and keeps defaults" {
  let c = @core.parse_config(
    "stray = 1\n[keys]\nnote = \"g\"\nspeak = \"cmd+banana\"\nnope = \"cmd+x\"\n[stacks]\n5 = \"too many\"\n[card]\nlines = lots\n"
  )
  assert_eq(c.keys, @core.Config::default().keys)
  assert_eq(c.problems.length(), 6)
}

test "duplicate shortcut turns the later action off" {
  let c = @core.parse_config("[keys]\nopen = \"cmd+g\"")
  assert_eq(c.keys[@core.Action::Note.index()], Some(@core.Shortcut::{ code: 5, mods: 256 }))
  assert_true(c.keys[@core.Action::Open.index()] is None)
  assert_eq(c.problems.length(), 1)
}

test "shortcut labels" {
  assert_eq(@core.shortcut_label(@core.parse_shortcut("cmd+ctrl+v").unwrap()), "⌃⌘V")
  assert_eq(@core.shortcut_label(@core.parse_shortcut("opt+space").unwrap()), "⌥Space")
  assert_true(@core.parse_shortcut("shift+a") is None)
}

test "configure rebinds only when keys change" {
  let cfg = @core.Config::default().with_name(0, "Inbox")
  let (w, fx) = run([@core.Configure(cfg)])
  assert_eq(w.config.names[0], "Inbox")
  assert_true(fx.is_empty())

  let cfg_keys = @core.Config::default().with_key(0, None)
  let (_, more) = run([@core.Configure(cfg_keys)])
  assert_eq(more, [@core.BindKeys])
}

test "open shows the active stack when idle" {
  let res1 = run([@core.Select(2), @core.Open])
  assert_eq(res1.1, [@core.Save, @core.ExpireReadout(1), @core.OpenStack(2)])
  let res2 = run([@core.Capture(selection=""), @core.Open])
  assert_true(res2.1.is_empty())
}

test "stack document has name and paste body" {
  let notes : Array[@core.Note] = [{ quote: "q", body: "b" }]
  assert_eq(@core.stack_document(name="Ideas", notes=[]), "# Ideas\n\n_No notes yet._\n")
  assert_eq(@core.stack_document(name="Ideas", notes=notes), "# Ideas\n\n> q\n\nb\n")
}

test "switching stacks flashes the readout until its own timer ends" {
  let (w, fx) = run([@core.Select(1), @core.Select(1), @core.ReadoutElapsed(1)])
  assert_eq(w.active, 1)
  assert_eq(fx, [@core.Save, @core.ExpireReadout(1), @core.ExpireReadout(2)])
  assert_eq(w.readout, Some(2))
  let (w2, _) = run([@core.Select(1), @core.ReadoutElapsed(1)])
  assert_true(w2.readout is None)
}

test "the card hides the readout and switching from it shows none" {
  let (w, _) = run([@core.Select(1), @core.Capture(selection="q")])
  assert_true(w.readout is None)
  let (drafting, fx) = run([@core.Capture(selection="q"), @core.Select(2)])
  assert_true(drafting.readout is None)
  assert_eq(fx, [@core.Save])
}

test "stack files read back to their notes" {
  let notes : Array[@core.Note] = [
    { quote: "line one\n\n  indented", body: "thought\n\nsecond paragraph" },
    { quote: "", body: "just a body" },
    { quote: "just a quote", body: "" },
  ]
  assert_eq(@core.parse_stack_document(@core.stack_document(name="Ideas", notes=notes)), notes)
  assert_true(@core.parse_stack_document(@core.stack_document(name="Ideas", notes=[])).is_empty())
  assert_true(@core.parse_stack_document("").is_empty())
}

test "deleting a note from the file drops it from the stack" {
  let text =
    #|# Ideas
    #|
    #|> kept
    #|
    #|---
    #|
    #|---
    #|> also kept
    #|and its body
  let expected : Array[@core.Note] = [{ quote: "kept", body: "" }, { quote: "also kept", body: "and its body" }]
  assert_eq(@core.parse_stack_document(text), expected)
}

test "an edited file replaces its stack and writes nothing" {
  let start = run([@core.Capture(selection="a"), @core.Commit, @core.Capture(selection="b"), @core.Commit]).0
  let replacement : Array[@core.Note] = [{ quote: "b", body: "" }]
  let (w, fx) = run([@core.Edited(stack=0, replacement)], start=start)
  assert_eq(w.stacks[0], replacement)
  assert_true(fx.is_empty())
  let (_, more_fx) = run([@core.Edited(stack=0, w.stacks[0])], start=w)
  assert_true(more_fx.is_empty())
}

test "clear empties the current stack without pasting" {
  let start = @core.World::new()
  start.stacks[0] = [{ quote: "a", body: "one" }]
  start.stacks[1] = [{ quote: "b", body: "two" }]
  let (w, fx) = run([@core.Clear], start=start)
  assert_eq(fx, [@core.Save])
  assert_true(w.stacks[0].is_empty())
  assert_eq(w.stacks[1].length(), 1)
  let (_, fx_empty) = run([@core.Clear])
  assert_true(fx_empty.is_empty())
}

// Additional specific required tests:
test "MicStop forwarding a late quoted passage as quote context when SpeakUp fires" {
  let (w, fx) = run([
    @core.SpeakDown(selection=""),
    @core.Quoted("SQLite WAL .shm"),
    @core.SpeakUp,
  ])
  assert_eq(fx, [@core.MicStart(take=1), @core.MicStop(take=1, quote="SQLite WAL .shm")])
  assert_eq(w.mode, @core.Transcribing(@core.Draft::new(quote="SQLite WAL .shm", body=""), save=true))
}

test "Cancel during Transcribing emitting MicCancel and ignoring a subsequent Final for the cancelled take" {
  let (w, fx) = run([
    @core.SpeakDown(selection=""),
    @core.SpeakUp, // now Transcribing
    @core.Cancel,
    @core.Final(take=1, "late transcription"),
  ])
  assert_eq(fx, [@core.MicStart(take=1), @core.MicStop(take=1, quote=""), @core.MicCancel])
  assert_eq(w.mode, @core.Idle)
  assert_true(w.stacks[0].is_empty())
}

test "export preamble single-line and multiline prepending while leaving stack_document round-trips untouched" {
  let cfg_single = @core.parse_config("[export]\npreamble = \"Preamble text\"")
  assert_eq(cfg_single.preamble, "Preamble text")

  let cfg_multi = @core.parse_config(
    "[export]\npreamble = \"\"\"\nLine one\nLine two\n\"\"\"\n"
  )
  assert_eq(cfg_multi.preamble, "Line one\nLine two")

  let notes : Array[@core.Note] = [{ quote: "q", body: "b" }]
  let exported = @core.export_markdown("Preamble text", notes)
  assert_eq(exported, "Preamble text\n\n> q\n\nb")

  let doc = @core.stack_document(name="Test", notes=notes)
  let parsed = @core.parse_stack_document(doc)
  assert_eq(parsed, notes)
}

test "voice model change emitting ReloadVoiceModel" {
  let cfg1 = @core.parse_config("[voice]\nmodel = \"custom-model\"")
  let (w, fx) = run([@core.Configure(cfg1)])
  assert_eq(fx, [@core.ReloadVoiceModel("custom-model")])
  assert_eq(w.config.voice_model, "custom-model")
}

test "parse_config default_config_text equals Config default" {
  assert_eq(@core.parse_config(@core.default_config_text), @core.Config::default())
}
