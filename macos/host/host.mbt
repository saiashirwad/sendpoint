///|
/// Host abstraction separating Sendpoint's controller from live macOS effects,
/// enabling clean mock implementations in tests without smoke hooks in prod.

///|
pub(open) trait Host {
  fn render(Self, @core.World) -> Unit
  fn mic_start(Self, Int32) -> Unit
  fn mic_stop(Self, Int32, Array[Int32]) -> Unit
  fn mic_cancel(Self) -> Unit
  /// Keep the microphone open between takes or not; called after every event
  /// with `World::wants_warm_mic`, so it must be cheap when nothing changes.
  fn mic_warm(Self, Bool) -> Unit
  fn reload_voice_model(Self, @core.VoiceModel) -> Unit
  fn paste_text(Self, String) -> Unit
  fn copy_text(Self, String) -> Unit
  fn is_editable_focused(Self) -> Bool
  /// The name of the app in front, for the history; "" when unknown.
  fn front_app(Self) -> String
  fn bind_keys(Self, FixedArray[@core.Shortcut?]) -> Unit
  fn schedule_preview_expiry(Self, Int32, () -> Unit) -> Unit
  fn schedule_toast_expiry(Self, Int32, () -> Unit) -> Unit
}

///|
pub struct LiveHost {
  priv mut panels : Panels?
  priv mut status_menu : StatusMenu?
  priv timers : Timers
  priv mut speech_timer : @Foundation.NSTimer?
  priv mut emit : (@core.Event) -> Unit
}

///|
pub fn LiveHost::new(timers : Timers) -> LiveHost {
  {
    panels: None,
    status_menu: None,
    timers,
    speech_timer: None,
    emit: fn(_) { () },
  }
}

///|
pub fn LiveHost::on_speech(
  self : LiveHost,
  emit : (@core.Event) -> Unit,
) -> Unit {
  self.emit = emit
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
/// Pump the session only while there is work. Translate typed library output
/// directly into controller events, without flattening parts into strings.
fn LiveHost::pump(self : LiveHost) -> Unit {
  let session = @speech.Session::shared()
  if self.speech_timer is Some(_) || !session.pending() {
    return
  }
  self.speech_timer = Some(
    self.timers.every(0.01, fn(timer) {
      if session.poll() is Some(event) {
        let message : @core.Event = match event {
          Preparing => VoiceChanged(Preparing)
          Downloading(pct) => VoiceChanged(Downloading(pct))
          Ready => VoiceChanged(Ready)
          Unavailable(msg) => {
            @sys.sp_eprintln("voice: " + msg)
            VoiceChanged(Unavailable(msg))
          }
          Final(take, result) =>
            Final(
              take~,
              heard=result.heard().unwrap_or(result.gate != Silent),
              result.parts.map(p => p.text()),
            )
          MicFailed(take) => VoiceFailed(take~, MicUnavailable)
          DecodeFailed(take) => VoiceFailed(take~, ModelNotLoaded)
        }
        (self.emit)(message)
      }
      if !session.pending() {
        timer.invalidate()
        self.speech_timer = None
      }
    }),
  )
}

///|
pub impl Host for LiveHost with fn mic_start(self, take) {
  @speech.Session::shared().start(take)
  self.pump()
}

///|
pub impl Host for LiveHost with fn mic_stop(self, take, cuts) {
  @speech.Session::shared().finish(take, marks=@sys.speech_marks(cuts[:])[:])
  self.pump()
}

///|
pub impl Host for LiveHost with fn mic_cancel(self) {
  @speech.Session::shared().cancel()
  self.pump()
}

///|
pub impl Host for LiveHost with fn mic_warm(_self, want) {
  @speech.Session::shared().set_warm(want)
}

///|
pub fn LiveHost::prepare_speech(
  self : LiveHost,
  model : @core.VoiceModel,
  download~ : Bool = true,
) -> Unit {
  @speech.Session::shared().prepare(@sys.speech_cache(), model, download~)
  self.pump()
}

///|
pub impl Host for LiveHost with fn reload_voice_model(self, model) {
  self.prepare_speech(model)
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
pub impl Host for LiveHost with fn front_app(_self) -> String {
  @sys.sp_frontmost_name()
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
