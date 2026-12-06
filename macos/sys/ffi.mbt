///|
/// Low-level FFI wrappers around the native macOS C/ObjC stub.

///|
pub(all) enum NativeEvent {
  Hotkey(action~ : Int32, down~ : Bool)
  KeyProblem(String)
  VoiceState(state~ : Int32, pct~ : Int32, msg~ : String)
  SpeechFinal(take~ : Int32, text~ : String)
  AnnotateDone(String)
  AnnotateCancel
  AnnotateError(String)
}

///|
fn cstr_bytes(s : String) -> Bytes {
  @utf8.encode("\{s}\u{00}")
}

///|
let active_hotkeys : Array[@AppKit.GlobalHotKey] = []

///|
let always_editable_bundle_ids : Array[String] = [
  "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "org.alacritty",
  "net.kovidgoyal.kitty", "com.github.wez.wezterm", "dev.warp.Warp-Stable", "com.microsoft.VSCode",
  "com.todesktop.230313mzl4w4u92", "dev.zed.Zed",
]

///|
fn init {
  match @Foundation.NSBundle::main_bundle().resource_path() {
    Some(res) => ignore(@CoreText.ct_register_fonts_in_dir("\{res}/Fonts"))
    None => ()
  }
  ignore(@CoreText.ct_register_fonts_in_dir("./Resources/Fonts"))
}

///|
#borrow(text)
extern "C" fn cc_sp_evt_push(
  kind : Int32,
  arg1 : Int32,
  arg2 : Int32,
  text : Bytes,
) -> Unit = "sp_evt_push"

///|
extern "C" fn cc_sp_asr_check() -> Int32 = "mbt_sp_asr_check"

///|
extern "C" fn cc_sp_pop_event() -> Int32 = "mbt_sp_pop_event"

///|
extern "C" fn cc_sp_event_arg1() -> Int32 = "mbt_sp_event_arg1"

///|
extern "C" fn cc_sp_event_arg2() -> Int32 = "mbt_sp_event_arg2"

///|
extern "C" fn cc_sp_event_text() -> Bytes = "mbt_sp_event_text"

///|
extern "C" fn cc_sp_selection_read_tagged() -> Bytes = "mbt_sp_selection_read_tagged"

///|
#borrow(out)
extern "C" fn cc_sp_selection_line_rects(
  out : FixedArray[Double],
  max : Int32,
) -> Int32 = "mbt_sp_selection_line_rects"

///|
extern "C" fn cc_sp_held_modifiers() -> Int32 = "mbt_sp_held_modifiers"

///|
extern "C" fn cc_sp_post_command_key(keycode : Int32) -> Unit = "mbt_sp_post_command_key"

///|
#borrow(repo)
extern "C" fn cc_sp_speech_load_model(repo : Bytes) -> Unit = "mbt_sp_speech_load_model"

///|
#borrow(repo)
extern "C" fn cc_sp_speech_model_cached(repo : Bytes) -> Int32 = "mbt_sp_speech_model_cached"

///|
extern "C" fn cc_sp_default_voice_model() -> Bytes = "mbt_sp_default_voice_model"

///|
extern "C" fn cc_sp_speech_start(take : Int32) -> Unit = "mbt_sp_speech_start"

///|
#borrow(quote)
extern "C" fn cc_sp_speech_stop(take : Int32, quote : Bytes) -> Unit = "mbt_sp_speech_stop"

///|
extern "C" fn cc_sp_speech_cancel() -> Unit = "mbt_sp_speech_cancel"

///|
extern "C" fn cc_sp_speech_level() -> Double = "mbt_sp_speech_level"

///|
extern "C" fn cc_sp_annotate_begin() -> Unit = "mbt_sp_annotate_begin"

///|
extern "C" fn cc_sp_annotate_key(down : Int32) -> Unit = "mbt_sp_annotate_key"

///|
extern "C" fn cc_sp_annotate_end() -> Unit = "mbt_sp_annotate_end"

///|
extern "C" fn cc_sp_exit(code : Int32) -> Unit = "mbt_sp_exit"

///|
#borrow(msg)
extern "C" fn cc_sp_eprintln(msg : Bytes) -> Unit = "mbt_sp_eprintln"

///|
pub fn sp_bridge_check() -> Bool {
  cc_sp_asr_check() != 0
}

///|
pub fn sp_drain_events() -> Array[NativeEvent] {
  let events : Array[NativeEvent] = []
  while true {
    let kind = cc_sp_pop_event()
    guard kind != 0 else { break }
    let arg1 = cc_sp_event_arg1()
    let arg2 = cc_sp_event_arg2()
    match kind {
      1 => events.push(Hotkey(action=arg1, down=arg2 != 0))
      2 => {
        let msg = @utf8.decode_lossy(cc_sp_event_text()[:])
        events.push(KeyProblem(msg))
      }
      3 => {
        let msg = @utf8.decode_lossy(cc_sp_event_text()[:])
        events.push(VoiceState(state=arg1, pct=arg2, msg~))
      }
      4 => {
        let text = @utf8.decode_lossy(cc_sp_event_text()[:])
        events.push(SpeechFinal(take=arg1, text~))
      }
      5 => {
        let path = @utf8.decode_lossy(cc_sp_event_text()[:])
        events.push(AnnotateDone(path))
      }
      6 => events.push(AnnotateCancel)
      7 => {
        let msg = @utf8.decode_lossy(cc_sp_event_text()[:])
        events.push(AnnotateError(msg))
      }
      _ => ()
    }
  }
  events
}

