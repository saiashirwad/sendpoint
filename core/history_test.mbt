///|
/// What each transition leaves in the history (`step_test.mbt` has `run`).

///|
fn recording() -> @core.World {
  run([@core.SetToggle(KeepHistory, true)]).0
}

///|
fn logs(
  events : Array[@core.Event],
  start~ : @core.World,
) -> (@core.World, Array[@core.Effect]) {
  let (w, effects) = run(events, start~)
  (w, effects.filter(e => e is (LogTake(_) | LogNotes(_, _))))
}

///|
let spoken : Array[@core.Event] = [
  SpeakDown(selection="sel", now_ms=0L, aim=Off),
  SpeakUp(now_ms=400L),
  Final(take=1, heard=true, ["um, hello there"]),
]

///|
test "nothing is logged while history is off" {
  let (_, effects) = logs(
    [..spoken, EditNote(index=0, body="x"), Clear, UndoPaste],
    start=ready(),
  )
  assert_eq(effects, [])
}

///|
test "turning history on and off is saved, and only logs what follows" {
  let (on, fx) = run([@core.SetToggle(KeepHistory, true)])
  assert_eq(fx, [@core.SaveConfig])
  assert_eq(run([@core.SetToggle(KeepHistory, true)], start=on).1, [])
  let (off, _) = run([@core.SetToggle(KeepHistory, false)], start=on)
  assert_eq(logs(spoken, start=off).1, [])
  assert_eq(run([@core.DeleteHistory], start=off).1, [@core.DeleteHistory])
}

///|
test "a kept take has raw and final text, its passage and its note" {
  let (w, effects) = logs(spoken, start=recording())
  assert_eq(effects, [
    @core.LogTake({
      take: 1,
      model: ParakeetEn,
      dest: IntoStack,
      heard: true,
      outcome: Kept,
      parts: [
        {
          anchor: Passage("sel"),
          raw: "um, hello there",
          text: w.active_stack().notes[0].body,
          note_id: Some(1L),
        },
      ],
    }),
    @core.LogNotes(Created, [1L]),
  ])
  assert_true(w.active_stack().notes[0].body != "um, hello there")
}

///|
test "a split take links each spoken part to its own note" {
  let (w, effects) = logs(
    [
      SpeakDown(selection="first", now_ms=0L, aim=Off),
      SpeakUp(now_ms=100L),
      Reselect(selection="second", frame=50),
      Reselect(selection="third", frame=90),
      SpeakStopNow,
      Final(take=1, heard=true, ["One.", "", "Three."]),
    ],
    start=recording(),
  )
  guard effects is [LogTake(record), LogNotes(Created, created)] else {
    fail("unexpected effects")
  }
  assert_eq(created, w.active_stack().notes.map(n => n.id))
  assert_eq(record.parts.map(p => (p.anchor, p.raw, p.note_id)), [
    (Passage("first"), "One.", Some(1L)),
    (Passage("second"), "", None),
    (Passage("third"), "Three.", Some(2L)),
  ])
}

///|
test "each way a take ends has its outcome" {
  let start = recording()
  let outcome = fn(events : Array[@core.Event]) {
    match logs(events, start~).1 {
      [LogTake(r), ..] => (r.dest.name(), r.outcome.name())
      _ => ("", "")
    }
  }
  let dictate = fn(editable : Bool, text : String) -> Array[@core.Event] {
    [
      DictateDown(now_ms=0L, target_editable=editable),
      DictateUp(now_ms=400L),
      Final(take=1, heard=true, [text]),
    ]
  }
  let into_note = fn(text : String) -> Array[@core.Event] {
    [
      Capture(selection="q", aim=Off),
      Edit("typed"),
      SpeakDown(selection="", now_ms=0L, aim=Off),
      SpeakUp(now_ms=400L),
      Final(take=1, heard=true, [text]),
    ]
  }
  let speak = spoken[:2].to_owned()
  assert_eq(outcome(spoken), ("queue", "kept"))
  assert_eq(outcome(dictate(true, "hi")), ("dictation", "pasted"))
  assert_eq(outcome(dictate(false, "hi")), ("dictation", "copied"))
  assert_eq(outcome(into_note("hi")), ("note", "drafted"))
  assert_eq(outcome(into_note(" ")), ("note", "empty"))
  assert_eq(
    outcome([..speak, Final(take=1, heard=false, [""])]),
    ("queue", "empty"),
  )
  assert_eq(
    outcome([..speak, VoiceFailed(take=1, ModelNotLoaded)]),
    ("queue", "failed"),
  )
  // A cancelled take, and a transcript that comes after it, leave nothing.
  assert_eq(
    outcome([..speak, Cancel, Final(take=1, heard=true, ["late"])]),
    ("", ""),
  )
}

///|
test "note events follow a note from spoken to undone" {
  let (w, _) = run(spoken, start=recording())
  let after = fn(events : Array[@core.Event]) { logs(events, start=w).1 }
  assert_eq(after([EditNote(index=0, body="x")]), [LogNotes(Edited, [1L])])
  assert_eq(after([DeleteNote(index=0)]), [LogNotes(Deleted, [1L])])
  assert_eq(after([DiscardVoicePreview]), [LogNotes(Deleted, [1L])])
  assert_eq(after([Paste(target_editable=false)]), [LogNotes(Copied, [1L])])
  let id = w.toast_seq + 1
  let paste = @core.Event::Paste(target_editable=true)
  let (pending, events) = logs([paste], start=w)
  assert_eq(events, [])
  assert_eq(pending.persisted_stacks(), w.record.stacks)
  assert_eq(after([paste, PasteRefused(id, ClipboardBusy), PasteSent(id)]), [])
  assert_eq(after([paste, PasteSent(id), UndoPaste]), [
    LogNotes(Pasted, [1L]),
    LogNotes(Undone, [1L]),
  ])
  assert_eq(after([Clear, UndoPaste]), [
    LogNotes(Cleared, [1L]),
    LogNotes(Undone, [1L]),
  ])
  // Reopening a note to edit it keeps its id; dropping it there deletes it.
  assert_eq(after([EditVoicePreview, Edit("a"), Edit("ab"), Commit]), [
    LogNotes(Edited, [1L]),
  ])
  assert_eq(after([EditVoicePreview, Cancel]), [LogNotes(Deleted, [1L])])
  // Pasting commits the open draft first.
  assert_eq(
    after([
      Capture(selection="", aim=Off),
      Edit("more"),
      Paste(target_editable=true),
      PasteSent(id),
    ]),
    [LogNotes(Created, [2L]), LogNotes(Pasted, [1L, 2L])],
  )
}
