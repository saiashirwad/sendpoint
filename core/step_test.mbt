/// Sendpoint v2 pure state-machine tests.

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
  assert_eq(fx, [@core.Save, @core.Save])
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

test "hybrid voice: hold >= 250ms stops on release and shows 1.2s VoicePreview" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L),
    @core.SpeakUp(now_ms=1300L),
    @core.Final(take=1, "hello there"),
  ])
  assert_eq(w.stacks[0], [{ quote: "sel", body: "hello there" }])
  assert_eq(
    w.mode,
    @core.VoicePreview(@core.Draft::new(quote="sel", body="hello there"), preview_id=1),
  )
  assert_eq(
    fx,
    [
      @core.MicStart(take=1),
      @core.MicStop(take=1, quote="sel"),
      @core.Save,
      @core.ExpirePreview(1),
    ],
  )

  let (done, _) = run([@core.PreviewElapsed(1)], start=w)
  assert_eq(done.mode, @core.Idle)
}

test "hybrid voice: tap < 250ms latches until second tap" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L),
    @core.SpeakUp(now_ms=1120L),
  ])
  assert_eq(fx, [@core.MicStart(take=1)])
  assert_eq(
    w.mode,
    @core.Recording(@core.Draft::new(quote="sel"), save=true, latched=true, down_ms=1000L),
  )

  let (done, more) = run([
    @core.SpeakDown(selection="", now_ms=2000L),
    @core.SpeakUp(now_ms=2080L),
    @core.Final(take=1, "said"),
  ], start=w)
  assert_eq(
    more,
    [@core.MicStop(take=1, quote="sel"), @core.Save, @core.ExpirePreview(1)],
  )
  assert_eq(done.stacks[0], [{ quote: "sel", body: "said" }])
  assert_eq(
    done.mode,
    @core.VoicePreview(@core.Draft::new(quote="sel", body="said"), preview_id=1),
  )
}

test "EditVoicePreview pops saved note back into Drafting without duplicating" {
  let (w1, _) = run([
    @core.SpeakDown(selection="sel", now_ms=100L),
    @core.SpeakUp(now_ms=500L),
    @core.Final(take=1, "typo text"),
  ])
  assert_eq(w1.stacks[0].length(), 1)

  let (w2, fx2) = run([
    @core.EditVoicePreview,
    @core.Edit("fixed text"),
    @core.Commit,
  ], start=w1)
  assert_eq(w2.mode, @core.Idle)
  assert_eq(w2.stacks[0], [{ quote: "sel", body: "fixed text" }])
  assert_eq(fx2, [@core.Save, @core.Save])
}

test "speaking into an open card appends and keeps it open" {
  let (w, fx) = run([
    @core.Capture(selection="q"),
    @core.Edit("typed"),
    @core.SpeakDown(selection="ignored", now_ms=0L),
    @core.SpeakUp(now_ms=400L),
    @core.Final(take=1, "hello there"),
  ])
  assert_eq(w.mode, @core.Drafting(@core.Draft::new(quote="q", body="typed hello there")))
  assert_true(w.stacks[0].is_empty())
  assert_eq(fx, [@core.MicStart(take=1), @core.MicStop(take=1, quote="q")])
}

test "hearing nothing shows a brief notice, saves nothing, then closes" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=0L),
    @core.SpeakUp(now_ms=400L),
    @core.Final(take=1, " "),
  ])
  assert_eq(w.mode, @core.Notice("Nothing recorded", notice_id=1))
  assert_true(w.stacks[0].is_empty())
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, quote="sel"),
    @core.ExpirePreview(1),
  ])
  let (closed, _) = @core.step(w, @core.PreviewElapsed(1))
  assert_eq(closed.mode, @core.Idle)
}

