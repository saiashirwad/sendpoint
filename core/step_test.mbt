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
    @core.Capture(selection="quoted", aim=Off),
    @core.Edit("thought"),
    @core.Commit,
  ])
  assert_eq(w.mode, @core.Idle)
  assert_eq(w.stack(stack_id(2)).notes, [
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
  assert_eq(w.stack(stack_id(0)).notes, [])
  assert_eq(w.stack(stack_id(3)).notes, [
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
  assert_eq(w.stack(stack_id(0)).notes, [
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
  assert_eq(w.stack(stack_id(0)).notes, [])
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
  assert_eq(w.stack(stack_id(0)).notes, [expected_note])
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, quote="sel", cuts=[]),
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
      @core.Draft::new(target=Passage("sel"), body="keep this note"),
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
  assert_eq(done.stack(stack_id(0)).notes, [expected])
  assert_eq(more, [
    @core.MicStop(take=1, quote="sel", cuts=[]),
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
  assert_eq(w2.stack(stack_id(0)).notes, [
    @core.Note::new(anchor=Passage("sel"), body="fixed text"),
  ])
  assert_eq(fx2, [@core.Save, @core.Save])
}

///|
test "DiscardVoicePreview removes just-saved note and returns to Idle" {
  let (w1, _) = run([
    @core.SpeakDown(selection="sel", now_ms=100L, aim=Off),
    @core.SpeakUp(now_ms=500L),
    @core.Final(take=1, heard=true, ["accidental"]),
  ])
  let (w2, fx2) = run([@core.DiscardVoicePreview], start=w1)
  assert_eq(w2.mode, @core.Idle)
  assert_eq(w2.stack(stack_id(0)).notes, [])
  assert_eq(fx2, [@core.Save])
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
  assert_eq(w.stack(stack_id(0)).notes, [])
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, quote="q", cuts=[]),
  ])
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
  assert_eq(w.stack(stack_id(0)).notes, [])
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, quote="sel", cuts=[]),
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
    @core.Capture(selection="q1", aim=Off),
    @core.Edit("keep me"),
    @core.Commit,
  ])
  let (w2, fx2) = run([@core.Paste(target_editable=false)], start=w1)
  assert_eq(w2.stack(stack_id(0)).notes, [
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
  assert_eq(w2.stack(stack_id(0)).notes, [])
  assert_eq(w2.mode, @core.PasteToast(toast_id=1))
  assert_eq(fx2, [@core.Save, @core.ExpireToast(1)])
  let (w3, fx3) = run([@core.UndoPaste], start=w2)
  assert_eq(w3.stack(stack_id(0)).notes, [@core.Note::new(body="note 1")])
  assert_eq(w3.mode, @core.Idle)
  assert_eq(fx3, [@core.Save])
}

///|
test "DetachNoteExcerpt removes quote from queued note without deleting body" {
  let (w1, _) = run([
    @core.Capture(selection="accidental quote", aim=Off),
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
        config: @core.Config::default().with_keep_mic_warm(false),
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
/// The talk key going down over `selection`, with a text field focused or not.
fn talk_down(
  selection~ : String = "",
  at~ : Int64 = 1000L,
  field~ : Bool = true,
) -> @core.Event {
  DictateDown(selection~, now_ms=at, target_editable=field)
}

///|
/// Ready, with the talk key's ending tap keeping a note session's notes.
fn keeping() -> @core.World {
  let w = ready()
  {
    ..w,
    record: {
      ..w.record,
      config: { ..w.record.config, dictate_tap: TapKeeps, },
    },
  }
}

///|
/// A note session: the talk key tapped, then the selection moved to "second".
fn session(start? : @core.World) -> @core.World {
  let (w, _) = run(
    [
      talk_down(selection="first"),
      @core.DictateUp(now_ms=1100L),
      @core.Reselect(selection="second", frame=100),
    ],
    start?,
  )
  w
}

///|
test "talk: the tap that ends a note session pastes the whole queue" {
  let earlier = @core.Note::new(body="from before")
  let w = session()
  let w = w.with_active_stack(fn(_) { @core.Stack::with_notes([earlier]) })
  let (done, fx) = run(
    [
      talk_down(at=3000L),
      @core.DictateUp(now_ms=3050L),
      @core.Final(take=1, heard=true, ["one", "two"]),
    ],
    start=w,
  )
  let notes = [
    earlier,
    @core.Note::new(anchor=Passage("first"), body="one"),
    @core.Note::new(anchor=Passage("second"), body="two"),
  ]
  assert_eq(done.stack(stack_id(0)).notes, [])
  assert_eq(
    done.undo,
    Some({ stack: stack_id(0), notes: notes.copy(), cleared: false, }),
  )
  assert_eq(done.mode, @core.PasteToast(toast_id=1))
  assert_eq(fx, [
    @core.MicStop(take=1, quote="second", cuts=[100]),
    @core.PasteText(@core.compose(notes)),
    @core.Save,
    @core.ExpireToast(1),
  ])
}

///|
test "talk: a note session ended with no text field copies and keeps its notes" {
  let (done, fx) = run(
    [
      talk_down(at=3000L, field=false),
      @core.Final(take=1, heard=true, ["one", "two"]),
    ],
    start=session(),
  )
  let notes = [
    @core.Note::new(anchor=Passage("first"), body="one"),
    @core.Note::new(anchor=Passage("second"), body="two"),
  ]
  assert_eq(done.stack(stack_id(0)).notes, notes)
  assert_eq(done.mode, @core.Notice(@core.no_text_field_copied, notice_id=1))
  assert_eq(fx, [
    @core.MicStop(take=1, quote="second", cuts=[100]),
    @core.Save,
    @core.CopyText(@core.compose(notes)),
    @core.ExpirePreview(1),
  ])
}

///|
test "talk: a silent note session still pastes the queue it joined" {
  let earlier = @core.Note::new(body="from before")
  let (latched, _) = run([talk_down(), @core.DictateUp(now_ms=1100L)])
  let (done, fx) = run(
    [talk_down(at=3000L), @core.Final(take=1, heard=false, ["uh"])],
    start=latched.with_active_stack(fn(_) { @core.Stack::with_notes([earlier]) }),
  )
  assert_eq(done.mode, @core.PasteToast(toast_id=1))
  assert_true(fx.contains(@core.PasteText("from before")))
  // With nothing queued it says so instead.
  let (empty, fx) = run(
    [talk_down(at=3000L), @core.Final(take=1, heard=false, ["uh"])],
    start=latched,
  )
  assert_eq(empty.mode, @core.Notice(@core.nothing_recorded, notice_id=1))
  assert_eq(fx, [
    @core.MicStop(take=1, quote="", cuts=[]),
    @core.ExpirePreview(1),
  ])
}

///|
test "talk: clicking the tab ends a note session and keeps its notes" {
  let (done, fx) = run(
    [@core.EndSession, @core.Final(take=1, heard=true, ["one", "two"])],
    start=session(),
  )
  assert_eq(done.stack(stack_id(0)).notes, [
    @core.Note::new(anchor=Passage("first"), body="one"),
    @core.Note::new(anchor=Passage("second"), body="two"),
  ])
  assert_true(done.mode is @core.VoicePreview(..))
  assert_true(!fx.iter().any(fn(f) { f is PasteText(_) || f is CopyText(_) }))
}

///|
test "talk: a click ends only a note session" {
  let (held, _) = run([talk_down()])
  let (same, fx) = run([@core.EndSession], start=held)
  assert_eq(same.mode, held.mode)
  assert_eq(fx, [])
}

///|
test "talk: the Speak key ends a note session without pasting" {
  let (done, fx) = run(
    [
      @core.SpeakDown(selection="", now_ms=3000L, aim=Off),
      @core.Final(take=1, heard=true, ["one", "two"]),
    ],
    start=session(),
  )
  assert_eq(done.stack(stack_id(0)).notes.length(), 2)
  assert_true(!fx.iter().any(fn(f) { f is PasteText(_) }))
}

///|
test "talk: a held take never pastes the queue" {
  let earlier = @core.Note::new(body="from before")
  let (w, fx) = run(
    [
      talk_down(),
      @core.DictateUp(now_ms=1600L),
      @core.Final(take=1, heard=true, ["hello"]),
    ],
    start=ready().with_active_stack(fn(_) { @core.Stack::with_notes([earlier]) }),
  )
  assert_eq(w.stack(stack_id(0)).notes, [earlier])
  assert_true(fx.contains(@core.PasteText("hello")))
}

///|
test "talk: held with nothing selected types the transcript at the caret" {
  let (w, fx) = run([
    talk_down(),
    @core.DictateUp(now_ms=1600L),
    @core.Final(take=1, heard=true, ["  hello there "]),
  ])
  assert_eq(w.mode, @core.Idle)
  assert_eq(w.stack(stack_id(0)).notes, [])
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, quote="", cuts=[]),
    @core.PasteText("hello there"),
  ])
}

///|
test "talk: held with text selected pastes the note's paste form" {
  let (w, fx) = run([
    talk_down(selection="the line"),
    @core.DictateUp(now_ms=1600L),
    @core.Final(take=1, heard=true, ["too long"]),
  ])
  assert_eq(w.mode, @core.Idle)
  assert_eq(w.stack(stack_id(0)).notes, [])
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, quote="the line", cuts=[]),
    @core.PasteText("> the line\n\ntoo long"),
  ])
}

