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
    @core.Capture(selection="quoted"),
    @core.Edit("thought"),
    @core.Commit,
  ])
  assert_eq(w.mode, @core.Idle)
  assert_eq(w.stack(stack_id(2)).notes, [
    @core.Note::new(quote="quoted", body="thought"),
  ])
  assert_eq(fx, [@core.Save, @core.Save])
}

///|
test "switching queue while drafting moves the destination" {
  let (w, _) = run([
    @core.Capture(selection="q"),
    @core.Select(stack_id(3)),
    @core.Edit("b"),
    @core.Commit,
  ])
  assert_eq(w.stack(stack_id(0)).notes, [])
  assert_eq(w.stack(stack_id(3)).notes, [@core.Note::new(quote="q", body="b")])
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
  assert_eq(w.stack(stack_id(0)).notes, [
    @core.Note::new(quote="late", body="b"),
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
    @core.Capture(selection="  "),
    @core.Edit("\n"),
    @core.Commit,
  ])
  assert_eq(w.stack(stack_id(0)).notes, [])
  assert_eq(fx, [])
}

///|
test "hybrid voice: hold >= 250ms stops on release and shows VoicePreview" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L),
    @core.SpeakUp(now_ms=1300L),
    @core.Final(take=1, heard=true, "hello there"),
  ])
  let expected_note = @core.Note::new(quote="sel", body="hello there")
  assert_eq(w.mode, @core.VoicePreview(expected_note, preview_id=1))
  assert_eq(w.stack(stack_id(0)).notes, [expected_note])
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, quote="sel"),
    @core.Save,
    @core.ExpirePreview(1),
  ])
}

///|
test "VoicePreview closes when PreviewElapsed matches" {
  let (w, _) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L),
    @core.SpeakUp(now_ms=1300L),
    @core.Final(take=1, heard=true, "hello there"),
  ])
  let (stale, _) = run([@core.PreviewElapsed(99)], start=w)
  let (done, _) = run([@core.PreviewElapsed(1)], start=stale)
  assert_true(stale.mode is @core.VoicePreview(_, preview_id=1))
  assert_eq(done.mode, @core.Idle)
}

///|
test "preview_click_event closes VoicePreview on outside click and edits on inside click" {
  let (w, _) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L),
    @core.SpeakUp(now_ms=1300L),
    @core.Final(take=1, heard=true, "keep this note"),
  ])
  let expected_note = @core.Note::new(quote="sel", body="keep this note")
  assert_eq(
    @core.preview_click_event(w.mode, inside_preview=false),
    Some(@core.PreviewElapsed(1)),
  )
  let (closed, fx_close) = @core.step(
    w,
    @core.preview_click_event(w.mode, inside_preview=false).unwrap(),
  )
  assert_eq(closed.mode, @core.Idle)
  assert_eq(closed.stack(stack_id(0)).notes, [expected_note])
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
      @core.Draft::new(quote="sel", body="keep this note"),
      queue_open=false,
      view=@core.Capture,
    ),
  )

  let other_modes : Array[@core.Mode] = [
    @core.Idle,
    @core.Drafting(
      @core.Draft::new(quote="q", body="b"),
      queue_open=false,
      view=@core.Capture,
    ),
    @core.VoiceSetup(@core.Draft::new(quote="q"), save=true),
    @core.Recording(
      @core.Draft::new(quote="q"),
      save=true,
      latched=false,
      down_ms=0L,
    ),
    @core.Transcribing(@core.Draft::new(quote="q"), save=true),
    @core.PasteToast(
      { stack: stack_id(0), notes: [expected_note], cleared: false, },
      toast_id=1,
    ),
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
    @core.SpeakDown(selection="sel", now_ms=1000L),
    @core.SpeakUp(now_ms=1120L),
  ])
  assert_eq(
    w.mode,
    @core.Recording(
      @core.Draft::new(quote="sel"),
      save=true,
      latched=true,
      down_ms=1000L,
    ),
  )
  assert_eq(fx, [@core.MicStart(take=1)])
  let (done, more) = run(
    [
      @core.SpeakDown(selection="", now_ms=2000L),
      @core.SpeakUp(now_ms=2080L),
      @core.Final(take=1, heard=true, "said"),
    ],
    start=w,
  )
  let expected = @core.Note::new(quote="sel", body="said")
  assert_eq(done.mode, @core.VoicePreview(expected, preview_id=1))
  assert_eq(done.stack(stack_id(0)).notes, [expected])
  assert_eq(more, [
    @core.MicStop(take=1, quote="sel"),
    @core.Save,
    @core.ExpirePreview(1),
  ])
}

