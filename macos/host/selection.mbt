///|
/// Sendpoint's policy for `saiashirwad/text-input`, which copies selections and
/// inserts text.

///|
/// Terminals and editors that take typed text while Accessibility shows no text
/// field.
let types_anywhere : Array[String] = [
  "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "org.alacritty",
  "net.kovidgoyal.kitty", "com.github.wez.wezterm", "dev.warp.Warp-Stable", "com.microsoft.VSCode",
  "com.todesktop.230313mzl4w4u92", "dev.zed.Zed",
]

///|
/// Whether to try sending text. A password field and missing access count too:
/// the insert then refuses with the reason, which makes a better notice.
fn takes_text(focus : @input.Focus) -> Bool {
  focus.kind != NotEditable
}
