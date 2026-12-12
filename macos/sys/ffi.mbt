///|
/// Low-level FFI wrappers around the native macOS C/ObjC stub.

///|
pub(all) enum NativeEvent {
  Hotkey(action~ : @core.Action, down~ : Bool)
  KeyProblem(String)
}

///|
let active_hotkeys : Array[@AppKit.GlobalHotKey] = []

///|
let active_event_queue : Ref[@Objc2Runtime.MainThreadEventQueue?] = {
  val: None,
}

///|
fn init {
  match @Foundation.NSBundle::main_bundle().resource_path() {
    Some(res) => ignore(@CoreText.ct_register_fonts_in_dir("\{res}/Fonts"))
    None => ()
  }
  ignore(@CoreText.ct_register_fonts_in_dir("./Resources/Fonts"))
}

///|
fn frontmost_pid() -> Int32 {
  match @AppKit.NSWorkspace::shared_workspace().frontmost_application() {
    Some(app) => app.process_identifier()
    None => 0
  }
}

///|
pub fn sp_frontmost_pid() -> Int32 {
  frontmost_pid()
}

///|
pub fn sp_own_pid() -> Int32 {
  @Foundation.NSProcessInfo::process_info().process_identifier()
}

///|
extern "C" fn cc_exit(code : Int32) -> Unit = "exit"

///|
#borrow(buf)
extern "C" fn cc_write(fd : Int32, buf : Bytes, len : UInt64) -> Int64 = "write"

///|
fn decode_native_event(
  kind : Int32,
  arg1 : Int32,
  arg2 : Int32,
  text : String,
) -> NativeEvent? {
  match kind {
    1 =>
      @core.Action::from_index(arg1).map(action => {
        Hotkey(action~, down=arg2 != 0)
      })
    2 => Some(KeyProblem(text))
    _ => None
  }
}

///|
/// Register the main-thread handler receiving native bridge events via
/// `Objc2Runtime::MainThreadEventQueue`.
pub fn sp_on_native_event(handler : (NativeEvent) -> Unit) -> Unit {
  install_speech_hooks()
  match active_event_queue.val {
    Some(prev) => prev.close()
    None => ()
  }
  let q = @Objc2Runtime.MainThreadEventQueue::new(fn(kind, arg1, arg2, text) {
    match decode_native_event(kind, arg1, arg2, text) {
      Some(ev) => handler(ev)
      None => ()
    }
  })
  active_event_queue.val = Some(q)
}

///|
pub fn sp_ax_trusted(prompt : Bool) -> Bool {
  @ApplicationServices.ax_check_process_trusted(prompt~)
}

///|
pub fn sp_selection_read() -> String? {
  @ApplicationServices.ax_focused_selection_or_empty(
    pid=frontmost_pid(),
    timeout_sec=0.1,
  )
}

///|
fn push_native_event(
  kind : Int32,
  arg1 : Int32,
  arg2 : Int32,
  text : String,
) -> Unit {
  match active_event_queue.val {
    Some(q) => ignore(q.push(kind, arg1~, arg2~, text~))
    None => ()
  }
}

///|
pub fn sp_keys_bind(keys : FixedArray[@core.Shortcut?]) -> Unit {
  for hk in active_hotkeys {
    hk.unregister()
  }
  active_hotkeys.clear()
  for action in @core.Action::all() {
    let action_idx = action.index()
    if action_idx < keys.length() {
      match keys[action_idx] {
        Some(sc) =>
          match
            @AppKit.GlobalHotKey::register(
              sc.code.reinterpret_as_uint(),
              sc.mods.bits().reinterpret_as_uint(),
              fn() { push_native_event(1, action_idx, 1, "") },
              on_release=fn() { push_native_event(1, action_idx, 0, "") },
            ) {
            Some(hk) => active_hotkeys.push(hk)
            None =>
              push_native_event(
                2,
                0,
                0,
                "\{action.name()} shortcut is taken by another app",
              )
          }
        None => ()
      }
    }
  }
}

///|
pub fn sp_exit(code : Int32) -> Unit {
  cc_exit(code)
}

///|
pub fn sp_eprintln(msg : String) -> Unit {
  let bytes = @utf8.encode("\{msg}\n")
  ignore(cc_write(2, bytes, bytes.length().to_uint64()))
}

///|
extern "C" fn install_speech_hooks() -> Unit = "mbt_sp_install_speech_hooks"
