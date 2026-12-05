///|
/// Sendpoint pure state-machine snapshot tests.

///|
fn ready() -> @core.World {
  { ..@core.World::default(), voice: @core.Ready, }
}

///|
fn stack_id(i : Int32) -> @core.StackId {
  @core.StackId::from_int(i).unwrap()
}

///|
fn run(
  events : Array[@core.Event],
  start? : @core.World,
) -> (@core.World, Array[@core.Effect]) {
  let mut w = match start {
    Some(s) => s
    None => ready()
  }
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

///|
test "typed note lands in active stack" {
  let (w, fx) = run([
    @core.Select(stack_id(2)),
    @core.Capture(selection="quoted"),
    @core.Edit("thought"),
    @core.Commit,
  ])
  debug_inspect(
    (w.mode, w.stack(stack_id(2)).notes, fx),
    content=(
      #|(Idle, [{ quote: "quoted", body: "thought" }], [Save, Save])
    ),
  )
}

///|
test "switching stack while drafting moves the destination" {
  let (w, _) = run([
    @core.Capture(selection="q"),
    @core.Select(stack_id(3)),
    @core.Edit("b"),
    @core.Commit,
  ])
  debug_inspect(
    (w.stack(stack_id(0)).notes, w.stack(stack_id(3)).notes),
    content=(
      #|([], [{ quote: "q", body: "b" }])
    ),
  )
}

///|
test "late selection fills an empty quote but never replaces one" {
  let (w, _) = run([
    @core.Capture(selection=""),
    @core.Edit("b"),
    @core.Quoted("late"),
    @core.Quoted("later"),
    @core.Commit,
  ])
  debug_inspect(
    w.stack(stack_id(0)).notes,
    content=(
      #|[{ quote: "late", body: "b" }]
    ),
  )
}

///|
test "stray Quoted while idle is ignored" {
  let (idle, fx) = run([@core.Quoted("stray")])
  debug_inspect(
    (idle.mode, fx),
    content=(
      #|(Idle, [])
    ),
  )
}

///|
test "empty note is dropped" {
  let (w, fx) = run([
    @core.Capture(selection="  "),
    @core.Edit("\n"),
    @core.Commit,
  ])
  debug_inspect(
    (w.stack(stack_id(0)).notes, fx),
    content=(
      #|([], [])
    ),
  )
}

///|
test "hybrid voice: hold >= 250ms stops on release and shows VoicePreview" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L),
    @core.SpeakUp(now_ms=1300L),
    @core.Final(take=1, "hello there"),
  ])
  debug_inspect(
    (w.mode, w.stack(stack_id(0)).notes, fx),
    content=(
      #|(
      #|  VoicePreview(
      #|    { quote: "sel", detached_quote: "", body: "hello there" },
      #|    preview_id=1,
      #|  ),
      #|  [{ quote: "sel", body: "hello there" }],
      #|  [
      #|    MicStart(take=1),
      #|    MicStop(take=1, quote="sel"),
      #|    Save,
      #|    ExpirePreview(1),
      #|  ],
      #|)
    ),
  )
}

///|
test "VoicePreview closes when PreviewElapsed matches" {
  let (w, _) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L),
    @core.SpeakUp(now_ms=1300L),
    @core.Final(take=1, "hello there"),
  ])
  let (stale, _) = run([@core.PreviewElapsed(99)], start=w)
  let (done, _) = run([@core.PreviewElapsed(1)], start=stale)
  debug_inspect(
    (stale.mode, done.mode),
    content=(
      #|(
      #|  VoicePreview(
      #|    { quote: "sel", detached_quote: "", body: "hello there" },
      #|    preview_id=1,
      #|  ),
      #|  Idle,
      #|)
    ),
  )
}

///|
test "hybrid voice: tap < 250ms latches until second tap" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L),
    @core.SpeakUp(now_ms=1120L),
  ])
  debug_inspect(
    (w.mode, fx),
    content=(
      #|(
      #|  Recording(
      #|    { quote: "sel", detached_quote: "", body: "" },
      #|    save=true,
      #|    latched=true,
      #|    down_ms=1000,
      #|  ),
      #|  [MicStart(take=1)],
      #|)
    ),
  )
  let (done, more) = run(
    [
      @core.SpeakDown(selection="", now_ms=2000L),
      @core.SpeakUp(now_ms=2080L),
      @core.Final(take=1, "said"),
    ],
    start=w,
  )
  debug_inspect(
    (done.mode, done.stack(stack_id(0)).notes, more),
    content=(
      #|(
      #|  VoicePreview(
      #|    { quote: "sel", detached_quote: "", body: "said" },
      #|    preview_id=1,
      #|  ),
      #|  [{ quote: "sel", body: "said" }],
      #|  [MicStop(take=1, quote="sel"), Save, ExpirePreview(1)],
      #|)
    ),
  )
}

