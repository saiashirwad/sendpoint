///|
/// Sendpoint pure state-machine tests.

///|
fn ready() -> @core.World {
  { ..@core.World::default(), voice: @core.Ready, }
}

///|
fn stack_id(i : Int32) -> @core.StackId {
  @core.StackId::from_int(i).unwrap()
}

///|
/// The notes without the ids they were given.
fn contents(notes : Array[@core.Note]) -> Array[@core.Note] {
  notes.map(n => { ..n, id: 0L, })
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
test "typed note lands in active queue" {
  let (w, fx) = run([
    @core.Select(stack_id(2)),
    @core.Capture(selection="quoted", aim=Off),
    @core.Edit("thought"),
    @core.Commit,
  ])
  assert_eq(w.mode, @core.Idle)
  assert_eq(contents(w.stack(stack_id(2)).notes), [
    @core.Note::new(anchor=Passage("quoted"), body="thought"),
  ])
  assert_eq(fx, [@core.Save])
}

///|
test "switching queue while drafting moves the destination" {
  let (w, _) = run([
    @core.Capture(selection="q", aim=Off),
    @core.Select(stack_id(3)),
    @core.Edit("b"),
    @core.Commit,
  ])
  assert_eq(contents(w.stack(stack_id(0)).notes), [])
  assert_eq(contents(w.stack(stack_id(3)).notes), [
    @core.Note::new(anchor=Passage("q"), body="b"),
  ])
}

///|
test "late selection fills an empty quote but never replaces one" {
  let (w, _) = run([
    @core.Capture(selection="", aim=Off),
    @core.Edit("b"),
    @core.Quoted("late"),
    @core.Quoted("later"),
    @core.Commit,
  ])
  assert_eq(contents(w.stack(stack_id(0)).notes), [
    @core.Note::new(anchor=Passage("late"), body="b"),
  ])
}

///|
test "stray Quoted while idle is ignored" {
  let (idle, fx) = run([@core.Quoted("stray")])
  assert_eq(idle.mode, @core.Idle)
  assert_eq(fx, [])
}

///|
test "empty note is dropped" {
  let (w, fx) = run([
    @core.Capture(selection="  ", aim=Off),
    @core.Edit("\n"),
    @core.Commit,
  ])
  assert_eq(contents(w.stack(stack_id(0)).notes), [])
  assert_eq(fx, [])
}

///|
test "hybrid voice: hold >= 250ms stops on release and shows VoicePreview" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1300L),
    @core.Final(take=1, heard=true, ["hello there"]),
  ])
  let expected_note = @core.Note::new(anchor=Passage("sel"), body="hello there")
  assert_eq(
    w.mode,
    @core.VoicePreview(stack=stack_id(0), index=0, preview_id=1),
  )
  assert_eq(contents(w.stack(stack_id(0)).notes), [expected_note])
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, cuts=[]),
    @core.Save,
    @core.ExpirePreview(1),
  ])
}

///|
test "VoicePreview closes when PreviewElapsed matches" {
  let (w, _) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1300L),
    @core.Final(take=1, heard=true, ["hello there"]),
  ])
  let (stale, _) = run([@core.PreviewElapsed(99)], start=w)
  let (done, _) = run([@core.PreviewElapsed(1)], start=stale)
  assert_true(stale.mode is @core.VoicePreview(preview_id=1, ..))
  assert_eq(done.mode, @core.Idle)
}

///|
test "preview_click_event closes VoicePreview on outside click and edits on inside click" {
  let (w, _) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1300L),
    @core.Final(take=1, heard=true, ["keep this note"]),
  ])
  let expected_note = @core.Note::new(
    anchor=Passage("sel"),
    body="keep this note",
  )
  assert_eq(
    @core.preview_click_event(w.mode, inside_preview=false),
    Some(@core.PreviewElapsed(1)),
  )
  let (closed, fx_close) = @core.step(
    w,
    @core.preview_click_event(w.mode, inside_preview=false).unwrap(),
  )
  assert_eq(closed.mode, @core.Idle)
  assert_eq(contents(closed.stack(stack_id(0)).notes), [expected_note])
  assert_eq(fx_close, [])
  // A later timer firing for the already-closed preview is a no-op.
  let (after_timer, fx_timer) = @core.step(closed, @core.PreviewElapsed(1))
  assert_eq(after_timer, closed)
  assert_eq(fx_timer, [])

  assert_eq(
    @core.preview_click_event(w.mode, inside_preview=true),
    Some(@core.EditVoicePreview),
  )
  let (editing, _) = @core.step(
    w,
    @core.preview_click_event(w.mode, inside_preview=true).unwrap(),
  )
  assert_eq(
    editing.mode,
    @core.Drafting(
      @core.Draft::new(target=Passage("sel"), body="keep this note", note_id=1L),
      queue_open=false,
      view=@core.Capture,
    ),
  )

  let other_modes : Array[@core.Mode] = [
    @core.Idle,
    @core.Drafting(
      @core.Draft::new(target=Passage("q"), body="b"),
      queue_open=false,
      view=@core.Capture,
    ),
    @core.VoiceSetup(@core.Draft::new(target=Passage("q")), save=true),
    @core.Recording(
      closed=[],
      @core.Draft::new(target=Passage("q")),
      dest=@core.IntoStack,
      latched=false,
      down_ms=0L,
    ),
    @core.Transcribing(
      closed=[],
      @core.Draft::new(target=Passage("q")),
      dest=@core.IntoStack,
    ),
    @core.PasteToast(toast_id=1),
    @core.Notice("Nothing recorded", notice_id=1),
  ]
  for m in other_modes {
    assert_eq(@core.preview_click_event(m, inside_preview=false), None)
    assert_eq(@core.preview_click_event(m, inside_preview=true), None)
  }
}

