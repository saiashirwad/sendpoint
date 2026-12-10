///|
/// Low-level FFI wrappers around the native macOS C/ObjC stub.

///|
pub(all) enum NativeEvent {
  Hotkey(action~ : @core.Action, down~ : Bool)
  KeyProblem(String)
  VoiceState(state~ : Int32, pct~ : Int32, msg~ : String)
  /// One transcript per part of the take, in order.
  SpeechFinal(take~ : Int32, heard~ : Bool, parts~ : Array[String])
  /// A closed part of a running take, decoded before the take ended.
  /// `until` is the frame its cut landed on (where the next part begins).
  SpeechPart(
    take~ : Int32,
    index~ : Int32,
    heard~ : Bool,
    until~ : Int32,
    text~ : String,
  )
  /// A spooled take decoded at launch; `ok` false without a voice model.
  TakeRecovered(ok~ : Bool, heard~ : Bool, parts~ : Array[String])
  /// A take failed: `reason` 1 = microphone did not start, 2 = no voice model.
  SpeechFailed(take~ : Int32, reason~ : Int32, msg~ : String)
}

///|
fn cstr_bytes(s : String) -> Bytes {
  @utf8.encode("\{s}\u{00}")
}

///|
let active_hotkeys : Array[@AppKit.GlobalHotKey] = []

///|
let active_event_queue : Ref[@Objc2Runtime.MainThreadEventQueue?] = {
  val: None,
}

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
extern "C" fn cc_sp_set_event_queue(raw_q : @Objc2Runtime.Ptr) -> Unit = "mbt_sp_set_event_queue"

///|
extern "C" fn cc_exit(code : Int32) -> Unit = "exit"

///|
#borrow(buf)
extern "C" fn cc_write(fd : Int32, buf : Bytes, len : UInt64) -> Int64 = "write"

///|
extern "C" fn cc_sp_asr_check() -> Int32 = "mbt_sp_asr_check"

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
#borrow(quote, cuts)
extern "C" fn cc_sp_speech_stop(
  take : Int32,
  quote : Bytes,
  tail_frames : Int32,
  cuts : FixedArray[Int32],
  n_cuts : Int32,
) -> Unit = "mbt_sp_speech_stop"

///|
extern "C" fn cc_sp_speech_close_part(
  take : Int32,
  index : Int32,
  frame : Int32,
) -> Unit = "mbt_sp_speech_close_part"

///|
extern "C" fn cc_sp_speech_release(take : Int32) -> Int32 = "mbt_sp_speech_release"

///|
extern "C" fn cc_sp_speech_press_frame() -> Int32 = "mbt_sp_speech_press_frame"

///|
extern "C" fn cc_sp_speech_frame_count() -> Int32 = "mbt_sp_speech_frame_count"

///|
#borrow(out)
extern "C" fn cc_sp_speech_frame_levels(
  out : FixedArray[Double],
  cap : Int32,
) -> Int32 = "mbt_sp_speech_frame_levels"

///|
extern "C" fn cc_sp_mic_set_warm(want : Int32) -> Unit = "mbt_sp_mic_set_warm"

///|
#borrow(path, repo, cuts)
extern "C" fn cc_sp_transcribe_file(
  path : Bytes,
  repo : Bytes,
  cuts : FixedArray[Int32],
  n_cuts : Int32,
) -> Bytes = "mbt_sp_transcribe_file"

///|
extern "C" fn cc_sp_speech_cancel() -> Unit = "mbt_sp_speech_cancel"

///|
extern "C" fn cc_sp_speech_level() -> Double = "mbt_sp_speech_level"

///|
pub fn sp_bridge_check() -> Bool {
  cc_sp_asr_check() != 0
}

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
    3 => Some(VoiceState(state=arg1, pct=arg2, msg=text))
    4 => {
      let parts = text.split("\u{1f}").map(v => v.to_owned()).collect()
      Some(SpeechFinal(take=arg1, heard=arg2 != 0, parts~))
    }
    5 => Some(SpeechFailed(take=arg1, reason=arg2, msg=text))
    6 => {
      // "<frame>\u{1f}<transcript>"
      let (until, said) = match text.find("\u{1f}") {
        Some(at) =>
          (
            @string.parse_int(text[:at].to_owned()) catch {
              _ => 0
            },
            text[at + 1:].to_owned(),
          )
        None => (0, text)
      }
      Some(
        SpeechPart(
          take=arg1,
          index=arg2 >> 1,
          heard=(arg2 & 1) != 0,
          until~,
          text=said,
        ),
      )
    }
    7 => {
      let parts = text.split("\u{1f}").map(v => v.to_owned()).collect()
      Some(TakeRecovered(ok=arg1 != 0, heard=arg2 != 0, parts~))
    }
    _ => None
  }
}