///|
test "EditVoicePreview pops saved note back into Drafting without duplicating" {
  let (w1, _) = run([
    @core.SpeakDown(selection="sel", now_ms=100L),
    @core.SpeakUp(now_ms=500L),
    @core.Final(take=1, "typo text"),
  ])
  let (w2, fx2) = run(
    [@core.EditVoicePreview, @core.Edit("fixed text"), @core.Commit],
    start=w1,
  )
  debug_inspect(
    (w2.mode, w2.stack(stack_id(0)).notes, fx2),
    content=(
      #|(Idle, [{ quote: "sel", body: "fixed text" }], [Save, Save])
    ),
  )
}

///|
test "speaking into an open card appends and keeps it open" {
  let (w, fx) = run([
    @core.Capture(selection="q"),
    @core.Edit("typed"),
    @core.SpeakDown(selection="ignored", now_ms=0L),
    @core.SpeakUp(now_ms=400L),
    @core.Final(take=1, "hello there"),
  ])
  debug_inspect(
    (w.mode, w.stack(stack_id(0)).notes, fx),
    content=(
      #|(
      #|  Drafting(
      #|    { quote: "q", detached_quote: "", body: "typed hello there" },
      #|    view=Capture,
      #|  ),
      #|  [],
      #|  [MicStart(take=1), MicStop(take=1, quote="q")],
      #|)
    ),
  )
}

///|
test "hearing nothing shows a brief notice, saves nothing, then closes" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=0L),
    @core.SpeakUp(now_ms=400L),
    @core.Final(take=1, " "),
  ])
  let (closed, _) = @core.step(w, @core.PreviewElapsed(1))
  debug_inspect(
    (w.mode, w.stack(stack_id(0)).notes, fx, closed.mode),
    content=(
      #|(
      #|  Notice("Nothing recorded", notice_id=1),
      #|  [],
      #|  [MicStart(take=1), MicStop(take=1, quote="sel"), ExpirePreview(1)],
      #|  Idle,
      #|)
    ),
  )
}

///|
test "hearing nothing while typing keeps the draft open" {
  let (w, _) = run([
    @core.Capture(selection="q"),
    @core.Edit("typed"),
    @core.SpeakDown(selection="ignored", now_ms=0L),
    @core.SpeakUp(now_ms=400L),
    @core.Final(take=1, " "),
  ])
  debug_inspect(
    w.mode,
    content=(
      #|Drafting(
      #|  { quote: "q", detached_quote: "", body: "typed" },
      #|  view=Capture,
      #|)
    ),
  )
}

///|
test "speaking before the model is ready enters VoiceSetup and auto-records on Ready" {
  let (w0, fx0) = run(
    [@core.SpeakDown(selection="sel", now_ms=0L)],
    start=@core.World::default(),
  )
  let (w1, fx1) = run(
    [@core.VoiceChanged(@core.Downloading(42)), @core.SpeakUp(now_ms=400L)],
    start=w0,
  )
  let (later, more) = run([@core.VoiceChanged(@core.Ready)], start=w1)
  debug_inspect(
    (w0.voice, fx0, w1.voice, w1.mode, fx1, later.mode, more),
    content=(
      #|(
      #|  Preparing,
      #|  [ReloadVoiceModel("parakeet-unified-en-0.6b-int8")],
      #|  Downloading(42),
      #|  VoiceSetup({ quote: "sel", detached_quote: "", body: "" }, save=true),
      #|  [],
      #|  Recording(
      #|    { quote: "sel", detached_quote: "", body: "" },
      #|    save=true,
      #|    latched=true,
      #|    down_ms=0,
      #|  ),
      #|  [MicStart(take=1)],
      #|)
    ),
  )
}