///|
test "hybrid voice: tap < 250ms latches until second tap" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1120L),
  ])
  assert_eq(
    w.mode,
    @core.Recording(
      closed=[],
      @core.Draft::new(target=Passage("sel")),
      dest=@core.IntoStack,
      latched=true,
      down_ms=1000L,
    ),
  )
  assert_eq(fx, [@core.MicStart(take=1)])
  let (done, more) = run(
    [
      @core.SpeakDown(selection="", now_ms=2000L, aim=Off),
      @core.SpeakUp(now_ms=2080L),
      @core.Final(take=1, heard=true, ["said"]),
    ],
    start=w,
  )
  let expected = @core.Note::new(anchor=Passage("sel"), body="said")
  assert_eq(
    done.mode,
    @core.VoicePreview(stack=stack_id(0), index=0, preview_id=1),
  )
  assert_eq(contents(done.stack(stack_id(0)).notes), [expected])
  assert_eq(more, [
    @core.MicStop(take=1, cuts=[]),
    @core.Save,
    @core.ExpirePreview(1),
  ])
}

///|
test "EditVoicePreview pops saved note back into Drafting without duplicating" {
  let (w1, _) = run([
    @core.SpeakDown(selection="sel", now_ms=100L, aim=Off),
    @core.SpeakUp(now_ms=500L),
    @core.Final(take=1, heard=true, ["typo text"]),
  ])
  let (w2, fx2) = run(
    [@core.EditVoicePreview, @core.Edit("fixed text"), @core.Commit],
    start=w1,
  )
  assert_eq(w2.mode, @core.Idle)
  assert_eq(contents(w2.stack(stack_id(0)).notes), [
    @core.Note::new(anchor=Passage("sel"), body="fixed text"),
  ])
  assert_eq(fx2, [@core.Save, @core.Save, @core.Save])
}

///|
test "a reopened note stays saved, as typed, until it is committed or discarded" {
  let saved = fn(w : @core.World) {
    contents(w.persisted_stacks()[0].notes).map(n => n.body)
  }
  let (w1, _) = run([
    @core.SpeakDown(selection="", now_ms=100L, aim=Off),
    @core.SpeakUp(now_ms=500L),
    @core.Final(take=1, heard=true, ["spoken"]),
  ])
  let (opened, fx) = run([@core.EditVoicePreview], start=w1)
  assert_eq(fx, [@core.Save])
  assert_eq(saved(opened), ["spoken"])
  let (typed, fx) = run([@core.Edit("fixed")], start=opened)
  assert_eq(fx, [@core.Save])
  assert_eq(saved(typed), ["fixed"])
  let (gone, fx) = run([@core.Cancel], start=typed)
  assert_eq(fx, [@core.Save])
  assert_eq(saved(gone), [])
}

///|
test "speaking into an open card appends and keeps it open" {
  let (w, fx) = run([
    @core.Capture(selection="q", aim=Off),
    @core.Edit("typed"),
    @core.SpeakDown(selection="ignored", now_ms=0L, aim=Off),
    @core.SpeakUp(now_ms=400L),
    @core.Final(take=1, heard=true, ["hello there"]),
  ])
  assert_eq(
    w.mode,
    @core.Drafting(
      @core.Draft::new(target=Passage("q"), body="typed hello there"),
      queue_open=false,
      view=@core.Capture,
    ),
  )
  assert_eq(contents(w.stack(stack_id(0)).notes), [])
  assert_eq(fx, [@core.MicStart(take=1), @core.MicStop(take=1, cuts=[])])
}

///|
test "hearing nothing shows a brief notice, saves nothing, then closes" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=0L, aim=Off),
    @core.SpeakUp(now_ms=400L),
    @core.Final(take=1, heard=true, [" "]),
  ])
  let (closed, _) = @core.step(w, @core.PreviewElapsed(1))
  assert_eq(w.mode, @core.Notice("Nothing recorded", notice_id=1))
  assert_eq(contents(w.stack(stack_id(0)).notes), [])
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, cuts=[]),
    @core.ExpirePreview(1),
  ])
  assert_eq(closed.mode, @core.Idle)
}

///|
test "VoiceSetup supports RetryVoice and switching to typing" {
  let (w0, _) = run(
    [
      @core.SpeakDown(selection="q", now_ms=0L, aim=Off),
      @core.VoiceChanged(@core.Unavailable("Offline")),
    ],
    start=@core.World::default(),
  )
  let (w1, fx1) = run([@core.RetryVoice], start=w0)
  let (w2, fx2) = run([@core.EditVoiceSetup], start=w1)
  assert_eq(w1.voice, @core.Preparing)
  assert_eq(fx1, [@core.ReloadVoiceModel(ParakeetEn)])
  assert_eq(
    w2.mode,
    @core.Drafting(
      @core.Draft::new(target=Passage("q")),
      queue_open=false,
      view=@core.Capture,
    ),
  )
  assert_eq(fx2, [])
}

///|
test "Paste from Capture auto-commits active draft and pastes full queue" {
  let (w1, _) = run([
    @core.Capture(selection="q1", aim=Off),
    @core.Edit("first"),
    @core.Commit,
    @core.Capture(selection="q2", aim=Off),
    @core.Edit("second draft"),
  ])
  let (w2, fx2) = run([@core.Paste(target_editable=true)], start=w1)
  assert_eq(contents(w2.stack(stack_id(0)).notes), [])
  assert_true(w2.mode is @core.PasteToast(_, ..))
  assert_eq(fx2, [
    @core.PasteText("> q1\n\nfirst\n\n---\n\n> q2\n\nsecond draft", paste=1),
    @core.ExpireToast(1),
  ])
  // The emptied queue reaches the disk only once the text is out.
  let (w3, fx3) = run([@core.PasteSent(1)], start=w2)
  assert_eq(fx3, [@core.Save])
  assert_eq(w3.mode, w2.mode)
  let (w4, _) = run([@core.UndoPaste], start=w3)
  assert_eq(w4.stack(stack_id(0)).notes.length(), 2)
}