test "hearing nothing while typing keeps the draft open" {
  let (w, _) = run([
    @core.Capture(selection="q"),
    @core.Edit("typed"),
    @core.SpeakDown(selection="ignored", now_ms=0L),
    @core.SpeakUp(now_ms=400L),
    @core.Final(take=1, " "),
  ])
  assert_eq(w.mode, @core.Drafting(@core.Draft::new(quote="q", body="typed")))
}

test "speaking before the model is ready opens the card for typing" {
  let (w, fx) = run([
    @core.VoiceChanged(@core.Downloading(42)),
    @core.SpeakDown(selection="sel", now_ms=0L),
    @core.SpeakUp(now_ms=400L),
  ], start=@core.World::new())
  assert_eq(w.voice, @core.Downloading(42))
  assert_eq(w.mode, @core.Drafting(@core.Draft::new(quote="sel", body="")))
  assert_true(fx.is_empty())

  let (later, more) = run([
    @core.VoiceChanged(@core.Ready),
    @core.SpeakDown(selection="", now_ms=100L),
  ], start=w)
  assert_eq(
    later.mode,
    @core.Recording(@core.Draft::new(quote="sel"), save=false, latched=false, down_ms=100L),
  )
  assert_eq(more, [@core.MicStart(take=1)])
}

test "stale speech results are ignored" {
  let (w, fx) = run([
    @core.SpeakDown(selection="", now_ms=0L),
    @core.Cancel,
    @core.SpeakDown(selection="", now_ms=500L),
    @core.Final(take=1, "old"),
    @core.Final(take=2, "new"),
  ])
  assert_eq(w.stacks[0], [{ quote: "", body: "new" }])
  assert_eq(
    fx,
    [
      @core.MicStart(take=1),
      @core.MicCancel,
      @core.MicStart(take=2),
      @core.Save,
      @core.ExpirePreview(1),
    ],
  )
}

test "Cancel during Transcribing emits MicCancel and ignores stale Final" {
  let (w, fx) = run([
    @core.SpeakDown(selection="", now_ms=0L),
    @core.SpeakUp(now_ms=400L),
    @core.Cancel,
    @core.Final(take=1, "late transcription"),
  ])
  assert_eq(fx, [@core.MicStart(take=1), @core.MicStop(take=1, quote=""), @core.MicCancel])
  assert_eq(w.mode, @core.Idle)
  assert_true(w.stacks[0].is_empty())
}

test "invalid transitions are no-ops" {
  let start = @core.World::new()
  let events : Array[@core.Event] = [
    @core.Commit,
    @core.Cancel,
    @core.Edit("x"),
    @core.SpeakUp(now_ms=500L),
    @core.Final(take=0, "x"),
    @core.Select(9),
    @core.Select(-1),
    @core.Paste,
    @core.UndoPaste,
  ]
  for e in events {
    let (w, fx) = run([e], start=start)
    assert_eq(w, start)
    assert_true(fx.is_empty())
  }
}

test "paste shows PasteToast, archives notes, and UndoPaste restores them" {
  let notes1 : Array[@core.Note] = [{ quote: "a\n\nb", body: "one" }, { quote: "", body: "two" }]
  let notes2 : Array[@core.Note] = [{ quote: "", body: "keep" }]
  let start = @core.World::new(stacks=[notes1, notes2, [], []], prompts=["Review:", "", "", ""])

  let (w, fx) = run([@core.Paste], start=start)
  assert_eq(
    fx,
    [
      @core.PasteText("Review:\n\n> a\n>\n> b\n\none\n\n---\n\ntwo"),
      @core.Save,
      @core.ExpireToast(1),
    ],
  )
  assert_true(w.stacks[0].is_empty())
  assert_eq(w.stacks[1].length(), 1)
  assert_eq(w.mode, @core.PasteToast({ stack: 0, notes: notes1 }, toast_id=1))

  let (restored, undo_fx) = run([@core.UndoPaste], start=w)
  assert_eq(restored.stacks[0], notes1)
  assert_true(restored.paste_archive is None)
  assert_eq(restored.mode, @core.Idle)
  assert_eq(undo_fx, [@core.Save])
}