///|
test "talk: a tap latches into the stack until the next tap" {
  let (latched, _) = run(
    [talk_down(), @core.DictateUp(now_ms=1100L)],
    start=keeping(),
  )
  assert_eq(
    latched.mode,
    @core.Recording(
      closed=[],
      @core.Draft::new(),
      dest=@core.IntoStack,
      latched=true,
      down_ms=1000L,
    ),
  )
  let (done, fx) = run(
    [
      talk_down(selection="ignored", at=3000L),
      @core.DictateUp(now_ms=3050L),
      @core.Final(take=1, heard=true, ["a thought"]),
    ],
    start=latched,
  )
  assert_eq(done.stack(stack_id(0)).notes, [@core.Note::new(body="a thought")])
  assert_eq(fx, [
    @core.MicStop(take=1, quote="", cuts=[]),
    @core.Save,
    @core.ExpirePreview(1),
  ])
}

///|
test "talk: a tap with text selected collects a note about the passage" {
  let (w, fx) = run(
    [
      talk_down(selection="the line"),
      @core.DictateUp(now_ms=1100L),
      talk_down(at=3000L),
      @core.Final(take=1, heard=true, ["too long"]),
    ],
    start=keeping(),
  )
  assert_eq(w.stack(stack_id(0)).notes, [
    @core.Note::new(anchor=Passage("the line"), body="too long"),
  ])
  assert_true(!fx.iter().any(fn(f) { f is PasteText(_) }))
}