///|
/// Queue 1 with `notes` typed notes.
fn queued(notes : Array[String]) -> @core.World {
  let events : Array[@core.Event] = []
  for body in notes {
    events.push(@core.Capture(selection="", aim=Off))
    events.push(@core.Edit(body))
    events.push(@core.Commit)
  }
  run(events).0
}

///|
fn bodies(w : @core.World) -> Array[String] {
  w.stack(stack_id(0)).notes.map(fn(n) { n.body })
}

///|
test "a paste that sent nothing puts the notes back and offers the text" {
  let (w, fx) = run(
    [@core.Paste(target_editable=true), @core.PasteRefused(1, FocusChanged)],
    start=queued(["a", "b"]),
  )
  assert_eq(bodies(w), ["a", "b"])
  assert_true(w.undo is None)
  assert_eq(
    w.mode,
    @core.Notice("Focus moved — copied to clipboard", notice_id=2),
  )
  assert_eq(fx[2:].to_owned(), [
    @core.ExpirePreview(2),
    @core.CopyText("a\n\n---\n\nb"),
    @core.Save,
  ])
}

///|
test "a busy clipboard is not written to when the notes are safe" {
  let (w, fx) = run(
    [@core.Paste(target_editable=true), @core.PasteRefused(1, ClipboardBusy)],
    start=queued(["a"]),
  )
  assert_eq(bodies(w), ["a"])
  assert_eq(
    w.mode,
    @core.Notice("Clipboard is in use — notes kept", notice_id=2),
  )
  assert_false(fx.iter().any(fn(f) { f is CopyText(_) }))
}

///|
test "a refused paste returns its notes before ones made since, quietly" {
  let (w, fx) = run(
    [
      @core.Paste(target_editable=true),
      @core.Capture(selection="", aim=Off),
      @core.Edit("b"),
      @core.Commit,
      @core.Capture(selection="", aim=Off),
      @core.Edit("open"),
      @core.PasteRefused(1, ModifiersHeld),
    ],
    start=queued(["a"]),
  )
  assert_eq(bodies(w), ["a", "b"])
  assert_true(w.mode is Drafting({ body: "open", .. }, ..))
  assert_false(fx.iter().any(fn(f) { f is CopyText(_) }))
}

///|
test "nothing replaces the notes of a paste still on its way" {
  let sending = run(
      [
        @core.Paste(target_editable=true),
        @core.Capture(selection="", aim=Off),
        @core.Edit("b"),
        @core.Commit,
      ],
      start=queued(["a"]),
    ).0
  let replacing : Array[@core.Event] = [
    Paste(target_editable=true),
    Paste(target_editable=false),
    Clear,
  ]
  for ev in replacing {
    let (same, fx) = run([ev], start=sending)
    assert_eq(same, sending)
    assert_eq(fx, [])
  }
  let (w, fx) = run(
    [@core.PasteSent(1), @core.Paste(target_editable=true)],
    start=sending,
  )
  assert_eq(bodies(w), [])
  assert_eq(fx[1], @core.PasteText("b", paste=2))
}

///|
test "notes undone before the answer don't come back twice" {
  let (undone, _) = run(
    [@core.Paste(target_editable=true), @core.UndoPaste],
    start=queued(["a"]),
  )
  for ev in [@core.PasteRefused(1, FocusChanged), @core.PasteSent(1)] {
    let (w, fx) = run([ev], start=undone)
    assert_eq(bodies(w), ["a"])
    assert_eq(fx, [])
  }
}

///|
test "an answer to an earlier paste leaves the current one alone" {
  let (w, _) = run(
    [
      @core.Paste(target_editable=true),
      @core.UndoPaste,
      @core.Paste(target_editable=true),
      @core.PasteSent(1),
      @core.PasteRefused(2, FocusChanged),
    ],
    start=queued(["a"]),
  )
  assert_eq(bodies(w), ["a"])
}

///|
test "dictated text that wasn't typed is copied" {
  let (w, fx) = run([@core.TypeRefused("hello", SecureField)])
  assert_eq(
    w.mode,
    @core.Notice("Password field focused — copied to clipboard", notice_id=1),
  )
  assert_eq(fx, [@core.ExpirePreview(1), @core.CopyText("hello")])
  let (w, fx) = run([
    @core.Capture(selection="", aim=Off),
    @core.Edit("open"),
    @core.TypeRefused("hello", FocusChanged),
  ])
  assert_true(w.mode is Drafting(_, ..))
  assert_eq(fx, [@core.CopyText("hello")])
}

///|
test "Paste when target is not editable keeps queue intact and copies to clipboard" {
  let (w1, _) = run([
    @core.Capture(selection="q1", aim=Off),
    @core.Edit("keep me"),
    @core.Commit,
  ])
  let (w2, fx2) = run([@core.Paste(target_editable=false)], start=w1)
  assert_eq(contents(w2.stack(stack_id(0)).notes), [
    @core.Note::new(anchor=Passage("q1"), body="keep me"),
  ])
  assert_eq(
    w2.mode,
    @core.Notice("No text field focused — copied to clipboard", notice_id=1),
  )
  assert_eq(fx2, [@core.CopyText("> q1\n\nkeep me"), @core.ExpirePreview(1)])
}