test "paste is blocked while drafting" {
  let start = @core.World::new(stacks=[[{ quote: "", body: "x" }], [], [], []])
  let (w, fx) = run([@core.Capture(selection=""), @core.Paste], start=start)
  assert_true(fx.is_empty())
  assert_eq(w.stacks[0].length(), 1)
}

test "detach and reattach excerpt" {
  let (w1, _) = run([
    @core.Capture(selection="let x = 1"),
    @core.DetachExcerpt,
  ])
  assert_eq(w1.mode, @core.Drafting(@core.Draft::new(quote="", body="", detached_quote="let x = 1")))

  let (w2, _) = run([@core.Quoted("stray")], start=w1)
  assert_eq(w2.mode, w1.mode)

  let (w3, _) = run([@core.ReattachExcerpt, @core.Edit("note"), @core.Commit], start=w2)
  assert_eq(w3.stacks[0], [{ quote: "let x = 1", body: "note" }])
}

test "inline stack drawer toggle, edit, delete, rename, and prompt" {
  let start = run([
    @core.Capture(selection="q1"),
    @core.Edit("first"),
    @core.Commit,
  ]).0

  let (w1, fx1) = run([
    @core.ToggleDrawer,
    @core.RenameStack("Reading"),
    @core.SetStackPrompt("Please review:"),
    @core.EditNote(index=0, body="first edited"),
    @core.Edit("second"),
    @core.Commit,
  ], start=start)

  assert_eq(w1.panel_view, @core.StackDrawer)
  assert_eq(w1.config.names[0], "Reading")
  assert_eq(w1.prompts[0], "Please review:")
  assert_eq(w1.stacks[0], [
    { quote: "q1", body: "first edited" },
    { quote: "", body: "second" },
  ])
  assert_eq(fx1, [@core.Save, @core.SaveConfig, @core.Save, @core.Save, @core.Save])

  let (w2, fx2) = run([@core.DeleteNote(index=0), @core.Cancel], start=w1)
  assert_eq(w2.stacks[0], [{ quote: "", body: "second" }])
  assert_eq(w2.panel_view, @core.Capture)
  assert_eq(fx2, [@core.Save])
}

test "config format_config and parse_config round-trip" {
  let cfg = @core.Config::default()
    .with_name(0, "Inbox")
    .with_key(1, @core.parse_shortcut("opt+space"))
  let cfg2 = { ..cfg, voice_model: "Qwen/Qwen3-ASR-0.6B" }
  assert_eq(@core.parse_config(@core.format_config(cfg2)), cfg2)
}

test "SetShortcut clears duplicates and emits BindKeys + SaveConfig" {
  let note_key = @core.Config::default().keys[0]
  let (w1, fx1) = run([@core.SetShortcut(@core.Action::Speak, note_key)])
  assert_eq(w1.config.keys[1], note_key)
  assert_true(w1.config.keys[0] is None)
  assert_eq(fx1, [@core.BindKeys, @core.SaveConfig])

  let (w2, fx2) = run([@core.SetVoiceModel("Qwen/Qwen3-ASR-0.6B")], start=w1)
  assert_eq(w2.config.voice_model, "Qwen/Qwen3-ASR-0.6B")
  assert_eq(fx2, [@core.ReloadVoiceModel("Qwen/Qwen3-ASR-0.6B"), @core.SaveConfig])
}

test "stack document prompt and notes round-trip" {
  let notes : Array[@core.Note] = [
    { quote: "line one\n\n  indented", body: "thought\n\nsecond paragraph" },
    { quote: "", body: "just a body" },
    { quote: "just a quote", body: "" },
  ]
  let doc = @core.stack_document(name="Ideas", notes=notes, prompt="Line 1\nLine 2")
  let (p, parsed) = @core.parse_stack_document_full(doc)
  assert_eq(p, "Line 1\nLine 2")
  assert_eq(parsed, notes)
}