///|
/// Register the main-thread handler receiving native bridge events via
/// `Objc2Runtime::MainThreadEventQueue`.
pub fn sp_on_native_event(handler : (NativeEvent) -> Unit) -> Unit {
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
  cc_sp_set_event_queue(q.raw_handle())
  active_event_queue.val = Some(q)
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
    Some(front) => {
      match front.bundle_identifier() {
        Some(bid) =>
          for prefix in always_editable_bundle_ids {
            if bid == prefix || bid.has_prefix(prefix) {
              return true
            }
          }
        None => ()
      }
      @ApplicationServices.ax_focused_element_is_editable(
        pid=front.process_identifier(),
        timeout_sec=0.1,
      )
    }
    None => @ApplicationServices.ax_focused_element_is_editable(timeout_sec=0.1)
  }
}

///|
pub fn sp_selection_read() -> String? {
  @ApplicationServices.ax_focused_selection_or_empty(
    pid=frontmost_pid(),
    timeout_sec=0.1,
  )
}

///|
pub fn sp_held_modifiers() -> Bool {
  let flags = @CoreGraphics.cg_held_modifiers()
  flags.contains(@CoreGraphics.CGEventFlags::mask_control()) ||
  flags.contains(@CoreGraphics.CGEventFlags::mask_alternate()) ||
  flags.contains(@CoreGraphics.CGEventFlags::mask_shift())
}

