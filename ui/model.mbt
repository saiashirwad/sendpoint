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
  /// Shortcut-hint visibility, 0 (hidden) .. 1 (shown); driven by `SetHintsVisible`.
  hints : @UiNative.AnimValue
  /// Content entrance, 0 .. 1; restarted when the view family changes.
  enter : @UiNative.AnimValue
  /// Word-reveal clock in ms; word `i` rises in from `i * word_stagger_ms`.
  reveal : @UiNative.AnimValue
  /// Queue-row reveal clock in ms; rows fan up bottom-first.
  deck : @UiNative.AnimValue
  /// macOS "Reduce motion": staggers and rises collapse to a plain fade.
  reduce_motion : Bool
}

///|
/// Fresh model for `world` with every animation at rest (fully shown, hints hidden).
pub fn CardModel::new(world : @core.World) -> CardModel {
  {
    world,
    focus_seq: 0,
    pulse_phase: 0.0,
    loudness: @UiNative.AnimValue::new(0.0),
    pulse: @UiNative.AnimValue::new(1.0),
    recording_action: None,
    hints: @UiNative.AnimValue::new(0.0),
    enter: @UiNative.AnimValue::new(1.0),
    reveal: @UiNative.AnimValue::new(anim_done_ms),
    deck: @UiNative.AnimValue::new(anim_done_ms),
    reduce_motion: false,
  }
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
  ToggleSettings
  RequestPaste
  RequestClear
  EditNote(Int32, String)
  DetachNoteExcerpt(Int32)
  DeleteNoteFrame(Int32, Int32)
  DeleteNote(Int32)
  OpenAttachment(String)
  EditVoicePreview
  DiscardVoicePreview
  RetryVoice
  EditVoiceSetup
  OpenMicSettings
  UndoPaste
  ToggleRecordShortcut(@core.Action)
  ClearRecordShortcut
  SetVoiceModel(String)
  /// Host reports whether shortcut hints should show (⌘ held or pointer over the card).
  SetHintsVisible(Bool)
  /// Host reports macOS "Reduce motion"; views fall back to plain fades.
  SetReduceMotion(Bool)
}

///|
/// Output events emitted by `card_app` to its host shell.
#derive(Eq, Debug)
pub(all) enum Out {
  Core(@core.Event)
  RequestPaste
  ToggleVoice
  OpenMicSettings
  OpenFile(String)
  RecordingShortcut(@core.Action?)
}