///|
test "EditVoicePreview pops saved note back into Drafting without duplicating" {
  let (w1, _) = run([
    @core.SpeakDown(selection="sel", now_ms=100L),
    @core.SpeakUp(now_ms=500L),
    @core.Final(take=1, heard=true, "typo text"),
  ])
  let (w2, fx2) = run(
    [@core.EditVoicePreview, @core.Edit("fixed text"), @core.Commit],
    start=w1,
  )
  assert_eq(w2.mode, @core.Idle)
  assert_eq(w2.stack(stack_id(0)).notes, [
    @core.Note::new(quote="sel", body="fixed text"),
  ])
  assert_eq(fx2, [@core.Save, @core.Save])
}

///|
test "DiscardVoicePreview removes just-saved note and returns to Idle" {
  let (w1, _) = run([
    @core.SpeakDown(selection="sel", now_ms=100L),
    @core.SpeakUp(now_ms=500L),
    @core.Final(take=1, heard=true, "accidental"),
  ])
  let (w2, fx2) = run([@core.DiscardVoicePreview], start=w1)
  assert_eq(w2.mode, @core.Idle)
  assert_eq(w2.stack(stack_id(0)).notes, [])
  assert_eq(fx2, [@core.Save])
}

///|
test "speaking into an open card appends and keeps it open" {
  let (w, fx) = run([
    @core.Capture(selection="q"),
    @core.Edit("typed"),
    @core.SpeakDown(selection="ignored", now_ms=0L),
    @core.SpeakUp(now_ms=400L),
    @core.Final(take=1, heard=true, "hello there"),
  ])
  assert_eq(
    w.mode,
    @core.Drafting(
      @core.Draft::new(quote="q", body="typed hello there"),
      queue_open=false,
      view=@core.Capture,
    ),
  )
  assert_eq(w.stack(stack_id(0)).notes, [])
  assert_eq(fx, [@core.MicStart(take=1), @core.MicStop(take=1, quote="q")])
}

///|
test "hearing nothing shows a brief notice, saves nothing, then closes" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=0L),
    @core.SpeakUp(now_ms=400L),
    @core.Final(take=1, heard=true, " "),
  ])
  let (closed, _) = @core.step(w, @core.PreviewElapsed(1))
  assert_eq(w.mode, @core.Notice("Nothing recorded", notice_id=1))
  assert_eq(w.stack(stack_id(0)).notes, [])
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, quote="sel"),
    @core.ExpirePreview(1),
  ])
  assert_eq(closed.mode, @core.Idle)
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
    @core.Drafting(
      @core.Draft::new(quote="q"),
      queue_open=false,
      view=@core.Capture,
    ),
  )
  assert_eq(fx2, [])
}

///|
test "Paste from Capture auto-commits active draft and pastes full queue" {
  let (w1, _) = run([
    @core.Capture(selection="q1"),
    @core.Edit("first"),
    @core.Commit,
    @core.Capture(selection="q2"),
    @core.Edit("second draft"),
  ])
  let (w2, fx2) = run([@core.Paste(target_editable=true)], start=w1)
  assert_eq(w2.stack(stack_id(0)).notes, [])
  assert_true(w2.mode is @core.PasteToast(_, ..))
  assert_eq(fx2, [
    @core.PasteText("> q1\n\nfirst\n\n---\n\n> q2\n\nsecond draft"),
    @core.Save,
    @core.ExpireToast(1),
  ])
}

