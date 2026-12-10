///|
/// Watching the selection during a latched take: a split happens only when the
/// selected text itself changes from what it last was, and counts only once two
/// reads in a row agree, so a drag (which changes the text on every read) is
/// dated to its first read and splits the take just once.

///|
/// Whether a selection change splits the take: a latched stack take, except
/// that a point take stays on its element. Only after a point mark (the take
/// has closed parts) can a new selection split away from an element part.
pub fn Mode::splits_on_selection(self : Mode) -> Bool {
  match self {
    Recording(d, closed~, dest=IntoStack, latched=true, ..) =>
      !d.pointing() || !closed.is_empty()
    _ => false
  }
}

///|
#derive(Eq, Debug)
pub(all) struct SelectionWatch {
  /// The selected text last settled on; `None` until the first read gives a
  /// baseline.
  seen : String?
  /// A differing selection seen once, and the frame it was first seen at.
  pending : (String, Int32)?
}

///|
/// `seen` is the selection the take started on, when that is known.
pub fn SelectionWatch::new(seen? : String) -> SelectionWatch {
  { seen, pending: None, }
}

///|
/// Feed one selection read (`None` when the app answered nothing). Returns the
/// next watch and, when a change is confirmed, the `Reselect` to emit. A
/// cleared or unchanged selection never splits, and clearing it does not forget
/// what was last selected.
pub fn SelectionWatch::read(
  self : SelectionWatch,
  read~ : String?,
  frame~ : Int32,
) -> (SelectionWatch, Event?) {
  let settled = { ..self, pending: None, }
  guard read is Some(text) else { return (settled, None) }
  guard self.seen is Some(seen) else {
    return ({ ..settled, seen: Some(text), }, None)
  }
  guard !trimmed(text).is_empty() && trimmed(text) != trimmed(seen) else {
    return (settled, None)
  }
  match self.pending {
    Some((pending, pending_frame)) if trimmed(pending) == trimmed(text) =>
      (
        { seen: Some(text), pending: None, },
        Some(Reselect(selection=text, frame=pending_frame)),
      )
    Some((_, pending_frame)) =>
      ({ ..self, pending: Some((text, pending_frame)), }, None)
    None => ({ ..self, pending: Some((text, frame)), }, None)
  }
}
