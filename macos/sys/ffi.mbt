///|
/// Low-level FFI wrappers around the native macOS C/ObjC stub.

///|
let shortcuts : @hotkeys.Registry = @hotkeys_macos.registry()

///|
let on_hotkey : Ref[(@core.Action, Bool) -> Unit] = { val: (_, _) => (), }

///|
fn init {
  match @Foundation.NSBundle::main_bundle().resource_path() {
    Some(res) => ignore(@CoreText.ct_register_fonts_in_dir("\{res}/Fonts"))
    None => ()
  }
  ignore(@CoreText.ct_register_fonts_in_dir("./Resources/Fonts"))
}

///|
pub fn sp_frontmost_pid() -> Int32 {
  match @AppKit.NSWorkspace::shared_workspace().frontmost_application() {
    Some(app) => app.process_identifier()
    None => 0
  }
}

///|
/// The name of the app in front, or "" when that is Sendpoint or unknown.
pub fn sp_frontmost_name() -> String {
  match @AppKit.NSWorkspace::shared_workspace().frontmost_application() {
    Some(app) if app.process_identifier() != sp_own_pid() =>
      app.localized_name().map(n => n.to_string()).unwrap_or("")
    _ => ""
  }
}

///|
pub fn sp_own_pid() -> Int32 {
  @Foundation.NSProcessInfo::process_info().process_identifier()
}

///|
pub extern "C" fn sp_exit(code : Int32) -> Unit = "exit"

///|
#borrow(buf)
extern "C" fn cc_write(fd : Int32, buf : Bytes, len : UInt64) -> Int64 = "write"

///|
/// Set who hears the global shortcuts (the action, and whether its key went
/// down or up). Runs on the main queue after the hotkey callback returns.
pub fn sp_on_hotkey(handler : (@core.Action, Bool) -> Unit) -> Unit {
  install_speech_hooks()
  on_hotkey.val = handler
}

///|
pub fn sp_ax_trusted(prompt : Bool) -> Bool {
  @ApplicationServices.ax_check_process_trusted(prompt~)
}

///|
/// The text selected in the frontmost app: "" when nothing is, `None` when the
/// app does not say.
pub fn sp_selection_read() -> String? {
  match @ax.selected_text() {
    Text(text) => Some(text)
    Empty => Some("")
    Unknown => None
  }
}

///|
pub fn sp_keys_bind(keys : FixedArray[@core.Shortcut?]) -> Unit {
  shortcuts.clear()
  for action in @core.Action::all() {
    let index = action.index()
    guard index < keys.length() && keys[index] is Some(shortcut) else {
      continue
    }
    let send = down => {
      @Objc2Runtime.dispatch_main(() => (on_hotkey.val)(action, down))
    }
    if !shortcuts.register(action.name(), shortcut, on_press=() => send(true), on_release=() => {
        send(false)
      }) {
      sp_eprintln(
        "shortcut \{shortcut.label()} for \{action.name()} could not be registered",
      )
    }
  }
}

///|
pub fn sp_eprintln(msg : String) -> Unit {
  let bytes = @utf8.encode("\{msg}\n")
  ignore(cc_write(2, bytes, bytes.length().to_uint64()))
}

///|
extern "C" fn install_speech_hooks() -> Unit = "mbt_sp_install_speech_hooks"
