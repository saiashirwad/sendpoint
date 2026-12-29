///|
/// Transcription history: what a transition leaves to remember. Derived from
/// the world before and after an event, so the state machine itself does not
/// know about it. Nothing is recorded unless `Config::keep_history` is on.

///|
/// How a take ended.
#derive(Eq, Debug)
pub(all) enum TakeOutcome {
  /// Saved as a note, or several for a split take.
  Kept
  /// Added to the note being drafted, which may still be dropped.
  Drafted
  /// Typed into the focused app.
  Pasted
  /// Put on the clipboard: no text field had focus, or a split take came back
  /// with the wrong number of parts.
  Copied
  /// Nothing was said, or nothing was left after cleanup.
  Empty
  /// The microphone or the model failed.
  Failed
}

///|
pub fn TakeOutcome::name(self : TakeOutcome) -> String {
  match self {
    Kept => "kept"
    Drafted => "drafted"
    Pasted => "pasted"
    Copied => "copied"
    Empty => "empty"
    Failed => "failed"
  }
}

///|
pub fn VoiceDest::name(self : VoiceDest) -> String {
  match self {
    IntoNote => "note"
    IntoStack | PasteStack(..) => "queue"
    IntoApp(..) => "dictation"
  }
}

///|
#derive(Eq, Debug)
pub(all) struct TakePart {
  anchor : Anchor
  /// The transcript as the voice model gave it.
  raw : String
  /// The transcript after cleanup and replacements.
  text : String
  /// The note this part was saved in.
  note_id : Int64?
}

///|
/// A finished voice take: text and outcome only, never audio. The host adds
/// when it started, how long it ran and the app it was spoken over.
#derive(Eq, Debug)
pub(all) struct TakeRecord {
  model : VoiceModel
  dest : VoiceDest
  /// Whether the voice activity detector heard speech.
  heard : Bool
  outcome : TakeOutcome
  parts : Array[TakePart]
}

///|
/// What happened to a note.
#derive(Eq, Debug)
pub(all) enum NoteEvent {
  Created
  Edited
  Deleted
  Pasted
  /// Pasted with no text field focused: copied, and left in the queue.
  Copied
  Cleared
  /// Put back by undoing a paste or clear.
  Undone
}

///|
pub fn NoteEvent::name(self : NoteEvent) -> String {
  match self {
    Created => "created"
    Edited => "edited"
    Deleted => "deleted"
    Pasted => "pasted"
    Copied => "copied"
    Cleared => "cleared"
    Undone => "undone"
  }
}

///|
fn draft_anchor(draft : Draft) -> Anchor {
  draft_to_note(draft).anchor
}

///|
/// The take `event` finished, if it did. A cancelled take has no transcript
/// and leaves no record.
fn finished_take(before : World, event : Event, after : World) -> TakeRecord? {
  guard before.mode
    is (Recording(draft, closed~, dest~, ..)
    | Transcribing(draft, closed~, dest~)) else {
    return None
  }
  let config = before.record.config
  let model = config.voice_model
  match event {
    VoiceFailed(take~, _) if take == before.take =>
      Some({ model, dest, heard: false, outcome: Failed, parts: [], })
    Final(take~, heard~, raws) if take == before.take => {
      let texts = raws.map(raw => trimmed(transcript_text(raw, heard~, config)))
      let outcome : TakeOutcome = if texts.iter().all(t => t.is_empty()) {
        Empty
      } else if after.next_note > before.next_note {
        Kept
      } else {
        match after.mode {
          Drafting(_, ..) => Drafted
          Idle => Pasted
          _ => Copied
        }
      }
      let drafts = closed.map(s => s.draft)
      drafts.push(draft)
      // Only a split take has one draft per part; its notes took their ids in
      // part order. Any other take is all about the one draft and its note.
      let split = drafts.length() > 1 && drafts.length() == raws.length()
      let mut next_note = before.next_note
      let parts : Array[TakePart] = []
      for i, raw in raws {
        let text = texts[i]
        let note_id = if outcome is Kept && !text.is_empty() {
          Some(next_note)
        } else {
          None
        }
        if split && note_id is Some(_) {
          next_note += 1L
        }
        parts.push({
          anchor: if split {
            draft_anchor(drafts[i])
          } else if closed.is_empty() {
            draft_anchor(draft)
          } else {
            Free
          },
          raw,
          text,
          note_id,
        })
      }
      Some({ model, dest, heard, outcome, parts, })
    }
    _ => None
  }
}

///|
/// Every saved note the world holds: the queued ones, and the id of one
/// reopened in the draft (with no content, since the draft is still open).
fn held_notes(w : World) -> Map[Int64, Note?] {
  let held : Map[Int64, Note?] = Map([])
  for stack in w.persisted_stacks() {
    for note in stack.notes {
      held[note.id] = Some(note)
    }
  }
  if w.mode.draft() is Some(d) && d.note_id != 0L {
    held[d.note_id] = None
  }
  held
}

///|
fn note_events(
  before : World,
  event : Event,
  after : World,
) -> Array[(NoteEvent, Array[Int64])] {
  let ids = fn(notes : Array[Note]) { notes.map(n => n.id) }
  // A paste or clear that did something always shows a toast or notice.
  let shown = after.toast_seq != before.toast_seq
  let undone = after.undo.map(u => ids(u.notes)).unwrap_or([])
  let queue : (NoteEvent, Array[Int64])? = match event {
    PasteSent(id) if before.undo is Some(u) && u.sending == Some(id) =>
      Some((Pasted, ids(u.notes)))
    Paste(target_editable=false) if shown =>
      Some((Copied, ids(after.active_stack().notes)))
    Final(_, ..) if before.mode
      is Transcribing(_, dest=PasteStack(editable=false), ..) &&
      after.next_note > before.next_note =>
      Some((Copied, ids(after.active_stack().notes)))
    Clear if shown => Some((Cleared, undone))
    UndoPaste =>
      if before.undo is Some(u) && after.undo is None {
        Some((Undone, ids(u.notes)))
      } else {
        None
      }
    _ => None
  }
  let created : Array[Int64] = []
  for id = before.next_note; id < after.next_note; id = id + 1L {
    created.push(id)
  }
  let was = held_notes(before)
  let now = held_notes(after)
  let edited : Array[Int64] = []
  let deleted : Array[Int64] = []
  for id, old in was {
    match (old, now.get(id)) {
      // Committed again after being reopened, or changed in its queue.
      (None, Some(Some(_))) => edited.push(id)
      (Some(a), Some(Some(b))) if a != b => edited.push(id)
      (_, Some(_)) => ()
      (_, None) =>
        if !(queue is Some((Pasted | Cleared, gone)) && gone.contains(id)) {
          deleted.push(id)
        }
    }
  }
  let out : Array[(NoteEvent, Array[Int64])] = [
    (Created, created),
    (Edited, edited),
    (Deleted, deleted),
  ]
  if queue is Some(q) {
    out.push(q)
  }
  out.filter(e => !e.1.is_empty())
}

///|
fn history_effects(
  before : World,
  event : Event,
  after : World,
) -> Array[Effect] {
  guard after.record.config.keep_history && !(event is MeterTick(_)) else {
    return []
  }
  let effects : Array[Effect] = []
  if finished_take(before, event, after) is Some(record) {
    effects.push(LogTake(record))
  }
  for e in note_events(before, event, after) {
    effects.push(LogNotes(e.0, e.1))
  }
  effects
}
