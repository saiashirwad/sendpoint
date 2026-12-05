///|
/// Transient banner views: Notice, PasteToast, and VoicePreview.

///|
fn notice_view(text : String) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.hstack(
    align=Center,
    justify=Center,
    padding=@UiNative.Insets::make(top=8.0, right=14.0, bottom=8.0, left=14.0),
    grow=true,
    testid="card-root",
    [ink_text(text, 13.0, ink_key, weight=Medium, testid="notice-text")],
  )
}

///|
fn paste_toast_view(
  world : @core.World,
  archive : @core.PasteArchive,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let stack_label = world.stack(archive.stack).name
  let n = archive.notes.length()
  let plural = if n == 1 { "" } else { "s" }
  card_root(true, [
    @UiNative.hstack(spacing=16.0, align=Center, testid="paste-toast-banner", [
      ink_text(
        "Pasted \{n} note\{plural} from \{stack_label}",
        15.0,
        ink_primary,
        weight=Medium,
        grow=true,
        flex_shrink=1.0,
        testid="paste-toast-text",
      ),
      hint("⌘Z", "Undo", Some(UndoPaste), "undo-paste-btn"),
    ]),
  ])
}

///|
fn voice_preview_view(
  world : @core.World,
  draft : @core.Draft,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let active_name = world.active_stack().name
  card_root(true, [
    @UiNative.hstack(
      spacing=16.0,
      align=Center,
      testid="voice-preview-banner",
      [
        @UiNative.vstack(spacing=3.0, grow=true, flex_shrink=1.0, [
          ink_text(
            "Saved to \{active_name}",
            15.0,
            ink_primary,
            weight=Medium,
            testid="voice-preview-status",
          ),
          ink_text(
            single_line_excerpt(draft.body, 240),
            13.0,
            ink_tertiary,
            flex_shrink=1.0,
            testid="voice-preview-transcript",
          ),
        ]),
        hint("Space", "Edit", Some(EditVoicePreview), "edit-voice-preview-btn"),
      ],
    ),
  ])
}