///|
test "VoiceSetup supports RetryVoice and switching to typing" {
  let (w0, _) = run(
    [
      @core.SpeakDown(selection="q", now_ms=0L),
      @core.VoiceChanged(@core.Unavailable("Offline")),
    ],
    start=@core.World::default(),
  )
  let (w1, fx1) = run([@core.RetryVoice], start=w0)
  let (w2, fx2) = run([@core.EditVoiceSetup], start=w1)
  assert_eq(w1.voice, @core.Preparing)
  assert_eq(fx1, [@core.ReloadVoiceModel("parakeet-unified-en-0.6b-int8")])
  assert_eq(
    w2.mode,
    @core.Drafting(@core.Draft::new(quote="q"), view=@core.Capture),
  )
  assert_eq(fx2, [])
}

///|
test "stale speech results are ignored" {
  let (w, fx) = run([
    @core.SpeakDown(selection="", now_ms=0L),
    @core.Cancel,
    @core.SpeakDown(selection="", now_ms=500L),
    @core.Final(take=1, "old"),
    @core.Final(take=2, "new"),
  ])
  debug_inspect(
    (w.stack(stack_id(0)).notes, fx),
    content=(
      #|(
      #|  [{ quote: "", body: "new" }],
      #|  [
      #|    MicStart(take=1),
      #|    MicCancel,
      #|    MicStart(take=2),
      #|    Save,
      #|    ExpirePreview(1),
      #|  ],
      #|)
    ),
  )
}

///|
test "Cancel during Transcribing emits MicCancel and ignores stale Final" {
  let (w, fx) = run([
    @core.SpeakDown(selection="", now_ms=0L),
    @core.SpeakUp(now_ms=400L),
    @core.Cancel,
    @core.Final(take=1, "late transcription"),
  ])
  debug_inspect(
    (w.mode, w.stack(stack_id(0)).notes, fx),
    content=(
      #|(Idle, [], [MicStart(take=1), MicStop(take=1, quote=""), MicCancel])
    ),
  )
}

///|
test "MeterTick samples during Recording and resets on Final" {
  let (w1, _) = run([
    @core.SpeakDown(selection="", now_ms=0L),
    @core.MeterTick(0.2),
    @core.MeterTick(0.6),
    @core.MeterTick(0.4),
    @core.MeterTick(0.8),
  ])
  let (w2, _) = run([@core.SpeakUp(now_ms=400L)], start=w1)
  let (w3, _) = run([@core.Final(take=1, "ok")], start=w2)
  debug_inspect(
    (w1.meter, w2.meter, w3.meter),
    content=(
      #|(
      #|  { levels: [0.6, 0.8], ticks: 4 },
      #|  { levels: [0.6, 0.8], ticks: 4 },
      #|  { levels: [], ticks: 0 },
      #|)
    ),
  )
}

///|
test "invalid transitions are no-ops" {
  let start = @core.World::default()
  let events : Array[@core.Event] = [
    @core.Commit,
    @core.Cancel,
    @core.Edit("x"),
    @core.SpeakUp(now_ms=500L),
    @core.Final(take=0, "x"),
    @core.Paste,
    @core.UndoPaste,
  ]
  for e in events {
    let (w, fx) = run([e], start~)
    assert_eq(w, start)
    assert_true(fx.is_empty())
  }
  assert_true(@core.StackId::from_int(-1) is None)
  assert_true(@core.StackId::from_int(9) is None)
}

///|
test "paste shows PasteToast, archives notes, and UndoPaste restores them" {
  let notes1 : Array[@core.Note] = [
    { quote: "a\n\nb", body: "one", },
    { quote: "", body: "two", },
  ]
  let notes2 : Array[@core.Note] = [{ quote: "", body: "keep", }]
  let start = @core.World::default()
    .with_stack(stack_id(0), fn(s) {
      { ..s, notes: notes1, prompt: "Review:", }
    })
    .with_stack(stack_id(1), fn(s) { { ..s, notes: notes2, } })
  let (w, fx) = run([@core.Paste], start~)
  let (restored, undo_fx) = run([@core.UndoPaste], start=w)
  debug_inspect(
    (
      w.mode,
      w.stack(stack_id(0)).notes,
      w.stack(stack_id(1)).notes,
      fx,
      restored.mode,
      restored.stack(stack_id(0)).notes,
      undo_fx,
    ),
    content=(
      #|(
      #|  PasteToast(
      #|    {
      #|      stack: StackId(0),
      #|      notes: [{ quote: "a\n\nb", body: "one" }, { quote: "", body: "two" }],
      #|    },
      #|    toast_id=1,
      #|  ),
      #|  [],
      #|  [{ quote: "", body: "keep" }],
      #|  [
      #|    PasteText("Review:\n\n> a\n>\n> b\n\none\n\n---\n\ntwo"),
      #|    Save,
      #|    ExpireToast(1),
      #|  ],
      #|  Idle,
      #|  [{ quote: "a\n\nb", body: "one" }, { quote: "", body: "two" }],
      #|  [Save],
      #|)
    ),
  )
}

