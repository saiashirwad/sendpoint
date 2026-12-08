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
    @core.Final(take=1, "hello there"),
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
    @core.Final(take=1, "hello there"),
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
    @core.Final(take=1, "keep this note"),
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
    @core.Annotating(recording=false),
    @core.AnnotateTranscribing(image_path="/tmp/a.png"),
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
      @core.Final(take=1, "said"),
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
    @core.Final(take=1, "typo text"),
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
    @core.Final(take=1, "accidental"),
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
    @core.Final(take=1, "hello there"),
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
    @core.Final(take=1, " "),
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
test "AnnotateFinish + speech lands in VoicePreview with typed frames and supports EditVoicePreview" {
  let payload = "Contact sheet: /tmp/sheet.png\n- #1 (0:00) [start] — /tmp/f1.png\n- #2 (0:02) [marked] — /tmp/f2.png"
  let (w1, fx1) = run([
    @core.AnnotateStart,
    @core.AnnotateFinish(image_path=payload),
    @core.Final(take=1, "Align footer pill"),
  ])
  let expected_frames = [
    @core.Frame::new(path="/tmp/f1.png", elapsed="0:00", label="start"),
    @core.Frame::new(path="/tmp/f2.png", elapsed="0:02", label="marked"),
  ]
  let expected_note = @core.Note::new(
    body="Align footer pill",
    frames=expected_frames,
    contact_sheet="/tmp/sheet.png",
  )
  assert_eq(w1.mode, @core.VoicePreview(expected_note, preview_id=1))
  assert_eq(w1.stack(stack_id(0)).notes, [expected_note])
  assert_eq(fx1[fx1.length() - 2], @core.Save)
  assert_eq(fx1[fx1.length() - 1], @core.ExpirePreview(1))

  // EditVoicePreview preserves frames when fixing typo
  let (w2, _) = run(
    [
      @core.EditVoicePreview,
      @core.Edit("Align footer pill cleanly"),
      @core.Commit,
    ],
    start=w1,
  )
  assert_eq(w2.stack(stack_id(0)).notes, [
    @core.Note::new(
      body="Align footer pill cleanly",
      frames=expected_frames,
      contact_sheet="/tmp/sheet.png",
    ),
  ])

  // DeleteNoteFrame removes individual frame without deleting spoken note
  let (w3, _) = run(
    [@core.DeleteNoteFrame(note_index=0, frame_index=0)],
    start=w2,
  )
  assert_eq(w3.stack(stack_id(0)).notes, [
    @core.Note::new(
      body="Align footer pill cleanly",
      frames=[
        @core.Frame::new(path="/tmp/f2.png", elapsed="0:02", label="marked"),
      ],
      contact_sheet="",
    ),
  ])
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
