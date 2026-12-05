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
      action_pill("Undo", Some(UndoPaste), "undo-paste-btn"),
    ]),
  ])
}
