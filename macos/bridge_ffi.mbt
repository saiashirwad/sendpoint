pub(all) enum BridgeEvent {
  Hotkey(action~ : Int, down~ : Bool)
  KeyProblem(String)
  FallbackQuote(String)
  VoiceState(state~ : Int, pct~ : Int, msg~ : String)
  SpeechFinal(take~ : Int, text~ : String)
  EditorInput(String)
  EditorCommit
  EditorCancel
}

fn cstr_bytes(s : String) -> Bytes {
  @utf8.encode(s + "\u{00}")
}

extern "C" fn cc_mbt_sp_bridge_check() -> Int = "mbt_sp_bridge_check"
extern "C" fn cc_mbt_sp_pop_event() -> Int = "mbt_sp_pop_event"
extern "C" fn cc_mbt_sp_event_arg1() -> Int = "mbt_sp_event_arg1"
extern "C" fn cc_mbt_sp_event_arg2() -> Int = "mbt_sp_event_arg2"
extern "C" fn cc_mbt_sp_event_text() -> Bytes = "mbt_sp_event_text"

extern "C" fn cc_mbt_sp_ax_trusted(prompt : Int) -> Int = "mbt_sp_ax_trusted"
extern "C" fn cc_mbt_sp_open_accessibility_settings() -> Unit = "mbt_sp_open_accessibility_settings"
extern "C" fn cc_mbt_sp_selection_read_tagged() -> Bytes = "mbt_sp_selection_read_tagged"
extern "C" fn cc_mbt_sp_selection_copy_fallback(timeout : Double) -> Unit = "mbt_sp_selection_copy_fallback"

#borrow(text)
extern "C" fn cc_mbt_sp_selection_paste(text : Bytes) -> Unit = "mbt_sp_selection_paste"

extern "C" fn cc_mbt_sp_keys_install() -> Unit = "mbt_sp_keys_install"
extern "C" fn cc_mbt_sp_keys_bind_begin() -> Unit = "mbt_sp_keys_bind_begin"

#borrow(name)
extern "C" fn cc_mbt_sp_keys_bind_set(idx : Int, code : Int, mods : Int, name : Bytes) -> Unit = "mbt_sp_keys_bind_set"

extern "C" fn cc_mbt_sp_keys_bind_commit(count : Int) -> Unit = "mbt_sp_keys_bind_commit"

extern "C" fn cc_mbt_sp_speech_init() -> Unit = "mbt_sp_speech_init"

#borrow(repo)
extern "C" fn cc_mbt_sp_speech_load_model(repo : Bytes) -> Unit = "mbt_sp_speech_load_model"

extern "C" fn cc_mbt_sp_speech_start(take : Int) -> Unit = "mbt_sp_speech_start"

#borrow(quote)
extern "C" fn cc_mbt_sp_speech_stop(take : Int, quote : Bytes) -> Unit = "mbt_sp_speech_stop"

extern "C" fn cc_mbt_sp_speech_cancel() -> Unit = "mbt_sp_speech_cancel"
extern "C" fn cc_mbt_sp_speech_level() -> Double = "mbt_sp_speech_level"

extern "C" fn cc_mbt_sp_create_card_panel(width : Double, height : Double, opacity : Double) -> @Objc2Runtime.NullableObject = "mbt_sp_create_card_panel"
extern "C" fn cc_mbt_sp_create_readout_panel() -> @Objc2Runtime.NullableObject = "mbt_sp_create_readout_panel"

#borrow(win)
extern "C" fn cc_mbt_sp_layout_card_panel(win : @Objc2Runtime.Object, width : Double, height : Double, opacity : Double) -> Unit = "mbt_sp_layout_card_panel"

#borrow(win)
extern "C" fn cc_mbt_sp_present_panel_bottom_centre(win : @Objc2Runtime.Object, width : Double, height : Double, make_key : Int) -> Unit = "mbt_sp_present_panel_bottom_centre"

#borrow(win)
extern "C" fn cc_mbt_sp_hide_panel(win : @Objc2Runtime.Object) -> Unit = "mbt_sp_hide_panel"

#borrow(container)
extern "C" fn cc_mbt_sp_attach_note_editor(container : @Objc2Runtime.Object) -> Int = "mbt_sp_attach_note_editor"

#borrow(text)
extern "C" fn cc_mbt_sp_editor_set_value(handle : Int, text : Bytes) -> Unit = "mbt_sp_editor_set_value"

#borrow(text)
extern "C" fn cc_mbt_sp_editor_set_placeholder(handle : Int, text : Bytes) -> Unit = "mbt_sp_editor_set_placeholder"

extern "C" fn cc_mbt_sp_editor_set_font_size(handle : Int, size : Double) -> Unit = "mbt_sp_editor_set_font_size"
extern "C" fn cc_mbt_sp_editor_set_editable(handle : Int, editable : Int) -> Unit = "mbt_sp_editor_set_editable"
extern "C" fn cc_mbt_sp_editor_focus(handle : Int) -> Unit = "mbt_sp_editor_focus"
extern "C" fn cc_mbt_sp_editor_destroy(handle : Int) -> Unit = "mbt_sp_editor_destroy"

