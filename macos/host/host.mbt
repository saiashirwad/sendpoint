///|
/// Host abstraction separating Sendpoint's controller from live macOS effects,
/// enabling clean mock implementations in tests without smoke hooks in prod.

///|
pub(open) trait Host {
  fn render(Self, @core.World) -> Unit
  fn mic_start(Self, Int32) -> Unit
  fn mic_stop(Self, Int32, String) -> Unit
  fn mic_cancel(Self) -> Unit
  fn annotate_begin(Self) -> Unit
  fn annotate_key(Self, Bool) -> Unit
  fn annotate_end(Self) -> Unit
  fn reload_voice_model(Self, String) -> Unit
  fn paste_text(Self, String) -> Unit
  fn copy_text(Self, String) -> Unit
  fn is_editable_focused(Self) -> Bool
  fn open_file(Self, String) -> Unit
  fn bind_keys(Self, FixedArray[@core.Shortcut?]) -> Unit
  fn schedule_preview_expiry(Self, Int32, () -> Unit) -> Unit
  fn schedule_toast_expiry(Self, Int32, () -> Unit) -> Unit
}

///|
pub struct LiveHost {
  priv mut panels : Panels?
  priv mut status_menu : StatusMenu?
  priv timers : Timers
}

///|
pub fn LiveHost::new(timers : Timers) -> LiveHost {
  { panels: None, status_menu: None, timers, }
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
pub impl Host for LiveHost with fn mic_stop(_self, take, quote) {
  @sys.sp_speech_stop(take, quote)
}

///|
pub impl Host for LiveHost with fn mic_cancel(_self) {
  @sys.sp_speech_cancel()
}

///|
pub impl Host for LiveHost with fn annotate_begin(_self) {
  @sys.sp_annotate_begin()
}

///|
pub impl Host for LiveHost with fn annotate_key(_self, down) {
  @sys.sp_annotate_key(down)
}

///|
pub impl Host for LiveHost with fn annotate_end(_self) {
  @sys.sp_annotate_end()
}

///|
pub impl Host for LiveHost with fn reload_voice_model(_self, model) {
  @sys.sp_speech_load_model(model)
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
pub impl Host for LiveHost with fn open_file(self, path) {
  if self.panels is Some(p) && p.preview_attachment(path) {
    return
  }
  open_in_editor(path)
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