///|
test "paste is blocked while drafting" {
  let start = @core.World::default().with_stack(stack_id(0), fn(s) {
    s.push_note({ quote: "", body: "x", })
  })
  let (w, fx) = run([@core.Capture(selection=""), @core.Paste], start~)
  debug_inspect(
    (w.stack(stack_id(0)).notes.length(), fx),
    content=(
      #|(1, [])
    ),
  )
}

///|
test "detach and reattach excerpt" {
  let (w1, _) = run([@core.Capture(selection="let x = 1"), @core.DetachExcerpt])
  let (w2, _) = run([@core.Quoted("stray")], start=w1)
  let (w3, _) = run(
    [@core.ReattachExcerpt, @core.Edit("note"), @core.Commit],
    start=w2,
  )
  debug_inspect(
    (w1.mode, w2.mode == w1.mode, w3.stack(stack_id(0)).notes),
    content=(
      #|(
      #|  Drafting(
      #|    { quote: "", detached_quote: "let x = 1", body: "" },
      #|    view=Capture,
      #|  ),
      #|  true,
      #|  [{ quote: "let x = 1", body: "note" }],
      #|)
    ),
  )
}

///|
test "inline stack drawer toggle, edit, delete, rename, and prompt" {
  let start = run([
      @core.Capture(selection="q1"),
      @core.Edit("first"),
      @core.Commit,
    ]).0
  let (w1, fx1) = run(
    [
      @core.ToggleDrawer,
      @core.RenameStack("Reading"),
      @core.SetStackPrompt("Please review:"),
      @core.EditNote(index=0, body="first edited"),
      @core.Edit("second"),
      @core.Commit,
    ],
    start~,
  )
  let (w2, fx2) = run([@core.DeleteNote(index=0), @core.Cancel], start=w1)
  debug_inspect(
    (
      w1.mode.panel_view(),
      w1.active_stack().name,
      w1.active_stack().prompt,
      w1.active_stack().notes,
      fx1,
      w2.active_stack().notes,
      w2.mode,
      fx2,
    ),
    content=(
      #|(
      #|  StackDrawer,
      #|  "Reading",
      #|  "Please review:",
      #|  [{ quote: "q1", body: "first edited" }, { quote: "", body: "second" }],
      #|  [Save, SaveConfig, Save, Save, Save],
      #|  [{ quote: "", body: "second" }],
      #|  Idle,
      #|  [Save],
      #|)
    ),
  )
}

///|
test "Cancel in StackDrawer preserves an active draft and Paste works in StackDrawer" {
  let start = run([
      @core.Capture(selection="q1"),
      @core.Edit("first"),
      @core.Commit,
    ]).0
  let (returned, _) = run(
    [
      @core.Capture(selection="q2"),
      @core.Edit("unsaved"),
      @core.ToggleDrawer,
      @core.Cancel,
    ],
    start~,
  )
  assert_eq(
    returned.mode,
    @core.Drafting(
      @core.Draft::new(quote="q2", body="unsaved"),
      view=@core.Capture,
    ),
  )
  let (pasted, paste_fx) = run([@core.ToggleDrawer, @core.Paste], start~)
  assert_true(pasted.active_stack().notes.is_empty())
  assert_true(pasted.mode is @core.PasteToast(_, ..))
  assert_eq(paste_fx, [
    @core.PasteText("> q1\n\nfirst"),
    @core.Save,
    @core.ExpireToast(1),
  ])
}

///|
test "SetShortcut clears duplicates and emits BindKeys + SaveConfig" {
  let note_key = @core.Config::default().keys[0]
  let (w1, fx1) = run([@core.SetShortcut(@core.Action::Speak, note_key)])
  let (w2, fx2) = run([@core.SetVoiceModel("qwen3-asr-0.6b-int8")], start=w1)
  debug_inspect(
    (w1.config.keys[0], w1.config.keys[1], fx1, w2.config.voice_model, fx2),
    content=(
      #|(
      #|  None,
      #|  Some({ code: 45, mods: Mods(4352) }),
      #|  [BindKeys, SaveConfig],
      #|  "qwen3-asr-0.6b-int8",
      #|  [ReloadVoiceModel("qwen3-asr-0.6b-int8"), SaveConfig],
      #|)
    ),
  )
}

