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
  /// Insert text into the focused field, and report once what became of it.
  fn paste_text(Self, String, (@input.Outcome) -> Unit) -> Unit
  /// The same for dictated text, which only goes to the app that had focus at
  /// the last `begin_dictation`.
  fn type_text(Self, String, (@input.Outcome) -> Unit) -> Unit
  fn copy_text(Self, String) -> Unit
  fn is_editable_focused(Self) -> Bool
  /// Remember the focused app for `type_text`, and answer like
  /// `is_editable_focused`.
  fn begin_dictation(Self) -> Bool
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
  priv focus : &@input.FocusContext
  priv injector : @input.Injector
  priv mut dictating : @input.Target?
  priv mut dictation_id : Int32
  priv mut t3 : Bool
}

///|
pub fn LiveHost::new(timers : Timers) -> LiveHost {
  let focus = @mac_input.MacFocus::new(types_anywhere~)
  {
    panels: None,
    status_menu: None,
    timers,
    speech_timer: None,
    emit: fn(_) { () },
    focus,
    // Electron may still be handling the key after half a second. Verified
    // writes still restore immediately. Keep a single serialized injector.
    injector: @mac_input.injector(focus~, timing={
      ..@input.Timing::default(),
      confirm: 1.0,
    }),
    dictating: None,
    dictation_id: 0,
    t3: false,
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
pub impl Host for LiveHost with fn paste_text(self, text, on_done) {
  self.injector.insert(text, on_done)
}

///|
pub impl Host for LiveHost with fn type_text(self, text, on_done) {
  let id = self.dictation_id
  let t3 = self.t3
  let prepare_paste = if t3 {
    Some(@mac_input.paste_menu_command)
  } else {
    None
  }
  self.injector.insert(text, into?=self.dictating, prepare_paste?, fn(outcome) {
    if self.status_menu is Some(menu) && menu.recovery.offer(id, outcome, text) {
      // No second paste. The user can recover the text even when history is off.
      self.timers.after(60.0, fn() { menu.recovery.expire(id) })
      if t3 {
        (self.emit)(
          ShowNotice("Paste unconfirmed · Copy Last Dictation in ✎"),
        )
      }
    }
    on_done(outcome)
  })
}

///|
pub impl Host for LiveHost with fn copy_text(self, text) {
  self.injector.write(text, on_done=fn(ok) {
    if !ok {
      @sys.sp_eprintln("clipboard: copying the text failed")
    }
  })
}

///|
pub impl Host for LiveHost with fn is_editable_focused(self) -> Bool {
  takes_text(self.focus.focus())
}

///|
pub impl Host for LiveHost with fn begin_dictation(self) -> Bool {
  self.dictation_id += 1
  if self.status_menu is Some(menu) {
    menu.recovery.begin(self.dictation_id)
  }
  let front = @AppKit.NSWorkspace::shared_workspace().frontmost_application()
  let focus = self.focus.focus()
  self.dictating = Some(focus.target.any_field())
  self.t3 = front is Some(app) &&
    app.process_identifier() == focus.target.pid &&
    app.bundle_identifier() == Some("com.t3tools.t3code")
  dictation_target(focus, self.t3, fn(pid) {
    let selection = @ax.selection(
      pid~,
      allow_enhanced_ui=false,
      deadline_s=0.08,
    )
    if selection.target is Some(target) {
      target.release()
    }
  })
}

///|
/// Quote the focused app's selection by copying it, for apps that don't report
/// it. ⌘C is sent before this returns, while the app still has the keyboard.
pub fn LiveHost::copy_selection(
  self : LiveHost,
  on_quote : (String) -> Unit,
) -> Unit {
  self.injector.copy_selection(fn(copied) {
    if copied is Text(text, _) {
      on_quote(text)
    }
  })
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