extern "C" fn cc_mbt_sp_default_data_dir() -> Bytes = "mbt_sp_default_data_dir"
extern "C" fn cc_mbt_sp_default_config_path() -> Bytes = "mbt_sp_default_config_path"

#borrow(path)
extern "C" fn cc_mbt_sp_read_text_file_tagged(path : Bytes) -> Bytes = "mbt_sp_read_text_file_tagged"

#borrow(path, content)
extern "C" fn cc_mbt_sp_write_text_atomic(path : Bytes, content : Bytes) -> Int = "mbt_sp_write_text_atomic"

#borrow(path)
extern "C" fn cc_mbt_sp_file_mtime_ms(path : Bytes) -> Int64 = "mbt_sp_file_mtime_ms"

#borrow(path)
extern "C" fn cc_mbt_sp_mkdir_p(path : Bytes) -> Int = "mbt_sp_mkdir_p"

#borrow(prefix)
extern "C" fn cc_mbt_sp_mkdtemp(prefix : Bytes) -> Bytes = "mbt_sp_mkdtemp"

#borrow(path)
extern "C" fn cc_mbt_sp_rm_rf(path : Bytes) -> Int = "mbt_sp_rm_rf"

#borrow(path)
extern "C" fn cc_mbt_sp_open_in_editor(path : Bytes) -> Unit = "mbt_sp_open_in_editor"

extern "C" fn cc_mbt_sp_exit(code : Int) -> Unit = "mbt_sp_exit"

#borrow(msg)
extern "C" fn cc_mbt_sp_eprintln(msg : Bytes) -> Unit = "mbt_sp_eprintln"

pub fn sp_bridge_check() -> Bool {
  cc_mbt_sp_bridge_check() != 0
}

pub fn sp_drain_events() -> Array[BridgeEvent] {
  let events : Array[BridgeEvent] = []
  while true {
    let kind = cc_mbt_sp_pop_event()
    if kind == 0 {
      break
    }
    let arg1 = cc_mbt_sp_event_arg1()
    let arg2 = cc_mbt_sp_event_arg2()
    match kind {
      1 => events.push(Hotkey(action=arg1, down=arg2 != 0))
      2 => {
        let msg = @utf8.decode_lossy(cc_mbt_sp_event_text()[:])
        events.push(KeyProblem(msg))
      }
      3 => {
        let quote = @utf8.decode_lossy(cc_mbt_sp_event_text()[:])
        events.push(FallbackQuote(quote))
      }
      4 => {
        let msg = @utf8.decode_lossy(cc_mbt_sp_event_text()[:])
        events.push(VoiceState(state=arg1, pct=arg2, msg~))
      }
      5 => {
        let text = @utf8.decode_lossy(cc_mbt_sp_event_text()[:])
        events.push(SpeechFinal(take=arg1, text~))
      }
      6 => {
        let body = @utf8.decode_lossy(cc_mbt_sp_event_text()[:])
        events.push(EditorInput(body))
      }
      7 => events.push(EditorCommit)
      8 => events.push(EditorCancel)
      _ => ()
    }
  }
  events
}

pub fn sp_ax_trusted(prompt : Bool) -> Bool {
  cc_mbt_sp_ax_trusted(if prompt { 1 } else { 0 }) != 0
}

pub fn sp_open_accessibility_settings() -> Unit {
  cc_mbt_sp_open_accessibility_settings()
}

pub fn sp_selection_read() -> String? {
  let b = cc_mbt_sp_selection_read_tagged()
  if b.length() > 0 && b[0] == b'1' {
    Some(@utf8.decode_lossy(b[1:]))
  } else {
    None
  }
}

pub fn sp_selection_copy_fallback(timeout : Double) -> Unit {
  cc_mbt_sp_selection_copy_fallback(timeout)
}

pub fn sp_selection_paste(text : String) -> Unit {
  cc_mbt_sp_selection_paste(cstr_bytes(text))
}

pub fn sp_keys_install() -> Unit {
  cc_mbt_sp_keys_install()
}

pub fn sp_keys_bind(keys : Array[@core.Shortcut?]) -> Unit {
  cc_mbt_sp_keys_bind_begin()
  let actions = @core.Action::all()
  for i = 0; i < actions.length(); i = i + 1 {
    let name_bytes = cstr_bytes(actions[i].name())
    if i < keys.length() {
      match keys[i] {
        Some(sc) => cc_mbt_sp_keys_bind_set(i, sc.code, sc.mods, name_bytes)
        None => cc_mbt_sp_keys_bind_set(i, -1, 0, name_bytes)
      }
    } else {
      cc_mbt_sp_keys_bind_set(i, -1, 0, name_bytes)
    }
  }
  cc_mbt_sp_keys_bind_commit(actions.length())
}

