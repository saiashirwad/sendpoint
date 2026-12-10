///|
/// UI model, messages, and output events for the unified Sendpoint card.

///|
pub(all) struct CardModel {
  world : @core.World
  focus_seq : Int32
  recording_action : @core.Action?
  /// Shortcut-hint visibility, 0 (hidden) .. 1 (shown); driven by `SetHintsVisible`.
  hints : @UiNative.AnimValue
  /// Content entrance, 0 .. 1; restarted when the view family changes.
  enter : @UiNative.AnimValue
  /// macOS "Reduce motion": staggers and rises collapse to a plain fade.
  reduce_motion : Bool
  /// How the card is anchored to the quoted passage (`Exact` hides the copied
  /// quote; `Exact` and `Approximate(underline=true)` use the slim note for
  /// voice setup and transcript preview).
  passage_tie : @core.PassageTie
  /// Index of the slip currently under the pointer (reveals its `×` delete button).
  hovered_slip : Int32?
  /// Index of the slip whose body is currently being edited in place.
  editing_slip : Int32?
  /// Viewport height for the slips scroll container when the column overflows.
  slips_scroll_h : Double
  /// Whether the slips column overflows the screen and scrolls.
  slips_scrolls : Bool
  /// Light or dark, following the system appearance.
  theme : Theme
}

///|
/// Fresh model for `world` with every animation at rest (fully shown, hints hidden).
pub fn CardModel::new(world : @core.World) -> CardModel {
  {
    world,
    focus_seq: 0,
    recording_action: None,
    hints: @UiNative.AnimValue::new(0.0),
    enter: @UiNative.AnimValue::new(1.0),
    reduce_motion: false,
    passage_tie: @core.Free,
    hovered_slip: None,
    editing_slip: None,
    slips_scroll_h: 0.0,
    slips_scrolls: false,
    theme: Light,
  }
}

///|
#derive(Eq, Debug)
pub(all) enum CardMsg {
  SyncWorld(@core.World)
  EditorInput(String)
  ToggleSettings
  RequestClear
  EditNote(Int32, String)
  DeleteNote(Int32)
  EditVoicePreview
  RetryVoice
  EditVoiceSetup
  OpenMicSettings
  ToggleRecordShortcut(@core.Action)
  ClearRecordShortcut
  SetVoiceModel(@core.VoiceModel)
  SetAppearance(@core.Appearance)
  /// Turn the talk key on (right option) or off.
  ToggleDictate
  /// Pick what the talk key's tap that ends a note session does.
  SetDictateTap(@core.DictateTap)
  /// Host reports whether shortcut hints should show (⌘ held or pointer over the card).
  SetHintsVisible(Bool)
  /// Host reports macOS "Reduce motion"; views fall back to plain fades.
  SetReduceMotion(Bool)
  /// The system appearance changed.
  SetTheme(Theme)
  /// Host reports how the card is anchored to the quoted passage.
  SetPassageTie(@core.PassageTie)
  /// Pointer entered or left slip `index` (reveals its hover-only `×` delete).
  HoverSlip(Int32, Bool)
  /// Host reports which slip body is currently focused for in-place editing.
  SetEditingSlip(Int32?)
  /// Host supplies the slips list scroll viewport height and overflow flag.
  SetSlipsLayout(Double, Bool)
}

///|
/// Output events emitted by `card_app` to its host shell.
#derive(Eq, Debug)
pub(all) enum Out {
  Core(@core.Event)
  OpenMicSettings
  RecordingShortcut(@core.Action?)
}
