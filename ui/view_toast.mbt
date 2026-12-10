///|
/// Transient banner view: Notice, graphite on a ceramic pill.

///|
fn notice_view(text : String) -> @Ui.ViewNode[CardMsg, @Ui.NoEnv] {
  @UiNative.hstack(
    align=Center,
    justify=Center,
    padding=@UiNative.Insets::make(top=8.0, right=14.0, bottom=8.0, left=14.0),
    grow=true,
    testid="card-root",
    [ink_text(text, 13.0, ink_primary, weight=Medium, testid="notice-text")],
  )
}