pub fn sp_speech_init() -> Unit {
  cc_mbt_sp_speech_init()
}

pub fn sp_speech_load_model(repo : String) -> Unit {
  cc_mbt_sp_speech_load_model(cstr_bytes(repo))
}

pub fn sp_speech_start(take : Int) -> Unit {
  cc_mbt_sp_speech_start(take)
}

pub fn sp_speech_stop(take : Int, quote : String) -> Unit {
  cc_mbt_sp_speech_stop(take, cstr_bytes(quote))
}

pub fn sp_speech_cancel() -> Unit {
  cc_mbt_sp_speech_cancel()
}

pub fn sp_speech_level() -> Double {
  cc_mbt_sp_speech_level()
}

pub fn sp_create_card_panel(width : Double, height : Double, opacity : Double) -> @AppKit.NSWindow {
  let obj = @Objc2Runtime.nonnull_object(
    cc_mbt_sp_create_card_panel(width, height, opacity),
    "mbt_sp_create_card_panel",
  )
  @AppKit.NSWindow::from_object(obj)
}

pub fn sp_create_readout_panel() -> @AppKit.NSWindow {
  let obj = @Objc2Runtime.nonnull_object(
    cc_mbt_sp_create_readout_panel(),
    "mbt_sp_create_readout_panel",
  )
  @AppKit.NSWindow::from_object(obj)
}

pub fn sp_layout_card_panel(win : @AppKit.NSWindow, width : Double, height : Double, opacity : Double) -> Unit {
  cc_mbt_sp_layout_card_panel(win.as_object(), width, height, opacity)
}

pub fn sp_present_panel_bottom_centre(
  win : @AppKit.NSWindow,
  width : Double,
  height : Double,
  make_key : Bool,
) -> Unit {
  cc_mbt_sp_present_panel_bottom_centre(win.as_object(), width, height, if make_key { 1 } else { 0 })
}

pub fn sp_hide_panel(win : @AppKit.NSWindow) -> Unit {
  cc_mbt_sp_hide_panel(win.as_object())
}

pub fn sp_attach_note_editor(container : @AppKit.NSView) -> Int {
  cc_mbt_sp_attach_note_editor(container.as_object())
}

pub fn sp_editor_set_value(handle : Int, text : String) -> Unit {
  cc_mbt_sp_editor_set_value(handle, cstr_bytes(text))
}

pub fn sp_editor_set_placeholder(handle : Int, text : String) -> Unit {
  cc_mbt_sp_editor_set_placeholder(handle, cstr_bytes(text))
}

pub fn sp_editor_set_font_size(handle : Int, size : Double) -> Unit {
  cc_mbt_sp_editor_set_font_size(handle, size)
}

pub fn sp_editor_set_editable(handle : Int, editable : Bool) -> Unit {
  cc_mbt_sp_editor_set_editable(handle, if editable { 1 } else { 0 })
}

pub fn sp_editor_focus(handle : Int) -> Unit {
  cc_mbt_sp_editor_focus(handle)
}

pub fn sp_editor_destroy(handle : Int) -> Unit {
  cc_mbt_sp_editor_destroy(handle)
}

pub fn sp_default_data_dir() -> String {
  @utf8.decode_lossy(cc_mbt_sp_default_data_dir()[:])
}

pub fn sp_default_config_path() -> String {
  @utf8.decode_lossy(cc_mbt_sp_default_config_path()[:])
}

pub fn sp_read_text_file(path : String) -> String? {
  let b = cc_mbt_sp_read_text_file_tagged(cstr_bytes(path))
  if b.length() > 0 && b[0] == b'1' {
    Some(@utf8.decode_lossy(b[1:]))
  } else {
    None
  }
}

pub fn sp_write_text_atomic(path : String, content : String) -> Bool {
  cc_mbt_sp_write_text_atomic(cstr_bytes(path), cstr_bytes(content)) != 0
}

pub fn sp_file_mtime_ms(path : String) -> Int64 {
  cc_mbt_sp_file_mtime_ms(cstr_bytes(path))
}

pub fn sp_mkdir_p(path : String) -> Bool {
  cc_mbt_sp_mkdir_p(cstr_bytes(path)) != 0
}

pub fn sp_mkdtemp(prefix : String) -> String? {
  let b = cc_mbt_sp_mkdtemp(cstr_bytes(prefix))
  if b.length() > 0 {
    Some(@utf8.decode_lossy(b[:]))
  } else {
    None
  }
}

pub fn sp_rm_rf(path : String) -> Unit {
  ignore(cc_mbt_sp_rm_rf(cstr_bytes(path)))
}

pub fn sp_open_in_editor(path : String) -> Unit {
  cc_mbt_sp_open_in_editor(cstr_bytes(path))
}

pub fn sp_exit(code : Int) -> Unit {
  cc_mbt_sp_exit(code)
}

pub fn sp_eprintln(msg : String) -> Unit {
  cc_mbt_sp_eprintln(cstr_bytes(msg))
}
