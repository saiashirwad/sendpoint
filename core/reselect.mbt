///|
/// Watching the selection during a latched take: a change counts only once
/// two reads in a row agree, so a drag (which changes the text on every read)
/// is dated to its first read and splits the take just once.

///|
#derive(Eq, Debug)
pub(all) struct SelectionWatch {
  /// A differing selection seen once, and the frame it was first seen at.
  pending : (String, Int32)?
}

///|
pub fn SelectionWatch::new() -> SelectionWatch {
  { pending: None, }
}

///|
/// Feed one selection read (`None` when the app answered nothing) against
/// `current`, the open part's quote. Returns the next watch and, when the
/// change is confirmed, the `Reselect` to emit. A cleared or unchanged
/// selection never splits.
pub fn SelectionWatch::read(
  self : SelectionWatch,
  current~ : String,
  read~ : String?,
  frame~ : Int32,
) -> (SelectionWatch, Event?) {
  match read {
    None => ({ pending: None, }, None)
    Some(text) if trimmed(text).is_empty() || trimmed(text) == trimmed(current) =>
      ({ pending: None, }, None)
    Some(text) =>
      match self.pending {
        Some((pending, pending_frame)) if trimmed(pending) == trimmed(text) =>
          (
            { pending: None, },
            Some(Reselect(selection=text, frame=pending_frame)),
          )
        Some((_, pending_frame)) =>
          ({ pending: Some((text, pending_frame)), }, None)
        None => ({ pending: Some((text, frame)), }, None)
      }
  }
}