///|
test "talk: held with no text field collects a note instead" {
  for selection in ["", "the line"] {
    let (w, fx) = run([
      talk_down(selection~, field=false),
      @core.DictateUp(now_ms=1600L),
      @core.Final(take=1, heard=true, ["hello"]),
    ])
    assert_eq(w.stack(stack_id(0)).notes, [
      @core.Note::new(
        anchor=if selection.is_empty() { Free } else { Passage(selection) },
        body="hello",
      ),
    ])
    assert_true(w.mode is @core.VoicePreview(..))
    assert_eq(fx, [
      @core.MicStart(take=1),
      @core.MicStop(take=1, quote=selection, cuts=[]),
      @core.Save,
      @core.ExpirePreview(1),
    ])
  }
}

///|
test "talk: another key while held cancels the take" {
  let (w, fx) = run([
    talk_down(selection="the line"),
    @core.DictateAbort,
    @core.DictateUp(now_ms=1300L),
  ])
  assert_eq(w.mode, @core.Idle)
  assert_eq(fx, [@core.MicStart(take=1), @core.MicCancel])
}

///|
test "talk: a latched take is not cancelled by another key" {
  let (latched, _) = run([talk_down(), @core.DictateUp(now_ms=1100L)])
  let (same, fx) = run([@core.DictateAbort], start=latched)
  assert_eq(same.mode, latched.mode)
  assert_eq(fx, [])
}

