///|
/// Stack identity and stack record combining name, prompt, and notes.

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
#derive(Eq, Debug)
pub(all) struct Frame {
  path : String
  elapsed : String
  label : String
}

///|
pub fn Frame::new(
  path~ : String,
  elapsed~ : String = "",
  label~ : String = "",
) -> Frame {
  { path, elapsed, label, }
}

///|
#derive(Eq, Debug)
pub(all) struct Note {
  quote : String
  body : String
  frames : Array[Frame]
  contact_sheet : String
}

///|
pub fn Note::new(
  quote~ : String = "",
  body~ : String = "",
  frames~ : Array[Frame] = [],
  contact_sheet~ : String = "",
) -> Note {
  { quote, body, frames, contact_sheet, }
}

///|
#derive(Eq, Debug)
pub(all) struct Stack {
  name : String
  notes : Array[Note]
}

///|
pub fn default_stack_name(index : Int32) -> String {
  if index <= 0 {
    "Queue"
  } else {
    "Queue \{index + 1}"
  }
}

///|
pub fn Stack::empty(name : String) -> Stack {
  { name, notes: [], }
}

///|
pub fn Stack::default_all() -> FixedArray[Stack] {
  FixedArray::makei(stack_count, fn(i) { Stack::empty(default_stack_name(i)) })
}

///|
pub fn Stack::with_notes(self : Stack, notes : Array[Note]) -> Stack {
  { ..self, notes: notes.copy(), }
}

///|
pub fn Stack::push_note(self : Stack, note : Note) -> Stack {
  let notes = self.notes.copy()
  notes.push(note)
  { ..self, notes, }
}

///|
pub fn Stack::pop_note(self : Stack) -> (Stack, Note?) {
  guard !self.notes.is_empty() else { return (self, None) }
  let notes = self.notes.copy()
  let popped = notes.pop()
  ({ ..self, notes, }, popped)
}