///|
test "Clear shows undoable PasteToast and UndoPaste restores cleared notes" {
  let (w1, _) = run([
    @core.Capture(selection="", aim=Off),
    @core.Edit("note 1"),
    @core.Commit,
  ])
  let (w2, fx2) = run([@core.Clear], start=w1)
  assert_eq(contents(w2.stack(stack_id(0)).notes), [])
  assert_eq(w2.mode, @core.PasteToast(toast_id=1))
  assert_eq(fx2, [@core.Save, @core.ExpireToast(1)])
  let (w3, fx3) = run([@core.UndoPaste], start=w2)
  assert_eq(contents(w3.stack(stack_id(0)).notes), [
    @core.Note::new(body="note 1"),
  ])
  assert_eq(w3.mode, @core.Idle)
  assert_eq(fx3, [@core.Save])
}

///|
test "Clear takes the open draft along, and UndoPaste brings it back" {
  let (w, fx) = run([
    @core.Capture(selection="", aim=Off),
    @core.Edit("queued"),
    @core.Commit,
    @core.Capture(selection="q", aim=Off),
    @core.Edit("still typing"),
    @core.Clear,
  ])
  assert_eq(fx, [@core.Save, @core.Save, @core.ExpireToast(1)])
  assert_eq(contents(w.stack(stack_id(0)).notes), [])
  let (back, _) = run([@core.UndoPaste], start=w)
  assert_eq(contents(back.stack(stack_id(0)).notes), [
    @core.Note::new(body="queued"),
    @core.Note::new(anchor=Passage("q"), body="still typing"),
  ])
  // With nothing queued there is nothing to clear, and the draft stays open.
  let (open, _) = run([
    @core.Capture(selection="", aim=Off),
    @core.Edit("alone"),
    @core.Clear,
  ])
  assert_eq(open.mode.draft().map(d => d.body), Some("alone"))
}

///|
test "SetShortcut deduplicates conflicts and SetVoiceModel reloads" {
  let sc = try! @core.Shortcut::parse("cmd+e")
  let (w1, fx1) = run([@core.SetShortcut(@core.Note, Some(sc))])
  assert_eq(w1.record.config.keys[0], Some(sc))
  assert_eq(w1.record.config.keys[1], None)
  assert_eq(fx1, [@core.BindKeys, @core.SaveConfig])

  let (w2, fx2) = run([@core.SetVoiceModel(Qwen3)], start=w1)
  assert_eq(w2.voice, @core.Preparing)
  assert_eq(w2.record.config.voice_model, Qwen3)
  assert_eq(fx2, [@core.ReloadVoiceModel(Qwen3), @core.SaveConfig])
}

///|
test "voice failure while recording a saved note shows a notice and unloads voice" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L, aim=Off),
    @core.VoiceFailed(take=1, MicUnavailable),
  ])
  assert_eq(w.mode, @core.Notice("Microphone didn't start", notice_id=1))
  assert_eq(w.voice, @core.Unavailable("Microphone didn't start"))
  assert_eq(fx, [@core.MicStart(take=1), @core.ExpirePreview(1)])
  // The next Speak reloads the model instead of recording.
  let (w2, fx2) = run(
    [@core.SpeakDown(selection="", now_ms=5000L, aim=Off)],
    start=w,
  )
  assert_true(w2.mode is VoiceSetup(_, save=true))
  assert_eq(fx2, [@core.ReloadVoiceModel(w.record.config.voice_model)])
}

///|
test "voice failure after release reports a missing model" {
  let (w, _) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=2000L),
    @core.VoiceFailed(take=1, ModelNotLoaded),
  ])
  assert_eq(w.mode, @core.Notice("Voice model isn't loaded", notice_id=1))
}

///|
test "voice failure while drafting keeps the draft and shows the reason" {
  let (w, fx) = run([
    @core.Capture(selection="q", aim=Off),
    @core.Edit("typed"),
    @core.SpeakDown(selection="", now_ms=1000L, aim=Off),
    @core.VoiceFailed(take=1, MicUnavailable),
  ])
  assert_eq(
    w.mode,
    @core.VoiceSetup(
      @core.Draft::new(target=Passage("q"), body="typed"),
      save=false,
    ),
  )
  assert_eq(w.voice, @core.Unavailable("Microphone didn't start"))
  assert_eq(fx, [@core.MicStart(take=1)])
}

///|
test "voice failure from a stale take is ignored" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L, aim=Off),
    @core.VoiceFailed(take=0, ModelNotLoaded),
  ])
  assert_true(w.mode is Recording(_, ..))
  assert_eq(w.voice, @core.Ready)
  assert_eq(fx, [@core.MicStart(take=1)])
}

///|
test "the mic stays warm only while voice is ready and the config allows it" {
  assert_true(ready().wants_warm_mic())
  assert_false(@core.World::default().wants_warm_mic())
  assert_false(
    {
      ..ready(),
      record: {
        ..ready().record,
        config: @core.Config::default().with_toggle(KeepMicWarm, false),
      },
    }.wants_warm_mic(),
  )
}

///|
test "a phantom phrase from a take with no speech records nothing" {
  let (w, _) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=2000L),
    @core.Final(take=1, heard=false, ["Thank you."]),
  ])
  assert_eq(w.mode, @core.Notice("Nothing recorded", notice_id=1))
}

///|
test "dictation: hold types the transcript into the focused app" {
  let (w, fx) = run([
    @core.DictateDown(now_ms=1000L, target_editable=true),
    @core.DictateUp(now_ms=1600L),
    @core.Final(take=1, heard=true, ["  hello there "]),
  ])
  assert_eq(w.mode, @core.Idle)
  assert_eq(contents(w.stack(stack_id(0)).notes), [])
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, cuts=[]),
    @core.TypeText("hello there"),
  ])
}