///|
test "talk: hearing nothing types nothing" {
  let (w, fx) = run([
    talk_down(selection="the line"),
    @core.DictateUp(now_ms=1600L),
    @core.Final(take=1, heard=false, ["uh"]),
  ])
  assert_eq(w.mode, @core.Notice(@core.nothing_recorded, notice_id=1))
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.MicStop(take=1, quote="the line", cuts=[]),
    @core.ExpirePreview(1),
  ])
}

///|
test "talk: before voice is ready it loads and only shows a notice" {
  let (w, fx) = run([talk_down()], start=@core.World::default())
  assert_eq(w.voice, @core.Preparing)
  assert_eq(w.mode, @core.Notice("Preparing voice…", notice_id=1))
  assert_eq(fx, [
    @core.ReloadVoiceModel(@core.Config::default().voice_model),
    @core.ExpirePreview(1),
  ])
}

///|
test "held talk and Speak takes ignore each other's key" {
  let (talking, _) = run([talk_down()])
  let (still, fx) = run(
    [
      @core.SpeakDown(selection="", now_ms=1010L, aim=Off),
      @core.SpeakUp(now_ms=1900L),
    ],
    start=talking,
  )
  assert_eq(still.mode, talking.mode)
  assert_eq(fx, [])
  let (speaking, _) = run([@core.SpeakDown(selection="q", now_ms=0L, aim=Off)])
  let (same, more) = run(
    [talk_down(at=10L), @core.DictateAbort, @core.DictateUp(now_ms=900L)],
    start=speaking,
  )
  assert_eq(same.mode, speaking.mode)
  assert_eq(more, [])
}

///|
test "a talk press stops a latched Speak or point take, pasting the queue" {
  for aim in [@core.Off, On(button_anchor("Share"))] {
    let (w, fx) = run([
      @core.SpeakDown(selection="q", now_ms=0L, aim~),
      @core.SpeakUp(now_ms=100L),
      talk_down(at=900L),
      @core.DictateUp(now_ms=950L),
    ])
    assert_true(
      w.mode is @core.Transcribing(_, dest=PasteQueue(editable=true), ..),
    )
    assert_true(fx.iter().any(fn(f) { f is MicStop(..) }))
  }
}

///|
test "talk does nothing while a note is being drafted" {
  let (drafting, _) = run([@core.Capture(selection="", aim=Off)])
  let (w, fx) = run([talk_down()], start=drafting)
  assert_eq(w.mode, drafting.mode)
  assert_eq(fx, [])
}

///|
test "a latched talk take splits at each selection, from nothing selected too" {
  let (w, fx) = run(
    [
      talk_down(),
      @core.DictateUp(now_ms=1100L),
      @core.Reselect(selection="second", frame=100),
      talk_down(at=3000L),
      @core.Final(take=1, heard=true, ["one", "two"]),
    ],
    start=keeping(),
  )
  assert_eq(w.stack(stack_id(0)).notes, [
    @core.Note::new(body="one"),
    @core.Note::new(anchor=Passage("second"), body="two"),
  ])
  assert_true(fx.contains(@core.MicStop(take=1, quote="second", cuts=[100])))
}

///|
/// A latched Speak take about "first", then a point mark on `aim` at `frame`.
fn marked(aim : @core.Aim, frame~ : Int32 = 100) -> @core.World {
  let (w, _) = run([
    @core.SpeakDown(selection="first", now_ms=1000L, aim=Off),
    @core.SpeakUp(now_ms=1100L),
    @core.PointMark(aim~, frame~),
  ])
  w
}

///|
test "a point mark closes the open part and opens an element part" {
  let el = button_anchor("Share")
  let w = marked(On(el))
  assert_eq(
    w.mode,
    @core.Recording(
      closed=[
        {
          draft: @core.Draft::new(target=Passage("first")),
          until_frame: 100,
          saved: false,
        },
      ],
      @core.Draft::new(target=Element(el)),
      dest=@core.IntoStack,
      latched=true,
      down_ms=1000L,
    ),
  )
  let (done, fx) = run(
    [
      @core.SpeakDown(selection="", now_ms=3000L, aim=Off),
      @core.Final(take=1, heard=true, ["one", "two"]),
    ],
    start=w,
  )
  assert_eq(done.stack(stack_id(0)).notes, [
    @core.Note::new(anchor=Passage("first"), body="one"),
    @core.Note::new(anchor=Element(el), body="two"),
  ])
  assert_true(fx.contains(@core.MicStop(take=1, quote="", cuts=[100])))
}

