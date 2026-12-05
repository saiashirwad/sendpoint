///|
/// UI model, messages, and output events for the unified Sendpoint card.

///|
pub(all) struct CardModel {
  world : @core.World
  focus_seq : Int32
  pulse_phase : Double
  loudness : @UiNative.AnimValue
  pulse : @UiNative.AnimValue
  recording_action : @core.Action?
  drawer_options_open : Bool
}

///|
#derive(Eq, Debug)
pub(all) enum CardMsg {
  SyncWorld(@core.World)
  SetLoudness(Double)
  PulseTick(Double)
  EditorInput(String)
  RequestCommit
  RequestCancel
  SelectStack(@core.StackId)
  DetachExcerpt
  ReattachExcerpt
  ToggleVoice
  ToggleDrawer
  ToggleDrawerOptions
  ToggleSettings
  RequestPaste
  RenameStack(String)
  SetStackPrompt(String)
  EditNote(Int32, String)
  DeleteNote(Int32)
  OpenAttachment(String)
  EditVoicePreview
  RetryVoice
  EditVoiceSetup
  OpenMicSettings
  UndoPaste
  ToggleRecordShortcut(@core.Action)
  ClearRecordShortcut
  SetVoiceModel(String)
}

///|
/// Output events emitted by `card_app` to its host shell.
#derive(Eq, Debug)
pub(all) enum Out {
  Core(@core.Event)
  ToggleVoice
  OpenMicSettings
  OpenFile(String)
  RecordingShortcut(@core.Action?)
  DrawerOptionsChanged(Bool)
}
