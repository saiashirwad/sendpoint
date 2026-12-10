///|
/// Host abstraction separating Sendpoint's controller from live macOS effects,
/// enabling clean mock implementations in tests without smoke hooks in prod.

///|
pub(open) trait Host {
  fn render(Self, @core.World) -> Unit
  fn mic_start(Self, Int32) -> Unit
  fn mic_stop(Self, Int32, String, Array[Int32]) -> Unit
  fn mic_cancel(Self) -> Unit
  /// Close part `index` of `take` at `frame` and decode it while the take runs.
  fn mic_close_part(Self, Int32, Int32, Int32) -> Unit
  /// Keep the microphone open between takes or not; called after every event
  /// with `World::wants_warm_mic`, so it must be cheap when nothing changes.
  fn mic_warm(Self, Bool) -> Unit
  fn reload_voice_model(Self, @core.VoiceModel) -> Unit
  fn paste_text(Self, String) -> Unit
  fn copy_text(Self, String) -> Unit
  fn is_editable_focused(Self) -> Bool
  fn bind_keys(Self, FixedArray[@core.Shortcut?]) -> Unit
  fn schedule_preview_expiry(Self, Int32, () -> Unit) -> Unit
  fn schedule_toast_expiry(Self, Int32, () -> Unit) -> Unit
}

///|
pub struct LiveHost {
  priv mut panels : Panels?
  priv mut status_menu : StatusMenu?
  priv timers : Timers
  /// Polls a released take's frame levels until its tail is decided.
  priv mut tail_timer : @Foundation.NSTimer?
}

///|
pub fn LiveHost::new(timers : Timers) -> LiveHost {
  { panels: None, status_menu: None, timers, tail_timer: None, }
}

///|
fn LiveHost::stop_tail(self : LiveHost) -> Unit {
  if self.tail_timer is Some(t) {
    t.invalidate()
    self.tail_timer = None
  }
}

///|
pub fn LiveHost::set_panels(self : LiveHost, panels : Panels) -> Unit {
  self.panels = Some(panels)
}

///|
pub fn LiveHost::set_status_menu(
  self : LiveHost,
  status_menu : StatusMenu,
) -> Unit {
  self.status_menu = Some(status_menu)
}

///|
pub fn LiveHost::render_status_menu(
  self : LiveHost,
  world : @core.World,
) -> Unit {
  if self.status_menu is Some(sm) {
    sm.render(world)
  }
}

///|
pub impl Host for LiveHost with fn render(self, world) {
  if self.panels is Some(p) {
    p.render(world)
  }
  if self.status_menu is Some(sm) {
    sm.render(world)
  }
}

///|
pub impl Host for LiveHost with fn mic_start(_self, take) {
  @sys.sp_speech_start(take)
}

///|
/// The key is up: keep recording through the adaptive release tail
/// (`@core.release_tail_frames`), then finish the take.
pub impl Host for LiveHost with fn mic_stop(self, take, quote, cuts) {
  self.stop_tail()
  guard @sys.sp_speech_release(take) is Some(release) else { return }
  let press = @sys.sp_speech_press_frame()
  let released_ms = now_ms()
  let poll = fn() -> Bool {
    let waited_ms = (now_ms() - released_ms).to_int()
    match
      @core.release_tail_frames(
        @sys.sp_speech_frame_levels(),
        press~,
        release~,
        waited_ms~,
      ) {
      Some(tail) => {
        @sys.sp_speech_stop(take, quote, tail, FixedArray::from_array(cuts[:]))
        true
      }
      None => false
    }
  }
  if !poll() {
    let interval = @core.voice_frame_ms.to_double() / 1000.0
    self.tail_timer = Some(
      self.timers.every(interval, fn(_t) { if poll() { self.stop_tail() } }),
    )
  }
}

///|
pub impl Host for LiveHost with fn mic_cancel(self) {
  self.stop_tail()
  @sys.sp_speech_cancel()
}

///|
pub impl Host for LiveHost with fn mic_close_part(_self, take, index, frame) {
  @sys.sp_speech_close_part(take, index, frame)
}

///|
pub impl Host for LiveHost with fn mic_warm(_self, want) {
  @sys.sp_mic_set_warm(want)
}

///|
pub impl Host for LiveHost with fn reload_voice_model(_self, model) {
  @sys.sp_speech_load_model(model.id())
}

///|
pub impl Host for LiveHost with fn paste_text(self, text) {
  paste_text_with_restore(text, self.timers)
}

///|
pub impl Host for LiveHost with fn copy_text(_self, text) {
  copy_text_to_clipboard(text)
}

///|
pub impl Host for LiveHost with fn is_editable_focused(_self) -> Bool {
  @sys.sp_ax_is_editable_focused()
}

///|
pub impl Host for LiveHost with fn bind_keys(_self, keys) {
  @sys.sp_keys_bind(keys)
}

///|
pub impl Host for LiveHost with fn schedule_preview_expiry(self, _id, on_expire) {
  self.timers.after(1.8, on_expire)
}

///|
pub impl Host for LiveHost with fn schedule_toast_expiry(self, _id, on_expire) {
  self.timers.after(4.0, on_expire)
}