///|
test "a seeking point mark takes the element that answers" {
  let el = button_anchor("Share")
  let (w, _) = run([@core.AimElement(el)], start=marked(Seeking))
  match w.mode {
    Recording(d, ..) => assert_eq(d.target, Element(el))
    _ => fail("expected Recording")
  }
  assert_eq(closed_of(w.mode).length(), 1)
}

///|
test "a point mark with no audio since the last split replaces the open part" {
  let first = button_anchor("Share")
  let second = button_anchor("Done")
  let (w, _) = run(
    [@core.PointMark(aim=On(second), frame=100)],
    start=marked(On(first)),
  )
  assert_eq(closed_of(w.mode).length(), 1)
  match w.mode {
    Recording(d, ..) => assert_eq(d.element(), Some(second))
    _ => fail("expected Recording")
  }
}

///|
test "a point mark is ignored outside a latched stack take" {
  let mark = @core.PointMark(aim=On(button_anchor("Share")), frame=100)
  let held : Array[Array[@core.Event]] = [
    [@core.SpeakDown(selection="q", now_ms=0L, aim=Off)],
    [talk_down()],
    [@core.Capture(selection="q", aim=Off)],
    [],
  ]
  for events in held {
    let (before, _) = run(events)
    let (after, fx) = run([mark], start=before)
    assert_eq(after, before)
    assert_eq(fx, [])
  }
}

///|
test "with neither voice key bound the point key still stops a latched take" {
  let (start, _) = run([@core.SetDictateKey(None)])
  let (w, fx) = run(
    [
      @core.SpeakDown(selection="", now_ms=0L, aim=Seeking),
      @core.SpeakUp(now_ms=100L),
      @core.PointMark(aim=Seeking, frame=100),
    ],
    start~,
  )
  assert_true(w.mode is @core.Transcribing(_, ..))
  assert_true(fx.iter().any(fn(f) { f is MicStop(..) }))
}

///|
/// Run `reads` through the watch, feeding each confirmed change to the take.
fn watched(
  w : @core.World,
  watch : @core.SelectionWatch,
  reads : Array[(String, Int32)],
) -> (@core.World, @core.SelectionWatch) {
  let mut w = w
  let mut watch = watch
  for r in reads {
    let (next, ev) = watch.read(read=Some(r.0), frame=r.1)
    watch = next
    if ev is Some(event) {
      w = @core.step(w, event).0
    }
  }
  (w, watch)
}

///|
test "after a point mark only a changed selection splits from the element" {
  let w = marked(On(button_anchor("Share")))
  assert_true(w.mode.splits_on_selection())
  // The watcher has been running since the latch, on the take's selection.
  let watch = @core.SelectionWatch::new(seen="first")
  let (same, watch) = watched(w, watch, [("first", 150), ("first", 175)])
  assert_eq(same, w)
  let (split, _) = watched(w, watch, [("second", 200), ("second", 225)])
  assert_eq(closed_of(split.mode).length(), 2)
  match split.mode {
    Recording(d, ..) => assert_eq(d.quote(), "second")
    _ => fail("expected Recording")
  }
}

///|
test "a point take splits on a selection only once it has been marked" {
  let el = button_anchor("Share")
  let (fresh, _) = run([
    @core.SpeakDown(selection="", now_ms=1000L, aim=On(el)),
    @core.SpeakUp(now_ms=1100L),
  ])
  assert_true(!fresh.mode.splits_on_selection())
  let (w, _) = run([@core.PointMark(aim=Seeking, frame=100)], start=fresh)
  assert_true(w.mode.splits_on_selection())
  // Its watch starts blind, so what is already selected is the baseline.
  let watch = @core.SelectionWatch::new()
  let (same, watch) = watched(w, watch, [("old", 150), ("old", 175)])
  assert_eq(same, w)
  let (split, _) = watched(w, watch, [("new", 200), ("new", 225)])
  assert_eq(closed_of(split.mode).length(), 2)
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
  assert_eq(w.stack(stack_id(0)).notes, [expected])
  assert_eq(
    w.mode,
    @core.VoicePreview(stack=stack_id(0), index=0, preview_id=1),
  )
  assert_true(fx.contains(@core.Save))
  assert_true(!@core.floats_voice_tab(w.mode))
}