///|
test "Paste when target is not editable keeps queue intact and copies to clipboard" {
  let (w1, _) = run([
    @core.Capture(selection="q1"),
    @core.Edit("keep me"),
    @core.Commit,
  ])
  let (w2, fx2) = run([@core.Paste(target_editable=false)], start=w1)
  assert_eq(w2.stack(stack_id(0)).notes, [
    @core.Note::new(quote="q1", body="keep me"),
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
    @core.Capture(selection=""),
    @core.Edit("note 1"),
    @core.Commit,
  ])
  let (w2, fx2) = run([@core.Clear], start=w1)
  assert_eq(w2.stack(stack_id(0)).notes, [])
  assert_eq(
    w2.mode,
    @core.PasteToast(
      {
        stack: stack_id(0),
        notes: [@core.Note::new(body="note 1")],
        cleared: true,
      },
      toast_id=1,
    ),
  )
  assert_eq(fx2, [@core.Save, @core.ExpireToast(1)])
  let (w3, fx3) = run([@core.UndoPaste], start=w2)
  assert_eq(w3.stack(stack_id(0)).notes, [@core.Note::new(body="note 1")])
  assert_eq(w3.mode, @core.Idle)
  assert_eq(fx3, [@core.Save])
}

///|
test "DetachNoteExcerpt removes quote from queued note without deleting body" {
  let (w1, _) = run([
    @core.Capture(selection="accidental quote"),
    @core.Edit("keep body"),
    @core.Commit,
  ])
  let (w2, fx2) = run([@core.DetachNoteExcerpt(index=0)], start=w1)
  assert_eq(w2.stack(stack_id(0)).notes, [@core.Note::new(body="keep body")])
  assert_eq(fx2, [@core.Save])
}

///|
test "SetShortcut deduplicates conflicts and SetVoiceModel reloads" {
  let sc = try! @core.Shortcut::parse("cmd+e")
  let (w1, fx1) = run([@core.SetShortcut(@core.Note, Some(sc))])
  assert_eq(w1.config.keys[0], Some(sc))
  assert_eq(w1.config.keys[1], None)
  assert_eq(fx1, [@core.BindKeys, @core.SaveConfig])

  let (w2, fx2) = run([@core.SetVoiceModel("qwen3-asr-0.6b-int8")], start=w1)
  assert_eq(w2.voice, @core.Preparing)
  assert_eq(w2.config.voice_model, "qwen3-asr-0.6b-int8")
  assert_eq(fx2, [
    @core.ReloadVoiceModel("qwen3-asr-0.6b-int8"),
    @core.SaveConfig,
  ])
}

///|
test "voice failure while recording a saved note shows a notice and unloads voice" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L),
    @core.VoiceFailed(take=1, MicUnavailable),
  ])
  assert_eq(w.mode, @core.Notice("Microphone didn't start", notice_id=1))
  assert_eq(w.voice, @core.Unavailable("Microphone didn't start"))
  assert_eq(fx, [@core.MicStart(take=1), @core.ExpirePreview(1)])
  // The next Speak reloads the model instead of recording.
  let (w2, fx2) = run([@core.SpeakDown(selection="", now_ms=5000L)], start=w)
  assert_true(w2.mode is VoiceSetup(_, save=true))
  assert_eq(fx2, [@core.ReloadVoiceModel(w.config.voice_model)])
}

///|
test "voice failure after release reports a missing model" {
  let (w, _) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L),
    @core.SpeakUp(now_ms=2000L),
    @core.VoiceFailed(take=1, ModelNotLoaded),
  ])
  assert_eq(w.mode, @core.Notice("Voice model isn't loaded", notice_id=1))
}

///|
test "voice failure while drafting keeps the draft and shows the reason" {
  let (w, fx) = run([
    @core.Capture(selection="q"),
    @core.Edit("typed"),
    @core.SpeakDown(selection="", now_ms=1000L),
    @core.VoiceFailed(take=1, MicUnavailable),
  ])
  assert_eq(
    w.mode,
    @core.VoiceSetup(@core.Draft::new(quote="q", body="typed"), save=false),
  )
  assert_eq(w.voice, @core.Unavailable("Microphone didn't start"))
  assert_eq(fx, [@core.MicStart(take=1)])
}

///|
test "voice failure from a stale take is ignored" {
  let (w, fx) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L),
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
    { ..ready(), config: @core.Config::default().with_keep_mic_warm(false), }.wants_warm_mic(),
  )
}

///|
test "a phantom phrase from a take with no speech records nothing" {
  let (w, _) = run([
    @core.SpeakDown(selection="sel", now_ms=1000L),
    @core.SpeakUp(now_ms=2000L),
    @core.Final(take=1, heard=false, "Thank you."),
  ])
  assert_eq(w.mode, @core.Notice("Nothing recorded", notice_id=1))
}
