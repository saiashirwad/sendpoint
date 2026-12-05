///|
/// Transient banner views: Notice and PasteToast.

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
/// Compact pill toast ("Pasted N notes  ⌘Z Undo"); the host sizes the window
/// to `paste_toast_height` and rounds it fully. The Undo hint is the toast's
/// action, so it is always visible.
fn paste_toast_view(
  archive : @core.PasteArchive,
) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  let n = archive.notes.length()
  let plural = if n == 1 { "" } else { "s" }
  let verb = if archive.cleared { "Cleared" } else { "Pasted" }
  @UiNative.hstack(
    height=paste_toast_height,
    align=Center,
    justify=Center,
    padding=@UiNative.Insets::make(left=18.0, right=12.0),
    grow=true,
    testid="card-root",
    [
      @UiNative.hstack(
        spacing=14.0,
        align=Center,
        grow=true,
        testid="paste-toast-banner",
        [
          ink_text(
            "\{verb} \{n} note\{plural}",
            13.5,
            ink_primary,
            weight=Medium,
            grow=true,
            flex_shrink=1.0,
            testid="paste-toast-text",
          ),
          hint("⌘Z", "Undo", Some(UndoPaste), "undo-paste-btn"),
        ],
      ),
    ],
  )
}