///|
test "talk key: a tap takes notes across selections, and the next tap pastes them" {
  let queued = ready().keep_notes([@core.Note::new(body="before")])
  let session = fn(editable) {
    run(
      [
        @core.DictateDown(now_ms=1000L, target_editable=true),
        @core.DictateUp(now_ms=1100L),
        @core.Quoted("first"),
        @core.Reselect(selection="second", frame=100),
        @core.DictateDown(now_ms=9000L, target_editable=editable),
        @core.Final(take=1, heard=true, ["one", "two"]),
      ],
      start=queued,
    )
  }
  let text = "before\n\n---\n\n> first\n\none\n\n---\n\n> second\n\ntwo"
  let (w, fx) = session(true)
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, cuts=[100]),
    @core.Save,
    @core.PasteText(text, paste=1),
    @core.ExpireToast(1),
  ])
  assert_true(w.mode is PasteToast(..))
  // Until the paste is out the notes are still what is saved.
  assert_eq(w.persisted_stacks()[0].notes.length(), 3)
  // With no text field focused they are copied, and stay in the queue.
  let (w, fx) = session(false)
  assert_true(fx.contains(@core.CopyText(text)))
  assert_eq(w.active_stack().notes.length(), 3)
}

///|
test "talk key: it also ends a Speak session, and Speak ends its session unpasted" {
  let end_with = fn(start : Array[@core.Event], stop : @core.Event) {
    run([..start, stop, @core.Final(take=1, heard=true, ["hi"])]).1
  }
  let speak = @core.SpeakDown(selection="", now_ms=0L, aim=Off)
  let talk = @core.DictateDown(now_ms=0L, target_editable=true)
  let pastes = fn(fx : Array[@core.Effect]) {
    fx.any(f => f is PasteText(_, ..))
  }
  assert_true(pastes(end_with([speak, @core.SpeakUp(now_ms=50L)], talk)))
  assert_false(pastes(end_with([talk, @core.DictateUp(now_ms=50L)], speak)))
}

///|
test "talk key: a session that heard nothing pastes nothing" {
  let (w, fx) = run([
    @core.DictateDown(now_ms=0L, target_editable=true),
    @core.DictateUp(now_ms=50L),
    @core.DictateDown(now_ms=900L, target_editable=true),
    @core.Final(take=1, heard=false, [""]),
  ])
  assert_true(w.mode is Notice(_, ..))
  assert_false(fx.any(f => f is PasteText(_, ..)))
}

///|
test "dictation: another key while held cancels the take" {
  let (w, fx) = run([
    @core.DictateDown(now_ms=1000L, target_editable=true),
    @core.DictateAbort,
    @core.DictateUp(now_ms=1300L),
  ])
  assert_eq(w.mode, @core.Idle)
  assert_eq(fx, [@core.MicStart(take=1), @core.MicCancel])
}

///|
test "dictation: no text field copies the transcript and says so" {
  let (w, fx) = run([
    @core.DictateDown(now_ms=0L, target_editable=false),
    @core.DictateUp(now_ms=500L),
    @core.Final(take=1, heard=true, ["hello"]),
  ])
  assert_eq(w.mode, @core.Notice(@core.no_text_field_copied, notice_id=1))
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, cuts=[]),
    @core.CopyText("hello"),
    @core.ExpirePreview(1),
  ])
}

///|
test "dictation: hearing nothing types nothing" {
  let (w, fx) = run([
    @core.DictateDown(now_ms=0L, target_editable=true),
    @core.DictateUp(now_ms=500L),
    @core.Final(take=1, heard=false, ["uh"]),
  ])
  assert_eq(w.mode, @core.Notice(@core.nothing_recorded, notice_id=1))
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, cuts=[]),
    @core.ExpirePreview(1),
  ])
}

///|
test "dictation: before voice is ready it loads and only shows a notice" {
  let (w, fx) = run(
    [@core.DictateDown(now_ms=0L, target_editable=true)],
    start=@core.World::default(),
  )
  assert_eq(w.voice, @core.Preparing)
  assert_eq(w.mode, @core.Notice("Preparing voice…", notice_id=1))
  assert_eq(fx, [
    @core.ReloadVoiceModel(@core.Config::default().voice_model),
    @core.ExpirePreview(1),
  ])
}

///|
test "dictation and Speak takes ignore each other's key" {
  let (dictating, _) = run([@core.DictateDown(now_ms=0L, target_editable=true)])
  let (still, fx) = run(
    [
      @core.SpeakDown(selection="", now_ms=10L, aim=Off),
      @core.SpeakUp(now_ms=900L),
    ],
    start=dictating,
  )
  assert_eq(still.mode, dictating.mode)
  assert_eq(fx, [])
  let (speaking, _) = run([@core.SpeakDown(selection="q", now_ms=0L, aim=Off)])
  let (same, more) = run(
    [
      @core.DictateDown(now_ms=10L, target_editable=true),
      @core.DictateAbort,
      @core.DictateUp(now_ms=900L),
    ],
    start=speaking,
  )
  assert_eq(same.mode, speaking.mode)
  assert_eq(more, [])
}

///|
test "dictation does nothing while a note is being drafted" {
  let (drafting, _) = run([@core.Capture(selection="", aim=Off)])
  let (w, fx) = run(
    [@core.DictateDown(now_ms=0L, target_editable=true)],
    start=drafting,
  )
  assert_eq(w.mode, drafting.mode)
  assert_eq(fx, [])
}

///|
test "SetDictateKey turns dictation off and saves" {
  let (w, fx) = run([@core.SetDictateKey(None), @core.SetDictateKey(None)])
  assert_eq(w.record.config.dictate, None)
  assert_eq(fx, [@core.SaveConfig])
}

