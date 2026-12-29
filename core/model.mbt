///|
/// Core domain model for Sendpoint's pure state machine.

///|
pub let hybrid_hold_threshold_ms : Int64 = 250L

///|
/// Whether a note points at a UI element, as the shortcut that opens a draft
/// says (it becomes the draft's `Target`): the point shortcuts start `Seeking` (or `On` when the hit-test
/// already answered), every other note is `Off`. A point note never falls
/// back to a plain note: it keeps seeking until an element answers.
#derive(Eq, Debug)
pub(all) enum Aim {
  /// Not a point note: about the selected passage, or a free note.
  Off
  /// A point note still looking for the element under the pointer.
  Seeking
  /// A point note about this element.
  On(ElementAnchor)
}

///|
/// What a draft is about. `Seeking` is a point note still looking for the
/// element under the pointer: it never falls back to a plain note. A
/// `Passage` is never the empty string (see `Target::passage`).
#derive(Eq, Debug)
pub(all) enum Target {
  Free
  Passage(String)
  Seeking
  Element(ElementAnchor)
}

///|
/// The passage target for `text`; empty text targets nothing.
pub fn Target::passage(text : String) -> Target {
  if text.is_empty() {
    Free
  } else {
    Passage(text)
  }
}

///|
#derive(Eq, Debug)
pub(all) struct Draft {
  target : Target
  body : String
  /// The id of the saved note reopened in this draft, which keeps it when
  /// committed; 0 for a new note.
  note_id : Int64
}

///|
pub fn Draft::new(
  target~ : Target = Free,
  body~ : String = "",
  note_id~ : Int64 = 0L,
) -> Draft {
  { target, body, note_id, }
}

///|
/// The quoted passage, or "" when the draft is not about one.
pub fn Draft::quote(self : Draft) -> String {
  match self.target {
    Passage(q) => q
    Free | Seeking | Element(_) => ""
  }
}

///|
/// The element a point draft is about, once one has answered.
pub fn Draft::element(self : Draft) -> ElementAnchor? {
  match self.target {
    Element(el) => Some(el)
    Free | Passage(_) | Seeking => None
  }
}

///|
/// Whether the draft was opened by a point shortcut (seeking or on an element).
pub fn Draft::pointing(self : Draft) -> Bool {
  match self.target {
    Seeking | Element(_) => true
    Free | Passage(_) => false
  }
}

///|
/// A closed part of a splitting take: its draft, and the take's audio frame
/// (20 ms frames from the take's first sample) where the next part begins.
#derive(Eq, Debug)
pub(all) struct Slice {
  draft : Draft
  until_frame : Int32
}

///|
pub fn Draft::has_content(self : Draft) -> Bool {
  self.element() is Some(_) ||
  !trimmed(self.quote()).is_empty() ||
  !trimmed(self.body).is_empty()
}

///|
#derive(Eq, Debug)
pub(all) enum PanelView {
  Capture
  Settings
}

///|
/// What the last paste or clear took out of a queue, kept (here only) so
/// `UndoPaste` can put it back. `cleared` tells a clear from a paste.
/// `sending` is the id of a paste that hasn't reached the app yet: until
/// `PasteSent` or `PasteRefused` answers it, nothing else replaces this copy.
#derive(Eq, Debug)
pub(all) struct Undo {
  stack : StackId
  notes : Array[Note]
  cleared : Bool
  sending : Int32?
}

///|
/// Where a voice take's transcript goes.
#derive(Eq, Debug)
pub(all) enum VoiceDest {
  /// Into the note being drafted; the card stays open to edit.
  IntoNote
  /// Saved to the active stack as a new note.
  IntoStack
  /// Saved to the active stack, which is then pasted into the focused app: a
  /// session the dictate key ended. `editable` is whether a text field had
  /// focus then; without one the notes are copied, and stay in the queue.
  PasteStack(editable~ : Bool)
  /// Typed into the focused app (hold-to-dictate). `editable` is whether a
  /// text field had focus when the key went down; without one the transcript
  /// is copied instead.
  IntoApp(editable~ : Bool)
}

///|
#derive(Eq, Debug)
pub(all) enum Mode {
  Idle
  Drafting(Draft, queue_open~ : Bool, view~ : PanelView)
  /// Voice is loading before a take; `save` picks `IntoStack` over `IntoNote`
  /// once it is ready. Dictation never waits here: this card takes focus.
  VoiceSetup(Draft, save~ : Bool)
  /// The draft is the open (last) part of the take; `closed` are the earlier
  /// parts, oldest first, left behind when the selection changed.
  Recording(
    Draft,
    closed~ : Array[Slice],
    dest~ : VoiceDest,
    latched~ : Bool,
    down_ms~ : Int64,
  )
  Transcribing(Draft, closed~ : Array[Slice], dest~ : VoiceDest)
  /// The just-saved voice note, found in `stack` at `index` (see
  /// `World::preview_note`); it is never copied here.
  VoicePreview(stack~ : StackId, index~ : Int32, preview_id~ : Int32)
  PasteToast(toast_id~ : Int32)
  /// Brief one-line message (e.g. "Nothing recorded") that closes itself.
  Notice(String, notice_id~ : Int32)
}

