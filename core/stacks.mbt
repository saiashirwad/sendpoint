///|
/// Stack identity, the note anchor and the stack record.

///|
#derive(Eq, Debug)
pub struct StackId(Int32)

///|
/// Construct a validated `StackId` in `0..<stack_count`.
///
/// ```mbt check
/// test {
///   assert_true(@core.StackId::from_int(0) is Some(_))
///   assert_true(@core.StackId::from_int(4) is None)
/// }
/// ```
pub fn StackId::from_int(index : Int32) -> StackId? {
  if index >= 0 && index < stack_count {
    Some(StackId(index))
  } else {
    None
  }
}

///|
/// Return the zero-based stack index (`0..=3`).
pub fn StackId::index(self : StackId) -> Int32 {
  self.0
}

///|
/// Return the first stack (`StackId(0)`).
pub fn StackId::first() -> StackId {
  StackId(0)
}

///|
/// Return all valid stack IDs in order.
pub fn StackId::all() -> ReadOnlyArray[StackId] {
  [StackId(0), StackId(1), StackId(2), StackId(3)]
}

///|
/// What a note is about. A passage is never the empty string: use
/// `Anchor::passage`, which maps empty text to `Free`.
#derive(Eq, Debug)
pub(all) enum Anchor {
  /// A quoted passage of selected text.
  Passage(String)
  /// A UI element found under the pointer.
  Element(ElementAnchor)
  /// Nothing: a plain note.
  Free
}

///|
/// The passage anchor for `text`; empty text anchors nothing.
pub fn Anchor::passage(text : String) -> Anchor {
  if text.is_empty() {
    Free
  } else {
    Passage(text)
  }
}

///|
/// A note: what it is about, and what was said about it. A `Free` note always
/// has a body. `id` is its row in the database and what history refers to; 0
/// until the note lands in a queue (`World::keep_notes`).
#derive(Eq, Debug)
pub(all) struct Note {
  id : Int64
  anchor : Anchor
  body : String
}

///|
pub fn Note::new(
  id~ : Int64 = 0L,
  anchor~ : Anchor = Free,
  body~ : String = "",
) -> Note {
  { id, anchor, body, }
}

///|
/// The quoted passage, or "" when the note is not about one.
pub fn Note::quote(self : Note) -> String {
  match self.anchor {
    Passage(q) => q
    Element(_) | Free => ""
  }
}

///|
/// The UI element a point note is about.
pub fn Note::element(self : Note) -> ElementAnchor? {
  match self.anchor {
    Element(el) => Some(el)
    Passage(_) | Free => None
  }
}

///|
/// A queue's notes. Its name is derived from its slot (`StackId::name`).
#derive(Eq, Debug)
pub(all) struct Stack {
  notes : Array[Note]
}

///|
/// Display name of the queue in this slot: "Queue", "Queue 2", ...
pub fn StackId::name(self : StackId) -> String {
  if self.0 <= 0 {
    "Queue"
  } else {
    "Queue \{self.0 + 1}"
  }
}

///|
pub fn Stack::empty() -> Stack {
  { notes: [], }
}

///|
pub fn Stack::default_all() -> FixedArray[Stack] {
  FixedArray::makei(stack_count, fn(_) { Stack::empty() })
}

///|
pub fn Stack::with_notes(notes : Array[Note]) -> Stack {
  { notes: notes.copy(), }
}

///|
pub fn Stack::remove_note(self : Stack, index : Int32) -> (Stack, Note?) {
  guard index >= 0 && index < self.notes.length() else { return (self, None) }
  let notes = self.notes.copy()
  let removed = notes.remove(index)
  ({ notes, }, Some(removed))
}