///|
test "SetAppearance saves the choice, and does nothing when unchanged" {
  let w = @core.World::default()
  let (w1, effs) = @core.step(w, SetAppearance(Dark))
  assert_eq(w1.record.config.appearance, Dark)
  assert_eq(effs, [SaveConfig])
  let (_, again) = @core.step(w1, SetAppearance(Dark))
  assert_eq(again, [])
}

///|
fn button_anchor(label : String) -> @core.ElementAnchor {
  {
    app: "Finder",
    role: "button",
    label,
    help: "",
    window: "texoport",
    page: "",
    link: "",
    file: "",
    dom: "",
    frame: { x: 1.0, y: 2.0, w: 3.0, h: 4.0, },
  }
}

///|
test "point speak take saves an element note with the transcript" {
  let el = button_anchor("Share")
  let (w, fx) = run([
    @core.SpeakDown(selection="ignored", now_ms=100L, aim=On(el)),
    @core.SpeakUp(now_ms=900L),
    @core.Final(take=1, heard=true, ["this is wrong"]),
  ])
  let expected = @core.Note::new(body="this is wrong", anchor=Element(el))
  assert_eq(contents(w.stack(stack_id(0)).notes), [expected])
  assert_eq(
    w.mode,
    @core.VoicePreview(stack=stack_id(0), index=0, preview_id=1),
  )
  assert_true(fx.contains(@core.Save))
}

///|
test "AimElement replaces the element while recording and setup" {
  let first = button_anchor("Share")
  let second = button_anchor("Done")
  let (w, _) = run([
    @core.SpeakDown(selection="", now_ms=100L, aim=On(first)),
    @core.AimElement(second),
  ])
  match w.mode {
    Recording(d, ..) => assert_eq(d.element(), Some(second))
    _ => fail("expected Recording")
  }
  let (setup, _) = run(
    [
      @core.SpeakDown(selection="", now_ms=100L, aim=On(first)),
      @core.AimElement(second),
    ],
    start=@core.World::default(),
  )
  match setup.mode {
    VoiceSetup(d, ..) => assert_eq(d.element(), Some(second))
    _ => fail("expected VoiceSetup")
  }
  // A late quote cannot overwrite an element draft.
  let (q, _) = run([@core.Quoted("text")], start=w)
  assert_eq(q.mode, w.mode)
}

///|
test "AimElement is ignored for a plain take" {
  let (w, _) = run([
    @core.SpeakDown(selection="sel", now_ms=100L, aim=Off),
    @core.AimElement(button_anchor("Share")),
  ])
  match w.mode {
    Recording(d, ..) => {
      assert_eq(d.element(), None)
      assert_eq(d.quote(), "sel")
    }
    _ => fail("expected Recording")
  }
  let (idle, _) = run([@core.AimElement(button_anchor("Share"))])
  assert_eq(idle.mode, @core.Idle)
}

///|
test "typed point note commits with its element" {
  let el = button_anchor("Share")
  let (w, fx) = run([
    @core.Capture(selection="ignored", aim=On(el)),
    @core.AimElement(button_anchor("Share")),
    @core.Commit,
  ])
  // An element alone counts as content.
  assert_eq(contents(w.stack(stack_id(0)).notes), [
    @core.Note::new(anchor=Element(el)),
  ])
  assert_eq(fx, [@core.Save])
  let (w2, _) = run([
    @core.Capture(selection="", aim=On(el)),
    @core.Edit("  fix the label "),
    @core.Commit,
  ])
  assert_eq(contents(w2.stack(stack_id(0)).notes), [
    @core.Note::new(body="fix the label", anchor=Element(el)),
  ])
}

///|
test "a seeking point take records, then takes the first element that answers" {
  let el = button_anchor("Share")
  let (w, _) = run([
    @core.SpeakDown(selection="ignored", now_ms=100L, aim=Seeking),
  ])
  match w.mode {
    Recording(d, ..) => {
      assert_eq(d.target, Seeking)
      assert_eq(d.quote(), "")
      assert_true(d.pointing())
    }
    _ => fail("expected Recording")
  }
  // Until an element answers, the tab floats at the bottom of the screen.
  assert_true(@core.floats_voice_tab(w.mode))
  let (w, _) = @core.step(w, @core.AimElement(el))
  assert_true(!@core.floats_voice_tab(w.mode))
  let (w, _) = @core.step(w, @core.SpeakUp(now_ms=900L))
  let (w, _) = @core.step(w, @core.Final(take=1, heard=true, ["too small"]))
  assert_eq(contents(w.stack(stack_id(0)).notes), [
    @core.Note::new(body="too small", anchor=Element(el)),
  ])
}

///|
test "a seeking typed point note never takes the copied selection" {
  let el = button_anchor("Share")
  let (w, _) = run([
    @core.Capture(selection="", aim=Seeking),
    @core.Quoted("copied text"),
  ])
  match w.mode {
    Drafting(d, ..) => {
      assert_eq(d.quote(), "")
      assert_eq(d.target, Seeking)
    }
    _ => fail("expected Drafting")
  }
  let (w, _) = @core.step(w, @core.AimElement(el))
  match w.mode {
    Drafting(d, ..) => assert_eq(d.element(), Some(el))
    _ => fail("expected Drafting")
  }
}

///|
test "a point take where no element ever answered keeps its words" {
  let (w, _) = run([
    @core.SpeakDown(selection="", now_ms=100L, aim=Seeking),
    @core.SpeakUp(now_ms=900L),
    @core.Final(take=1, heard=true, ["still here"]),
  ])
  assert_eq(contents(w.stack(stack_id(0)).notes), [
    @core.Note::new(body="still here"),
  ])
}

