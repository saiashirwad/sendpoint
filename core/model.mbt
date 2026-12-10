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
  /// The excerpt detached from a `Free` draft, which `ReattachExcerpt` puts
  /// back. Session-only: a saved note has no shadow.
  shadow_quote : String?
}

///|
pub fn Draft::new(
  target~ : Target = Free,
  body~ : String = "",
  shadow_quote? : String,
) -> Draft {
  { target, body, shadow_quote, }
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
/// (20 ms frames from the take's first sample) where the next part begins:
/// the mark, then where the cut landed once the part was decoded. `saved`
/// once its transcript arrived while the take ran and its note went onto the
/// stack; the take's final transcripts then skip it.
#derive(Eq, Debug)
pub(all) struct Slice {
  draft : Draft
  until_frame : Int32
  saved : Bool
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
#derive(Eq, Debug)
pub(all) struct Undo {
  stack : StackId
  notes : Array[Note]
  cleared : Bool
}

///|
/// Where a voice take's transcript goes.
#derive(Eq, Debug)
pub(all) enum VoiceDest {
  /// Into the note being drafted; the card stays open to edit.
  IntoNote
  /// Saved to the active stack as a new note.
  IntoStack
  /// Pasted into the focused app: the talk key is still down, or was held long
  /// enough over a text field. `editable` is whether a field had focus when
  /// the key went down; without one the take is saved to the stack instead. A
  /// quick tap turns the take into `IntoStack`.
  IntoApp(editable~ : Bool)
  /// A note session ended by the talk key with `dictate_tap = "paste"`: its
  /// notes are saved, then the whole active queue pastes. `editable` is
  /// whether a text field had focus when the key went down; without one the
  /// queue is copied instead.
  PasteQueue(editable~ : Bool)
}

///|
#derive(Eq, Debug)
pub(all) enum Mode {
  Idle
  Drafting(Draft, queue_open~ : Bool, view~ : PanelView)
  /// Voice is loading before a take; `save` picks `IntoStack` over `IntoNote`
  /// once it is ready. The talk key never waits here: this card takes focus.
  VoiceSetup(Draft, save~ : Bool)
  /// The draft is the open (last) part of the take; `closed` are the earlier
  /// parts, oldest first, left behind when the selection changed or a point
  /// mark was made.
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
/// A take that was tapped and now collects notes on the stack: it can split
/// into parts and take point marks.
pub fn Mode::is_latched_stack_take(self : Mode) -> Bool {
  self is Recording(_, dest=IntoStack, latched=true, ..)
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
  SpeakStopNow
  /// The talk key went down on its own; `selection` is the selected text
  /// (Accessibility only) and `target_editable` whether a text field has
  /// focus.
  DictateDown(selection~ : String, now_ms~ : Int64, target_editable~ : Bool)
  DictateUp(now_ms~ : Int64)
  /// Another key joined the held talk key: it was a shortcut.
  DictateAbort
  /// The voice tab (or capsule) was clicked during a note session: the take
  /// stops and its notes are saved, as by the Speak key.
  EndSession
  /// The point key during a latched stack take: the open part ends at `frame`
  /// and a new one begins about the element under the pointer.
  PointMark(aim~ : Aim, frame~ : Int32)
  MeterTick(Double)
  /// The selected text changed during a take; `frame` is the take's audio
  /// frame when the new selection was first seen.
  Reselect(selection~ : String, frame~ : Int32)
  /// Closed part `index` of a running take, decoded before the take ended;
  /// its cut landed on frame `until`.
  PartFinal(
    take~ : Int32,
    index~ : Int32,
    heard~ : Bool,
    until~ : Int32,
    String,
  )
  /// A take's transcripts, one per part in order; `heard` is whether the
  /// voice activity detector heard speech in the take.
  Final(take~ : Int32, heard~ : Bool, Array[String])
  VoiceFailed(take~ : Int32, VoiceFailure)
  Edit(String)
  DetachExcerpt
  ReattachExcerpt
  Commit
  Cancel
  Select(StackId)
  ToggleDrawer
  ToggleSettings
  CloseOverlay
  EditNote(index~ : Int32, body~ : String)
  DetachNoteExcerpt(index~ : Int32)
  DeleteNote(index~ : Int32)
  Paste(target_editable~ : Bool)
  UndoPaste
  Clear
  Configure(Config)
  /// Show a brief notice (e.g. a config file that changed on disk) when no
  /// work is open to lose.
  ShowNotice(String)
  SetShortcut(Action, Shortcut?)
  SetDictateKey(DictateKey?)
  /// What the talk key's tap that ends a note session does (Settings).
  SetDictateTap(DictateTap)
  /// A launch decoded the audio of a take the app did not finish: one
  /// transcript per pending part, in order.
  Recovered(Array[PendingPart], heard~ : Bool, Array[String])
  /// Follow the system's light or dark mode, or keep one (Settings).
  SetAppearance(Appearance)
  SetVoiceModel(VoiceModel)
  VoiceChanged(Voice)
  RetryVoice
  EditVoiceSetup
  EditVoicePreview
  DiscardVoicePreview
  PreviewElapsed(Int32)
  ToastElapsed(Int32)
}

///|
#derive(Eq, Debug)
pub(all) enum Effect {
  MicStart(take~ : Int32)
  /// `cuts` is the `until_frame` of each closed part, empty when the take
  /// never split.
  MicStop(take~ : Int32, quote~ : String, cuts~ : Array[Int32])
  MicCancel
  /// Part `index` of `take` closed at `frame`: decode it now, while the take
  /// runs, so its note is saved early and the end of the take waits less.
  ClosePart(take~ : Int32, index~ : Int32, frame~ : Int32)
  ReloadVoiceModel(VoiceModel)
  PasteText(String)
  CopyText(String)
  Save
  SaveConfig
  BindKeys
  ExpirePreview(Int32)
  ExpireToast(Int32)
}
