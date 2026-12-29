///|
/// Watching the selection during a latched take: a change counts only once
/// reads in a row agree, so a drag (which changes the text on every read) is
/// dated to its first read and splits the take just once.

///|
/// Reads that must agree on a new selection, and on there being none: a click
/// that starts the next selection clears the last one for a moment.
let reselect_reads : Int32 = 2

///|
let deselect_reads : Int32 = 3

///|
#derive(Eq, Debug)
pub(all) struct SelectionWatch {
  /// A differing selection, the frame it was first seen at, and how many reads
  /// in a row have agreed on it.
  pending : (String, Int32, Int32)?
  /// The app has reported the open part's own selection, so it can be believed
  /// when it reports none.
  seen : Bool
}

///|
pub fn SelectionWatch::new() -> SelectionWatch {
  { pending: None, seen: false, }
}

///|
/// Feed one selection read (`None` when nothing can be told from it, "" when
/// nothing is selected) against `current`, the open part's quote. Returns the
/// next watch and, when the change is confirmed, the `Reselect` to emit.
pub fn SelectionWatch::read(
  self : SelectionWatch,
  current~ : String,
  read~ : String?,
  frame~ : Int32,
) -> (SelectionWatch, Event?) {
  let settled = { ..self, pending: None, }
  guard read is Some(text) else { return (settled, None) }
  let now = trimmed(text)
  if now == trimmed(current) {
    return ({ pending: None, seen: !now.is_empty(), }, None)
  }
  let cleared = now.is_empty()
  guard !cleared || self.seen else { return (settled, None) }
  let (first, reads) = match self.pending {
    Some((before, first, reads)) if trimmed(before) == now => (first, reads + 1)
    // Still dragging: the change began with the drag.
    Some((before, first, _)) if !cleared && !trimmed(before).is_empty() =>
      (first, 1)
    _ => (frame, 1)
  }
  if reads < (if cleared { deselect_reads } else { reselect_reads }) {
    return ({ ..self, pending: Some((text, first, reads)), }, None)
  }
  (
    { pending: None, seen: !cleared, },
    Some(Reselect(selection=text, frame=first)),
  )
}