///|
/// Whether the card is in a resting state where global Capture/Speak/Paste/Drawer
/// shortcuts can start a fresh interaction.
pub fn Mode::is_resting(self : Mode) -> Bool {
  match self {
    Idle | PasteToast(..) | VoicePreview(..) | Notice(_, ..) => true
    Drafting(_, ..)
    | VoiceSetup(_, ..)
    | Recording(_, ..)
    | Transcribing(_, ..) => false
  }
}

///|
/// The draft being typed, spoken into or set up, if any.
pub fn Mode::draft(self : Mode) -> Draft? {
  match self {
    Drafting(d, ..)
    | VoiceSetup(d, ..)
    | Recording(d, ..)
    | Transcribing(d, ..) => Some(d)
    Idle | PasteToast(..) | VoicePreview(..) | Notice(_, ..) => None
  }
}

///|
/// Active panel view: only `Drafting` can show Settings.
pub fn Mode::panel_view(self : Mode) -> PanelView {
  match self {
    Drafting(_, view~, ..) => view
    _ => Capture
  }
}

///|
/// Whether the edge-tally slips panel is pinned open for review.
pub fn Mode::is_queue_open(self : Mode) -> Bool {
  match self {
    Drafting(_, queue_open~, view=Capture) => queue_open
    _ => false
  }
}

///|
#derive(Eq, Debug)
pub(all) enum Voice {
  NotLoaded
  Preparing
  Downloading(Int32)
  Ready
  Unavailable(String)
}

///|
pub fn Voice::label(self : Voice) -> String {
  match self {
    NotLoaded => "Voice model not downloaded"
    Preparing => "Preparing voice…"
    Downloading(pct) => "Downloading voice model \{pct}%"
    Ready => ""
    Unavailable(reason) => reason
  }
}

///|
/// Notice shown when a saved voice note ends with nothing to keep.
pub let nothing_recorded : String = "Nothing recorded"

///|
/// Notice shown when a split take came back with a different number of
/// transcripts than it has parts: no note is made, the text is copied.
pub let split_failed_copied : String = "Take split failed — copied to clipboard"

///|
/// Notice shown when text meant for the focused app had no text field to go
/// to, so it went to the clipboard.
pub let no_text_field_copied : String = "No text field focused — copied to clipboard"

///|
/// Why text meant for the focused app was not sent to it.
fn refusal_reason(why : @input.Refusal) -> String {
  match why {
    NoTextField => "No text field focused"
    SecureField => "Password field focused"
    FocusChanged => "Focus moved"
    ModifiersHeld => "Keys still held"
    NoAccess => "Accessibility is off"
    ClipboardUnreadable | ClipboardBusy => "Clipboard is in use"
    KeysRejected | Busy | Empty => "Couldn't paste"
  }
}

///|
/// Why a voice take produced no transcript, beyond hearing nothing.
#derive(Eq, Debug)
pub(all) enum VoiceFailure {
  /// The microphone could not start (no input device, or the audio engine
  /// refused to run).
  MicUnavailable
  /// The take finished but no voice model was loaded to transcribe it.
  ModelNotLoaded
}

///|
pub fn VoiceFailure::message(self : VoiceFailure) -> String {
  match self {
    MicUnavailable => "Microphone didn't start"
    ModelNotLoaded => "Voice model isn't loaded"
  }
}

///|
#derive(Eq, Debug)
pub(all) struct Record {
  stacks : FixedArray[Stack]
  config : Config
}

///|
/// The whole state. `record` is what is persisted (queues and settings);
/// every other field is session state that is never saved.
#derive(Eq, Debug)
pub(all) struct World {
  record : Record
  active : StackId
  mode : Mode
  meter : Meter
  take : Int32
  voice : Voice
  undo : Undo?
  toast_seq : Int32
  /// The id the next kept note gets. The host starts it past every id the
  /// database knows, so an id never means two notes.
  next_note : Int64
  /// Why nothing is being saved, while the database cannot be used.
  storage_problem : String?
}

///|
/// Create the initial idle `World` with default configuration and empty queues.
pub fn World::default() -> World {
  let config = Config::default()
  {
    record: { stacks: Stack::default_all(), config, },
    active: StackId::first(),
    mode: Idle,
    meter: Meter::empty(),
    take: 0,
    voice: NotLoaded,
    undo: None,
    toast_seq: 0,
    next_note: 1L,
    storage_problem: None,
  }
}

///|
/// Whether the microphone should stay open between takes, so a take can keep
/// the audio from just before its key went down.
pub fn World::wants_warm_mic(self : World) -> Bool {
  self.voice == Ready && self.record.config.keep_mic_warm
}

///|
pub fn World::stack(self : World, id : StackId) -> Stack {
  self.record.stacks[id.index()]
}