///|
pub fn sp_ax_trusted(prompt : Bool) -> Bool {
  @ApplicationServices.ax_check_process_trusted(prompt~)
}

///|
pub fn sp_ax_is_editable_focused() -> Bool {
  if !@ApplicationServices.ax_check_process_trusted() {
    return true
  }
  match @AppKit.NSWorkspace::shared_workspace().frontmost_application() {
    Some(front) =>
      match front.bundle_identifier() {
        Some(bid) =>
          for prefix in always_editable_bundle_ids {
            if bid == prefix || bid.has_prefix(prefix) {
              return true
            }
          }
        None => ()
      }
    None => ()
  }
  @ApplicationServices.ax_focused_element_is_editable(timeout_sec=0.1)
}

///|
pub fn sp_selection_read() -> String? {
  let b = cc_sp_selection_read_tagged()
  if b.length() > 0 && b[0] == b'1' {
    Some(@utf8.decode_lossy(b[1:]))
  } else {
    None
  }
}

///|
/// Screen rects (x, y, w, h; top-left origin of the primary screen) of the
/// frontmost app's selected text: one per line where the app supports line
/// queries, else one union rect (web views); empty when nothing is selected
/// or Accessibility is not granted. At most `max` rects.
pub fn sp_selection_line_rects(
  max~ : Int32 = 400,
) -> Array[(Double, Double, Double, Double)] {
  let buf = FixedArray::make(max * 4, 0.0)
  let n = cc_sp_selection_line_rects(buf, max).max(0).min(max)
  let out : Array[(Double, Double, Double, Double)] = []
  for i in 0..<n {
    out.push((buf[i * 4], buf[i * 4 + 1], buf[i * 4 + 2], buf[i * 4 + 3]))
  }
  out
}

///|
pub fn sp_held_modifiers() -> Bool {
  cc_sp_held_modifiers() != 0
}

///|
pub fn sp_post_command_key(keycode : Int32) -> Unit {
  cc_sp_post_command_key(keycode)
}

///|
pub fn sp_keys_install() -> Unit {
  ()
}

///|
pub fn sp_keys_bind(keys : FixedArray[@core.Shortcut?]) -> Unit {
  for hk in active_hotkeys {
    hk.unregister()
  }
  active_hotkeys.clear()
  let actions = @core.Action::all()
  for i in 0..<actions.length() {
    if i < keys.length() {
      match keys[i] {
        Some(sc) => {
          let action_idx = i
          match
            @AppKit.GlobalHotKey::register(
              sc.code.reinterpret_as_uint(),
              sc.mods.bits().reinterpret_as_uint(),
              fn() { cc_sp_evt_push(1, action_idx, 1, b"\x00") },
              on_release=fn() { cc_sp_evt_push(1, action_idx, 0, b"\x00") },
            ) {
            Some(hk) => active_hotkeys.push(hk)
            None => {
              let nm = actions[i].name()
              let label = if nm.length() > 0 { nm } else { "shortcut" }
              cc_sp_evt_push(
                2,
                0,
                0,
                cstr_bytes("\{label} shortcut is taken by another app"),
              )
            }
          }
        }
        None => ()
      }
    }
  }
}

///|
pub fn sp_speech_load_model(repo : String) -> Unit {
  cc_sp_speech_load_model(cstr_bytes(repo))
}

///|
pub fn sp_speech_model_cached(repo : String) -> Bool {
  cc_sp_speech_model_cached(cstr_bytes(repo)) != 0
}

///|
pub fn sp_default_voice_model() -> String {
  @utf8.decode_lossy(cc_sp_default_voice_model()[:])
}

///|
pub fn sp_speech_start(take : Int32) -> Unit {
  cc_sp_speech_start(take)
}

///|
pub fn sp_speech_stop(take : Int32, quote : String) -> Unit {
  cc_sp_speech_stop(take, cstr_bytes(quote))
}

///|
pub fn sp_speech_cancel() -> Unit {
  cc_sp_speech_cancel()
}

///|
pub fn sp_speech_level() -> Double {
  cc_sp_speech_level()
}

///|
pub fn sp_annotate_begin() -> Unit {
  cc_sp_annotate_begin()
}

///|
pub fn sp_annotate_key(down : Bool) -> Unit {
  cc_sp_annotate_key(if down { 1 } else { 0 })
}

///|
pub fn sp_annotate_end() -> Unit {
  cc_sp_annotate_end()
}

///|
pub fn sp_exit(code : Int32) -> Unit {
  cc_sp_exit(code)
}

///|
pub fn sp_eprintln(msg : String) -> Unit {
  cc_sp_eprintln(cstr_bytes(msg))
}