///|
test "a latched take split twice saves three notes and previews the last" {
  let (w, fx) = run([
    @core.SpeakDown(selection="first", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1100L),
    @core.Reselect(selection="second", frame=100),
    @core.Reselect(selection="third", frame=200),
    @core.SpeakDown(selection="", now_ms=3000L, aim=Off),
    @core.Final(take=1, heard=true, ["one", "two", "three"]),
  ])
  let notes = [
    @core.Note::new(anchor=Passage("first"), body="one"),
    @core.Note::new(anchor=Passage("second"), body="two"),
    @core.Note::new(anchor=Passage("third"), body="three"),
  ]
  assert_eq(contents(w.stack(stack_id(0)).notes), notes)
  assert_eq(
    w.mode,
    @core.VoicePreview(stack=stack_id(0), index=2, preview_id=1),
  )
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, cuts=[100, 200]),
    @core.Save,
    @core.ExpirePreview(1),
  ])
}

///|
test "deselecting starts a note about nothing, and selecting again another" {
  let (w, _) = run([
    @core.SpeakDown(selection="first", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1100L),
    @core.Reselect(selection="", frame=100),
    @core.Reselect(selection="second", frame=200),
    @core.SpeakDown(selection="", now_ms=3000L, aim=Off),
    @core.Final(take=1, heard=true, ["one", "aside", "two"]),
  ])
  assert_eq(contents(w.stack(stack_id(0)).notes), [
    @core.Note::new(anchor=Passage("first"), body="one"),
    @core.Note::new(body="aside"),
    @core.Note::new(anchor=Passage("second"), body="two"),
  ])
}

///|
test "a split take drops a silent part and keeps the rest" {
  let (w, _) = run([
    @core.SpeakDown(selection="first", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1100L),
    @core.Reselect(selection="second", frame=100),
    @core.Reselect(selection="third", frame=200),
    @core.SpeakDown(selection="", now_ms=3000L, aim=Off),
    @core.Final(take=1, heard=true, ["one", " ", "three"]),
  ])
  let notes = [
    @core.Note::new(anchor=Passage("first"), body="one"),
    @core.Note::new(anchor=Passage("third"), body="three"),
  ]
  assert_eq(contents(w.stack(stack_id(0)).notes), notes)
  assert_eq(
    w.mode,
    @core.VoicePreview(stack=stack_id(0), index=1, preview_id=1),
  )
}

///|
test "a split take with every part empty shows the notice" {
  let (w, _) = run([
    @core.SpeakDown(selection="first", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1100L),
    @core.Reselect(selection="second", frame=100),
    @core.SpeakDown(selection="", now_ms=3000L, aim=Off),
    @core.Final(take=1, heard=true, ["", " "]),
  ])
  assert_eq(w.mode, @core.Notice(@core.nothing_recorded, notice_id=1))
  assert_eq(contents(w.stack(stack_id(0)).notes), [])
}

///|
test "only a latched stack take reselects: held, dictation and point takes ignore it" {
  let (held, fx) = run([
    @core.SpeakDown(selection="first", now_ms=1000L, aim=Off),
    @core.Reselect(selection="second", frame=100),
  ])
  assert_eq(
    held.mode,
    @core.Recording(
      closed=[],
      @core.Draft::new(target=Passage("first")),
      dest=@core.IntoStack,
      latched=false,
      down_ms=1000L,
    ),
  )
  assert_eq(fx, [@core.MicStart(take=1)])

  // Held dictation never splits.
  let (dictating, _) = run([
    @core.DictateDown(now_ms=1000L, target_editable=true),
    @core.Reselect(selection="second", frame=100),
  ])
  assert_true(
    dictating.mode is Recording(d, closed=[], dest=IntoApp(..), ..) &&
    d.quote().is_empty(),
  )

  let (pointing, _) = run([
    @core.SpeakDown(selection="", now_ms=1000L, aim=On(button_anchor("Share"))),
    @core.SpeakUp(now_ms=1100L),
    @core.Reselect(selection="second", frame=100),
  ])
  match pointing.mode {
    @core.Recording(d, ..) => assert_eq(d.quote(), "")
    _ => fail("expected Recording")
  }
  assert_eq(closed_of(pointing.mode), [])
}

///|
test "a reselect to the same text, or at a non-later frame, does not split" {
  let (w, _) = run([
    @core.SpeakDown(selection="first", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1100L),
    @core.Reselect(selection=" first ", frame=100),
    @core.Reselect(selection="second", frame=0),
    @core.Reselect(selection="second", frame=100),
    @core.Reselect(selection="third", frame=100),
    @core.Reselect(selection="third", frame=50),
  ])
  match w.mode {
    @core.Recording(d, ..) => assert_eq(d.quote(), "second")
    _ => fail("expected Recording")
  }
  let closed = closed_of(w.mode)
  assert_eq(closed.length(), 1)
  assert_eq(closed[0].until_frame, 100)
  assert_eq(closed[0].draft.quote(), "first")
}

///|
test "a reselect outside a take is ignored" {
  let (w, fx) = run([@core.Reselect(selection="second", frame=100)])
  assert_eq(w.mode, @core.Idle)
  assert_eq(fx, [])
}

///|
test "a split take whose part count does not match makes no note and copies the text" {
  let (w, fx) = run([
    @core.SpeakDown(selection="first", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1100L),
    @core.Reselect(selection="second", frame=100),
    @core.SpeakDown(selection="", now_ms=3000L, aim=Off),
    @core.Final(take=1, heard=true, ["one", "", "three"]),
  ])
  assert_eq(contents(w.stack(stack_id(0)).notes), [])
  assert_eq(w.mode, @core.Notice(@core.split_failed_copied, notice_id=1))
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, cuts=[100]),
    @core.CopyText("one three"),
    @core.ExpirePreview(1),
  ])
}