///|
test "point take hangs its tab under the element, not the floor" {
  let el = button_anchor("Share")
  let (w, _) = run([@core.SpeakDown(selection="", now_ms=100L, aim=On(el))])
  assert_true(!@core.floats_voice_tab(w.mode))
  let (plain, _) = run([@core.SpeakDown(selection="", now_ms=100L, aim=Off)])
  assert_true(@core.floats_voice_tab(plain.mode))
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
  assert_eq(w.stack(stack_id(0)).notes, [@core.Note::new(anchor=Element(el))])
  assert_eq(fx, [@core.Save])
  let (w2, _) = run([
    @core.Capture(selection="", aim=On(el)),
    @core.Edit("  fix the label "),
    @core.Commit,
  ])
  assert_eq(w2.stack(stack_id(0)).notes, [
    @core.Note::new(body="fix the label", anchor=Element(el)),
  ])
}

///|
test "paste exports a passage note and an element note together" {
  let el = button_anchor("Share")
  let (w, fx) = run([
    @core.Capture(selection="a passage", aim=Off),
    @core.Edit("about it"),
    @core.Commit,
    @core.Capture(selection="", aim=On(el)),
    @core.Edit("and this"),
    @core.Commit,
    @core.Paste(target_editable=true),
  ])
  assert_eq(w.stack(stack_id(0)).notes, [])
  let pasted = fx.filter(fn(f) { f is PasteText(_) })
  assert_eq(pasted, [
    @core.PasteText(
      "> a passage\n\nabout it\n\n---\n\n> Element: Finder · texoport · button \"Share\"\n\nand this",
    ),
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
  assert_eq(w.stack(stack_id(0)).notes, [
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
  assert_eq(w.stack(stack_id(0)).notes, [@core.Note::new(body="still here")])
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
  assert_eq(w.stack(stack_id(0)).notes, notes)
  assert_eq(
    w.mode,
    @core.VoicePreview(stack=stack_id(0), index=2, preview_id=1),
  )
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.ClosePart(take=1, index=0, frame=100),
    @core.ClosePart(take=1, index=1, frame=200),
    @core.MicStop(take=1, quote="third", cuts=[100, 200]),
    @core.Save,
    @core.ExpirePreview(1),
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
  assert_eq(w.stack(stack_id(0)).notes, notes)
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
  assert_eq(w.stack(stack_id(0)).notes, [])
}

///|
test "only a latched stack take reselects: held and point takes ignore it" {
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

  let (talking, _) = run([
    talk_down(),
    @core.Reselect(selection="second", frame=100),
  ])
  assert_eq(
    talking.mode,
    @core.Recording(
      closed=[],
      @core.Draft::new(),
      dest=@core.IntoApp(editable=true),
      latched=false,
      down_ms=1000L,
    ),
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
    @core.Reselect(selection="", frame=100),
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
  assert_eq(w.stack(stack_id(0)).notes, [])
  assert_eq(w.mode, @core.Notice(@core.split_failed_copied, notice_id=1))
  assert_eq(fx, [
    @core.MicStart(take=1),
    @core.ClosePart(take=1, index=0, frame=100),
    @core.MicStop(take=1, quote="second", cuts=[100]),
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
test "Select changes the active queue without saving" {
  let (w, fx) = run([@core.Select(stack_id(2))])
  assert_eq(w.active, stack_id(2))
  assert_eq(fx, [])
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
test "Discard after switching queue removes the preview note from its own queue" {
  let w = preview_then_other_queue()
  let spoken = @core.Note::new(anchor=Passage("sel"), body="spoken")
  assert_eq(w.preview_note(), Some(spoken))
  let (done, fx) = run([@core.DiscardVoicePreview], start=w)
  assert_eq(done.mode, @core.Idle)
  assert_eq(done.stack(stack_id(0)).notes, [])
  assert_eq(done.stack(stack_id(1)).notes, [@core.Note::new(body="other")])
  assert_eq(fx, [@core.Save])
}

///|
test "Edit after switching queue takes the preview note back to its own queue" {
  let w = preview_then_other_queue()
  let (done, _) = run([@core.EditVoicePreview], start=w)
  assert_eq(done.active, stack_id(0))
  assert_eq(done.stack(stack_id(0)).notes, [])
  assert_eq(done.stack(stack_id(1)).notes, [@core.Note::new(body="other")])
  assert_eq(
    done.mode,
    @core.Drafting(
      @core.Draft::new(target=Passage("sel"), body="spoken"),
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
test "a closed part is saved as soon as its transcript arrives" {
  let (w, fx) = run(
    [@core.PartFinal(take=1, index=0, heard=true, until=100, " one ")],
    start=session(start=keeping()),
  )
  assert_eq(w.stack(stack_id(0)).notes, [
    @core.Note::new(anchor=Passage("first"), body="one"),
  ])
  assert_eq(fx, [@core.Save])
  assert_true(w.mode is @core.Recording(_, closed=[{ saved: true, .. }], ..))
  // The take's end adds only the parts not saved yet.
  let (done, _) = run(
    [talk_down(at=3000L), @core.Final(take=1, heard=true, ["", "two"])],
    start=w,
  )
  assert_eq(done.stack(stack_id(0)).notes, [
    @core.Note::new(anchor=Passage("first"), body="one"),
    @core.Note::new(anchor=Passage("second"), body="two"),
  ])
  assert_eq(
    done.mode,
    @core.VoicePreview(stack=stack_id(0), index=1, preview_id=1),
  )
}

///|
test "a part transcript for another take, or one already saved, is ignored" {
  let w = session(start=keeping())
  let (stale, fx) = run(
    [@core.PartFinal(take=7, index=0, heard=true, until=100, "one")],
    start=w,
  )
  assert_eq(stale, w)
  assert_eq(fx, [])
  let (once, _) = run(
    [@core.PartFinal(take=1, index=0, heard=true, until=100, "one")],
    start=w,
  )
  let (twice, fx) = run(
    [@core.PartFinal(take=1, index=0, heard=true, until=100, "one again")],
    start=once,
  )
  assert_eq(twice, once)
  assert_eq(fx, [])
}

///|
test "a part that arrives after the take stopped is still saved first" {
  let (w, fx) = run(
    [
      talk_down(at=3000L),
      @core.PartFinal(take=1, index=0, heard=true, until=100, "one"),
      @core.Final(take=1, heard=true, ["", "two"]),
    ],
    start=session(start=keeping()),
  )
  assert_eq(w.stack(stack_id(0)).notes, [
    @core.Note::new(anchor=Passage("first"), body="one"),
    @core.Note::new(anchor=Passage("second"), body="two"),
  ])
  assert_true(fx.contains(@core.Save))
}

///|
test "a silent last part after saved parts ends quietly" {
  let (w, fx) = run(
    [
      @core.PartFinal(take=1, index=0, heard=true, until=100, "one"),
      talk_down(at=3000L),
      @core.Final(take=1, heard=false, ["", "uh"]),
    ],
    start=session(start=keeping()),
  )
  assert_eq(w.mode, @core.Idle)
  assert_eq(w.stack(stack_id(0)).notes.length(), 1)
  assert_true(!fx.iter().any(fn(f) { f is ExpirePreview(_) }))
}

///|
test "a pasting session pastes parts saved early with the rest" {
  let (w, fx) = run(
    [
      @core.PartFinal(take=1, index=0, heard=true, until=100, "one"),
      talk_down(at=3000L),
      @core.Final(take=1, heard=true, ["", "two"]),
    ],
    start=session(),
  )
  let notes = [
    @core.Note::new(anchor=Passage("first"), body="one"),
    @core.Note::new(anchor=Passage("second"), body="two"),
  ]
  assert_eq(w.stack(stack_id(0)).notes, [])
  assert_true(fx.contains(@core.PasteText(@core.compose(notes))))
}

///|
test "cancelling a session keeps the parts already saved" {
  let (w, fx) = run(
    [
      @core.PartFinal(take=1, index=0, heard=true, until=100, "one"),
      @core.Cancel,
    ],
    start=session(),
  )
  assert_eq(w.mode, @core.Idle)
  assert_eq(w.stack(stack_id(0)).notes, [
    @core.Note::new(anchor=Passage("first"), body="one"),
  ])
  assert_eq(fx, [@core.Save, @core.MicCancel])
}

///|
test "recovery: a session's unsaved parts and where each starts" {
  let w = session()
  assert_eq(w.mode.pending_parts(), [
    { note: @core.Note::new(anchor=Passage("first")), from_frame: 0, },
    { note: @core.Note::new(anchor=Passage("second")), from_frame: 100, },
  ])
  // A part saved while the take ran is no longer at risk; the next one
  // starts where its cut landed, not at the selection's mark.
  let (saved, _) = run(
    [@core.PartFinal(take=1, index=0, heard=true, until=130, "one")],
    start=w,
  )
  assert_eq(saved.mode.pending_parts(), [
    { note: @core.Note::new(anchor=Passage("second")), from_frame: 130, },
  ])
  // Still at risk while the last part transcribes, pasting or not.
  let (stopped, _) = run([talk_down(at=3000L)], start=saved)
  assert_true(stopped.mode is Transcribing(_, dest=PasteQueue(_), ..))
  assert_eq(stopped.mode.pending_parts(), saved.mode.pending_parts())
}

///|
test "recovery: held talk takes and finished takes leave nothing to recover" {
  let (held, _) = run([talk_down(selection="the line")])
  assert_eq(held.mode.pending_parts(), [])
  let (done, _) = run(
    [talk_down(at=3000L), @core.Final(take=1, heard=true, ["one", "two"])],
    start=session(),
  )
  assert_eq(done.mode.pending_parts(), [])
}

///|
test "recovery: the document round-trips every anchor, empty bodies included" {
  let parts : Array[@core.PendingPart] = [
    { note: @core.Note::new(anchor=Passage("a \"quote\"")), from_frame: 0, },
    {
      note: @core.Note::new(
        anchor=Element(button_anchor("Share")),
        body="typed",
      ),
      from_frame: 120,
    },
    { note: @core.Note::new(), from_frame: 4500, },
  ]
  assert_eq(@core.parse_recovery_json(@core.recovery_json(parts)), Ok(parts))
  assert_true(
    @core.parse_recovery_json("{\"version\":2,\"parts\":[]}") is Err(_),
  )
  assert_true(@core.parse_recovery_json("not json") is Err(_))
}

///|
test "recovery: decoded parts become notes on the active queue" {
  let pending : Array[@core.PendingPart] = [
    { note: @core.Note::new(anchor=Passage("first")), from_frame: 0, },
    { note: @core.Note::new(), from_frame: 100, },
    { note: @core.Note::new(anchor=Passage("third")), from_frame: 200, },
  ]
  let (w, fx) = run([@core.Recovered(pending, heard=true, ["one", "two", ""])])
  assert_eq(w.stack(stack_id(0)).notes, [
    @core.Note::new(anchor=Passage("first"), body="one"),
    @core.Note::new(body="two"),
  ])
  assert_eq(w.mode, @core.Notice(@core.recovered_notice(2), notice_id=1))
  assert_eq(fx, [@core.Save, @core.ExpirePreview(1)])
}

///|
test "recovery: nothing heard adds nothing, and a running take is not covered" {
  let pending : Array[@core.PendingPart] = [
    { note: @core.Note::new(), from_frame: 0, },
  ]
  let (quiet, fx) = run([@core.Recovered(pending, heard=true, [""])])
  assert_eq(quiet.mode, @core.Idle)
  assert_eq(fx, [])
  let w = session()
  let (busy, fx) = run(
    [@core.Recovered(pending, heard=true, ["older words"])],
    start=w,
  )
  assert_eq(busy.mode, w.mode)
  assert_eq(busy.stack(stack_id(0)).notes, [@core.Note::new(body="older words")])
  assert_eq(fx, [@core.Save])
}

///|
test "settings: picking the second tap saves the config" {
  let (w, fx) = run([@core.SetDictateTap(TapKeeps)])
  assert_eq(w.record.config.dictate_tap, TapKeeps)
  assert_eq(fx, [@core.SaveConfig])
  let (_, fx) = run([@core.SetDictateTap(TapKeeps)], start=w)
  assert_eq(fx, [])
}