///|
/// The note a `VoicePreview` shows, looked up in its queue.
pub fn World::preview_note(self : World) -> Note? {
  match self.mode {
    VoicePreview(stack~, index~, ..) => {
      let notes = self.stack(stack).notes
      if index >= 0 && index < notes.length() {
        Some(notes[index])
      } else {
        None
      }
    }
    _ => None
  }
}

///|
pub fn World::active_stack(self : World) -> Stack {
  self.stack(self.active)
}

///|
pub fn World::with_stack(
  self : World,
  id : StackId,
  f : (Stack) -> Stack,
) -> World {
  let stacks = self.record.stacks.copy()
  let idx = id.index()
  stacks[idx] = f(stacks[idx])
  { ..self, record: { ..self.record, stacks, }, }
}

///|
pub fn World::with_active_stack(self : World, f : (Stack) -> Stack) -> World {
  self.with_stack(self.active, f)
}

///|
/// Add notes to the end of the active queue, giving each new one its id.
pub fn World::keep_notes(self : World, notes : Array[Note]) -> World {
  let mut next_note = self.next_note
  let kept = notes.map(fn(n) {
    guard n.id == 0L else { return n }
    let id = next_note
    next_note += 1L
    { ..n, id, }
  })
  { ..self, next_note, }.with_active_stack(fn(s) {
    Stack::with_notes(s.notes + kept)
  })
}

///|
#derive(Eq, Debug)
pub(all) enum Event {
  /// `aim` is `Off` for Note/Speak; the point shortcuts send `Seeking` or
  /// `On(element)`: the note is about the element under the pointer, never
  /// the selected text.
  Capture(selection~ : String, aim~ : Aim)
  SpeakDown(selection~ : String, now_ms~ : Int64, aim~ : Aim)
  /// The native side found the element under the pointer (a seeking draft's
  /// first answer, or a re-aim before the first word): the point draft is
  /// now about it. Ignored by drafts that are not pointing.
  AimElement(ElementAnchor)
  Quoted(String)
  SpeakUp(now_ms~ : Int64)
  /// The dictate key: held, it types speech into the focused app; tapped, it
  /// starts a note session, or ends the one running and pastes the queue.
  /// `target_editable` is whether a text field has focus.
  DictateDown(now_ms~ : Int64, target_editable~ : Bool)
  DictateUp(now_ms~ : Int64)
  /// Another key joined the held dictate key: it was a shortcut.
  DictateAbort
  MeterTick(Double)
  /// The selected text changed during a take, or was cleared (""); `frame` is
  /// the take's audio frame when that was first seen.
  Reselect(selection~ : String, frame~ : Int32)
  /// A take's transcripts, one per part in order; `heard` is whether the
  /// voice activity detector heard speech in the take.
  Final(take~ : Int32, heard~ : Bool, Array[String])
  VoiceFailed(take~ : Int32, VoiceFailure)
  Edit(String)
  Commit
  Cancel
  Select(StackId)
  ToggleDrawer
  ToggleSettings
  EditNote(index~ : Int32, body~ : String)
  DeleteNote(index~ : Int32)
  Paste(target_editable~ : Bool)
  /// What became of `PasteText`, by its id: the text went out, or nothing did.
  PasteSent(Int32)
  PasteRefused(Int32, @input.Refusal)
  /// `TypeText` sent nothing; this is its text.
  TypeRefused(String, @input.Refusal)
  UndoPaste
  Clear
  /// Show a brief notice (e.g. the database could not be written) when no
  /// work is open to lose.
  ShowNotice(String)
  /// Whether the database can be written: the reason when it cannot.
  StorageChanged(String?)
  SetShortcut(Action, Shortcut?)
  SetDictateKey(ModifierKey?)
  /// Follow the system's light or dark mode, or keep one (Settings).
  SetAppearance(Appearance)
  SetVoiceModel(VoiceModel)
  SetToggle(Toggle, Bool)
  SetReplacements(FixedArray[(String, String)])
  /// Erase every kept take and note event (confirmed by the user).
  DeleteHistory
  VoiceChanged(Voice)
  RetryVoice
  EditVoiceSetup
  EditVoicePreview
  PreviewElapsed(Int32)
  ToastElapsed(Int32)
}

///|
#derive(Eq, Debug)
pub(all) enum Effect {
  MicStart(take~ : Int32)
  /// `cuts` is the `until_frame` of each closed part, empty when the take
  /// never split.
  MicStop(take~ : Int32, cuts~ : Array[Int32])
  MicCancel
  ReloadVoiceModel(VoiceModel)
  /// Paste a queue's notes into the focused field. Must be answered with
  /// `PasteSent` or `PasteRefused`.
  PasteText(String, paste~ : Int32)
  /// Type a dictated transcript into the app it was dictated to.
  TypeText(String)
  CopyText(String)
  Save
  SaveConfig
  /// Keep a finished take (only while history is on).
  LogTake(TakeRecord)
  /// Keep what happened to these notes (only while history is on).
  LogNotes(NoteEvent, Array[Int64])
  DeleteHistory
  BindKeys
  ExpirePreview(Int32)
  ExpireToast(Int32)
}