///|
test "annotate with voice ready records, transcribes, and saves markdown image" {
  let start : @core.World = { ..@core.World::default(), voice: @core.Ready, }
  let (w1, fx1) = run([@core.AnnotateStart], start~)
  assert_eq(w1.mode, @core.Annotating(recording=true))
  assert_eq(fx1, [@core.AnnotateBegin, @core.MicStart(take=1)])

  let img = "/tmp/sendpoint-test.png"
  let (w2, fx2) = run([@core.AnnotateFinish(image_path=img)], start=w1)
  assert_eq(w2.mode, @core.AnnotateTranscribing(image_path=img))
  assert_eq(fx2, [@core.MicStop(take=1, quote="")])

  let (w3, fx3) = run([@core.Final(take=1, "Align this button")], start=w2)
  assert_eq(w3.active_stack().notes, [
    {
      quote: "",
      body: "Align this button\n\n![Annotation](/tmp/sendpoint-test.png)",
    },
  ])
  assert_eq(w3.mode, @core.Idle)
  assert_eq(fx3, [@core.Save])
}

///|
test "annotate saves image even when silent or voice not ready" {
  let ready : @core.World = { ..@core.World::default(), voice: @core.Ready, }
  let (w1, _) = run(
    [
      @core.AnnotateStart,
      @core.AnnotateFinish(image_path="/tmp/silent.png"),
      @core.Final(take=1, "   "),
    ],
    start=ready,
  )
  assert_eq(w1.active_stack().notes, [
    { quote: "", body: "![Annotation](/tmp/silent.png)", },
  ])

  let (w2, fx2) = run([@core.AnnotateStart], start=@core.World::default())
  assert_eq(w2.mode, @core.Annotating(recording=false))
  assert_eq(fx2, [@core.AnnotateBegin])
  let (w3, fx3) = run(
    [@core.AnnotateFinish(image_path="/tmp/no-voice.png")],
    start=w2,
  )
  assert_eq(w3.active_stack().notes, [
    { quote: "", body: "![Annotation](/tmp/no-voice.png)", },
  ])
  assert_eq(w3.mode, @core.Idle)
  assert_eq(fx3, [@core.Save])
}

///|
test "annotate cancel and error clean up mic and overlay" {
  let ready : @core.World = { ..@core.World::default(), voice: @core.Ready, }
  let (w1, fx1) = run([@core.AnnotateStart, @core.Cancel], start=ready)
  assert_eq(w1.mode, @core.Idle)
  assert_eq(fx1, [
    @core.AnnotateBegin,
    @core.MicStart(take=1),
    @core.AnnotateEnd,
    @core.MicCancel,
  ])

  let (w2, fx2) = run(
    [@core.AnnotateStart, @core.AnnotateError("Enable Screen Recording")],
    start=ready,
  )
  assert_eq(w2.mode, @core.Notice("Enable Screen Recording", notice_id=1))
  assert_eq(fx2, [
    @core.AnnotateBegin,
    @core.MicStart(take=1),
    @core.MicCancel,
    @core.ExpirePreview(1),
  ])
}

///|
test "annotate key tap/hold forwards AnnotateKeyEvent and preserves contact-sheet markdown" {
  let ready : @core.World = { ..@core.World::default(), voice: @core.Ready, }
  let (w1, fx1) = run(
    [
      @core.AnnotateKey(down=true),
      @core.AnnotateKey(down=false),
      @core.AnnotateKey(down=true),
    ],
    start=ready,
  )
  assert_eq(w1.mode, @core.Annotating(recording=true))
  assert_eq(fx1, [
    @core.AnnotateBegin,
    @core.MicStart(take=1),
    @core.AnnotateKeyEvent(down=false),
    @core.AnnotateKeyEvent(down=true),
  ])

  let timeline = "Contact sheet: /tmp/sheet.png\n- #1 (0:00) [clicked] — /tmp/frame-01.png\n- #2 (0:03) [marked] — /tmp/frame-02.png"
  let (w2, _) = run(
    [
      @core.AnnotateFinish(image_path=timeline),
      @core.Final(take=1, "Fix the layout jump"),
    ],
    start=w1,
  )
  assert_eq(w2.active_stack().notes, [
    { quote: "", body: "Fix the layout jump\n\n\{timeline}", },
  ])
}