///|
pub fn sp_post_command_key(keycode : Int32) -> Unit {
  ignore(
    @CoreGraphics.cg_post_key_combo(
      keycode.to_uint16(),
      @CoreGraphics.CGEventFlags::mask_command(),
    ),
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
/// Finish `take`, keeping `tail_frames` 20 ms frames after its release, and
/// transcribe it, splitting at `cuts` (20 ms frames from the take's first
/// sample).
pub fn sp_speech_stop(
  take : Int32,
  quote : String,
  tail_frames : Int32,
  cuts : FixedArray[Int32],
) -> Unit {
  cc_sp_speech_stop(take, cstr_bytes(quote), tail_frames, cuts, cuts.length())
}

///|
/// Close part `index` of the running `take` at `frame` (20 ms frames from the
/// take's first sample) and decode it in the background; its transcript
/// arrives as `SpeechPart`.
pub fn sp_speech_close_part(take : Int32, index : Int32, frame : Int32) -> Unit {
  cc_sp_speech_close_part(take, index, frame)
}

///|
/// Mark `take`'s key release; the frame it falls in, or `None` when `take` is
/// not recording.
pub fn sp_speech_release(take : Int32) -> Int32? {
  let frame = cc_sp_speech_release(take)
  if frame < 0 {
    None
  } else {
    Some(frame)
  }
}

///|
/// The frame the running take's key went down in (after its pre-roll).
pub fn sp_speech_press_frame() -> Int32 {
  cc_sp_speech_press_frame()
}

///|
/// How many 20 ms frames the running take holds so far, pre-roll included.
pub fn sp_speech_frame_count() -> Int32 {
  cc_sp_speech_frame_count()
}

///|
/// One DC-removed level (dBFS) per 20 ms frame of the running take so far.
pub fn sp_speech_frame_levels() -> ArrayView[Double] {
  let buf = FixedArray::make(cc_sp_speech_frame_count(), 0.0)
  let n = cc_sp_speech_frame_levels(buf, buf.length())
  buf[:n]
}

///|
/// Keep the microphone open between takes (it stays cold for Bluetooth inputs).
pub fn sp_mic_set_warm(want : Bool) -> Unit {
  cc_sp_mic_set_warm(if want { 1 } else { 0 })
}

///|
#borrow(path)
extern "C" fn cc_sp_spool_set_path(path : Bytes) -> Unit = "mbt_sp_spool_set_path"

///|
/// Spool every take's audio to `path` (16 kHz mono int16, once a second).
pub fn sp_spool_set_path(path : String) -> Unit {
  cc_sp_spool_set_path(cstr_bytes(path))
}

///|
#borrow(path, cuts)
extern "C" fn cc_sp_recover_take(
  path : Bytes,
  from_frame : Int32,
  cuts : FixedArray[Int32],
  n_cuts : Int32,
) -> Unit = "mbt_sp_recover_take"

///|
/// Decode the spooled take at `path` from `from_frame`, split at `cuts`
/// (absolute 20 ms frames), in the background; the result arrives as
/// `TakeRecovered`.
pub fn sp_recover_take(
  path : String,
  from_frame : Int32,
  cuts : FixedArray[Int32],
) -> Unit {
  cc_sp_recover_take(cstr_bytes(path), from_frame, cuts, cuts.length())
}

///|
#borrow(path, repo, cuts)
extern "C" fn cc_sp_simulate_recovery(
  path : Bytes,
  repo : Bytes,
  from_frame : Int32,
  cuts : FixedArray[Int32],
  n_cuts : Int32,
) -> Int32 = "mbt_sp_simulate_recovery"

///|
/// Smoke runner: load `model` and recover the spool at `path` as the app does
/// at launch, printing the parts. False when the model did not load.
pub fn sp_simulate_recovery(
  path : String,
  model : String,
  from_frame : Int32,
  cuts : FixedArray[Int32],
) -> Bool {
  cc_sp_simulate_recovery(
    cstr_bytes(path),
    cstr_bytes(model),
    from_frame,
    cuts,
    cuts.length(),
  ) !=
  0
}

///|
#borrow(path, repo, cuts, spool)
extern "C" fn cc_sp_simulate_session(
  path : Bytes,
  repo : Bytes,
  cuts : FixedArray[Int32],
  n_cuts : Int32,
  speed : Int32,
  early : Int32,
  spool : Bytes,
  crash_frame : Int32,
) -> Int32 = "mbt_sp_simulate_session"

///|
/// Play the audio file at `path` into a take `speed` times faster than real
/// time, closing a part at each of `cuts` (20 ms frames) as the audio reaches
/// it (only when `early`), then stop it; prints when each part and the final
/// transcript arrive. With `spool` the take is spooled there, and with
/// `crash_frame` the process exits abruptly at that frame, take still running.
/// False when the model or file did not load.
pub fn sp_simulate_session(
  path : String,
  model : String,
  cuts : FixedArray[Int32],
  speed~ : Int32,
  early~ : Bool,
  spool~ : String = "",
  crash_frame~ : Int32 = 0,
) -> Bool {
  cc_sp_simulate_session(
    cstr_bytes(path),
    cstr_bytes(model),
    cuts,
    cuts.length(),
    speed,
    if early {
      1
    } else {
      0
    },
    cstr_bytes(spool),
    crash_frame,
  ) !=
  0
}

///|
/// Load `model` and run the post-capture path (level gate, VAD, pause chunks,
/// padding, decode) over the audio file at `path`, splitting at `cuts`
/// (20 ms frames): whether the VAD heard speech and one raw transcript per
/// part, or an error message.
pub fn sp_transcribe_file(
  path : String,
  model : String,
  cuts : FixedArray[Int32],
) -> Result[(Bool, Array[String]), String] {
  let out = @utf8.decode_lossy(
    cc_sp_transcribe_file(
      cstr_bytes(path),
      cstr_bytes(model),
      cuts,
      cuts.length(),
    )[:],
  )
  match out[:] {
    [heard, 'T', .. text] => {
      let raw = text.to_owned()
      let parts = raw.split("\u{1f}").map(v => v.to_owned()).collect()
      Ok((heard == '1', parts))
    }
    ['E', .. err] => Err(err.to_owned())
    _ => Err("no result")
  }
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
pub fn sp_exit(code : Int32) -> Unit {
  cc_exit(code)
}

///|
pub fn sp_eprintln(msg : String) -> Unit {
  let bytes = @utf8.encode("\{msg}\n")
  ignore(cc_write(2, bytes, bytes.length().to_uint64()))
}