///|
test "the closed parts live in the take and end with it (Cancel, voice failure)" {
  let (recording, _) = run([
    @core.SpeakDown(selection="first", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1100L),
    @core.Reselect(selection="second", frame=100),
  ])
  assert_eq(closed_of(recording.mode).length(), 1)
  let (cancelled, fx) = run([@core.Cancel], start=recording)
  assert_eq(cancelled.mode, @core.Idle)
  assert_eq(fx, [@core.MicCancel])

  let (failed, _) = run(
    [@core.VoiceFailed(take=1, MicUnavailable)],
    start=recording,
  )
  assert_eq(failed.mode, @core.Notice("Microphone didn't start", notice_id=1))
}

///|
fn closed_of(mode : @core.Mode) -> Array[@core.Slice] {
  match mode {
    @core.Recording(_, closed~, ..) | @core.Transcribing(_, closed~, ..) =>
      closed
    _ => []
  }
}

///|
/// A saved voice note in queue 0 being previewed, then a switch to queue 1,
/// which holds a note of its own.
fn preview_then_other_queue() -> @core.World {
  let (other, _) = run([
    @core.Select(stack_id(1)),
    @core.Capture(selection="", aim=Off),
    @core.Edit("other"),
    @core.Commit,
    @core.Select(stack_id(0)),
  ])
  let (w, _) = run(
    [
      @core.SpeakDown(selection="sel", now_ms=1000L, aim=Off),
      @core.SpeakUp(now_ms=1300L),
      @core.Final(take=1, heard=true, ["spoken"]),
      @core.Select(stack_id(1)),
    ],
    start=other,
  )
  w
}

///|
test "Edit after switching queue takes the preview note back to its own queue" {
  let w = preview_then_other_queue()
  let (done, _) = run([@core.EditVoicePreview], start=w)
  assert_eq(done.active, stack_id(0))
  assert_eq(contents(done.stack(stack_id(0)).notes), [])
  assert_eq(contents(done.stack(stack_id(1)).notes), [
    @core.Note::new(body="other"),
  ])
  assert_eq(
    done.mode,
    @core.Drafting(
      @core.Draft::new(target=Passage("sel"), body="spoken", note_id=2L),
      queue_open=false,
      view=Capture,
    ),
  )
}

///|
test "changing the previewed queue's notes ends the preview" {
  let (w, _) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1300L),
    @core.Final(take=1, heard=true, ["spoken"]),
  ])
  assert_true(w.mode is @core.VoicePreview(..))
  let (edited, _) = run([@core.EditNote(index=0, body="changed")], start=w)
  assert_eq(edited.mode, @core.Idle)
  let (deleted, _) = run([@core.DeleteNote(index=0)], start=w)
  assert_eq(deleted.mode, @core.Idle)
  // Another queue's notes do not touch it.
  let (other, _) = run(
    [@core.Select(stack_id(1)), @core.DeleteNote(index=0)],
    start=w,
  )
  assert_true(other.mode is @core.VoicePreview(..))
}

///|
test "ShowNotice shows on a resting card and never over an open draft" {
  let (w, fx) = run([@core.ShowNotice("config changed")])
  assert_eq(w.mode, @core.Notice("config changed", notice_id=1))
  assert_eq(fx, [@core.ExpirePreview(1)])
  let (w2, fx2) = run([
    @core.Capture(selection="", aim=Off),
    @core.Edit("hi"),
    @core.ShowNotice("x"),
  ])
  assert_true(w2.mode is Drafting(_, ..))
  assert_eq(fx2, [])
}

///|
test "a slip whose text was deleted is not pasted" {
  let queued = @core.World::default().keep_notes([
    @core.Note::new(body="a"),
    @core.Note::new(body="b"),
  ])
  let paste = @core.Event::Paste(target_editable=true)
  let (_, fx) = run([@core.EditNote(index=1, body=""), paste], start=queued)
  assert_true(fx.contains(@core.PasteText("a", paste=1)))
  // Nothing left to paste: the clipboard is not touched.
  let (_, fx) = run(
    [@core.EditNote(index=0, body=""), @core.EditNote(index=1, body=" "), paste],
    start=queued,
  )
  assert_eq(fx, [@core.Save, @core.Save])
}

///|
test "Settings opened over nothing closes to nothing, and over a note to the note" {
  let toggle = @core.ToggleSettings
  assert_eq(run([toggle, toggle]).0.mode, @core.Idle)
  let quoted = @core.Event::Capture(selection="q", aim=Off)
  let (back, _) = run([quoted, toggle, toggle])
  assert_eq(back.mode.draft().map(d => d.quote()), Some("q"))
  // A notice does not take a note that has only its passage.
  let (kept, _) = run([quoted, toggle, @core.ShowNotice("Not saved")])
  assert_eq(kept.mode.draft().map(d => d.quote()), Some("q"))
}

///|
test "cancelling a take spoken into an open note keeps the note" {
  let (w, fx) = run([
    @core.Capture(selection="", aim=Off),
    @core.Edit("typed"),
    @core.SpeakDown(selection="", now_ms=0L, aim=Off),
    @core.Cancel,
  ])
  assert_eq(w.mode.draft().map(d => d.body), Some("typed"))
  assert_true(w.mode is Drafting(_, ..) && fx.contains(@core.MicCancel))
}

///|
test "dictation says why voice is unavailable, and tries again" {
  let start = {
    ..ready(),
    voice: @core.Unavailable("Microphone access denied"),
  }
  let (w, fx) = run(
    [@core.DictateDown(now_ms=0L, target_editable=true)],
    start~,
  )
  assert_true(w.mode is Notice("Microphone access denied", ..))
  assert_true(fx.any(f => f is ReloadVoiceModel(_)))
}
