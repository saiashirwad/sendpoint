///|
/// Core domain model for Sendpoint's pure state machine.

///|
pub let hybrid_hold_threshold_ms : Int64 = 250L

///|
#derive(Eq, Debug)
pub(all) struct Draft {
  quote : String
  detached_quote : String
  body : String
}

///|
pub fn Draft::new(
  quote~ : String,
  body~ : String = "",
  detached_quote~ : String = "",
) -> Draft {
  { quote, detached_quote, body, }
}

///|
#derive(Eq, Debug)
pub(all) enum PanelView {
  Capture
  StackDrawer
  Settings
}

///|
#derive(Eq, Debug)
pub(all) struct PasteArchive {
  stack : StackId
  notes : Array[Note]
}

///|
#derive(Eq, Debug)
pub(all) enum Mode {
  Idle
  Drafting(Draft, view~ : PanelView)
  VoiceSetup(Draft, save~ : Bool)
  Recording(Draft, save~ : Bool, latched~ : Bool, down_ms~ : Int64)
  Transcribing(Draft, save~ : Bool)
  Annotating(recording~ : Bool)
  AnnotateTranscribing(image_path~ : String)
  VoicePreview(Draft, preview_id~ : Int32)
  PasteToast(PasteArchive, toast_id~ : Int32)
  /// Brief one-line message (e.g. "Nothing recorded") that closes itself.
  Notice(String, notice_id~ : Int32)
}

///|
/// Whether the card is in a resting state where global Capture/Speak/Paste/Drawer
/// shortcuts can start a fresh interaction.
pub fn Mode::is_resting(self : Mode) -> Bool {
  match self {
    Idle | PasteToast(_, ..) | VoicePreview(_, ..) | Notice(_, ..) => true
    Drafting(_, ..)
    | VoiceSetup(_, ..)
    | Recording(_, ..)
    | Transcribing(_, ..)
    | Annotating(..)
    | AnnotateTranscribing(..) => false
  }
}

///|
/// Active panel view: only `Drafting` can show the stack drawer or settings.
pub fn Mode::panel_view(self : Mode) -> PanelView {
  match self {
    Drafting(_, view~) => view
    _ => Capture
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
#derive(Eq, Debug)
pub(all) struct World {
  stacks : FixedArray[Stack]
  active : StackId
  mode : Mode
  meter : Meter
  take : Int32
  config : Config
  voice : Voice
  paste_archive : PasteArchive?
  toast_seq : Int32
}

///|
/// Create the initial idle `World` with default configuration and empty stacks.
pub fn World::default() -> World {
  let config = Config::default()
  {
    stacks: Stack::default_all(config.names),
    active: StackId::first(),
    mode: Idle,
    meter: Meter::empty(),
    take: 0,
    config,
    voice: NotLoaded,
    paste_archive: None,
    toast_seq: 0,
  }
}

///|
pub fn World::stack(self : World, id : StackId) -> Stack {
  self.stacks[id.index()]
}

///|
pub fn World::active_stack(self : World) -> Stack {
  self.stacks[self.active.index()]
}

///|
pub fn World::with_stack(
  self : World,
  id : StackId,
  f : (Stack) -> Stack,
) -> World {
  let stacks = self.stacks.copy()
  let idx = id.index()
  stacks[idx] = f(stacks[idx])
  { ..self, stacks, }
}

///|
pub fn World::with_active_stack(self : World, f : (Stack) -> Stack) -> World {
  self.with_stack(self.active, f)
}

///|
#derive(Eq, Debug)
pub(all) enum Event {
  Capture(selection~ : String)
  SpeakDown(selection~ : String, now_ms~ : Int64)
  AnnotateStart
  AnnotateKey(down~ : Bool)
  AnnotateFinish(image_path~ : String)
  AnnotateError(String)
  Quoted(String)
  SpeakUp(now_ms~ : Int64)
  SpeakStopNow
  MeterTick(Double)
  Final(take~ : Int32, String)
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
  DeleteNote(index~ : Int32)
  RenameStack(String)
  SetStackPrompt(String)
  Paste
  UndoPaste
  Open
  Clear
  Configure(Config)
  SetShortcut(Action, Shortcut?)
  SetVoiceModel(String)
  VoiceChanged(Voice)
  RetryVoice
  EditVoiceSetup
  EditVoicePreview
  PreviewElapsed(Int32)
  ToastElapsed(Int32)
  Edited(stack~ : StackId, Array[Note])
  EditedPrompt(stack~ : StackId, String)
}

///|
#derive(Eq, Debug)
pub(all) enum Effect {
  MicStart(take~ : Int32)
  MicStop(take~ : Int32, quote~ : String)
  MicCancel
  AnnotateBegin
  AnnotateKeyEvent(down~ : Bool)
  AnnotateEnd
  ReloadVoiceModel(String)
  PasteText(String)
  Save
  SaveConfig
  OpenStack(StackId)
  BindKeys
  ExpirePreview(Int32)
  ExpireToast(Int32)
}
