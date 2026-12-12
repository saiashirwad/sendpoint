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

///|
/// Electron can initially expose only its window. Ask for its accessibility
/// tree on key down and let the injector check the actual field on release.
/// Never mark the entire application as editable.
fn dictation_target(
  focus : @input.Focus,
  t3 : Bool,
  prepare : (Int32) -> Unit,
) -> Bool {
  if t3 && focus.kind == NotEditable && focus.target.pid > 0 {
    prepare(focus.target.pid)
    return true
  }
  takes_text(focus)
}

///|
/// Only the current unconfirmed dictation, never part of the stored record.
priv struct DictationRecovery {
  mut id : Int32
  mut text : String?
}

///|
fn DictationRecovery::begin(self : DictationRecovery, id : Int32) -> Unit {
  self.id = id
  self.text = None
}

///|
fn DictationRecovery::offer(
  self : DictationRecovery,
  id : Int32,
  outcome : @input.Outcome,
  text : String,
) -> Bool {
  guard id == self.id && outcome is Unverified(_, _) else { return false }
  self.text = Some(text)
  true
}

///|
fn DictationRecovery::expire(self : DictationRecovery, id : Int32) -> Unit {
  if self.id == id {
    self.text = None
  }
}
