///|
/// Production entry point for Sendpoint.app (zero smoke-test code).

///|
fn main {
  let app = @AppKit.ns_app()
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::accessory(),
    ),
  )
  @host.setup_edit_menu(app)

  let timers = @host.Timers::new()
  let live = @host.LiveHost::new(timers)
  let ctrl = @host.AppController::new(
    data_dir=@host.default_data_dir(),
    config_path=@host.default_config_path(),
    host=live,
  )

  let panels = @host.Panels::new(
    app,
    emit=fn(out) { ctrl.handle_ui_out(out) },
    on_meter_tick=fn(level) { ctrl.send(@core.MeterTick(level)) },
  )
  live.set_panels(panels)

  let status_menu = @host.StatusMenu::new(on_event=fn(ev) { ctrl.send(ev) }, on_quit=fn() {
    app.terminate()
  })
  live.set_status_menu(status_menu)

  @sys.sp_on_native_event(fn(ev) {
    match ev {
      Hotkey(action~, down~) =>
        ctrl.on_key(
          action,
          down,
          fn() { @sys.sp_selection_read() },
          fn() {
            @host.copy_selection_fallback(
              0.3,
              fn(q) { ctrl.send(@core.Quoted(q)) },
              timers,
            )
          },
          point=fn() {
            @host.element_at_pointer(
              allow_enhanced_ui=ctrl.world.record.config.browser_enhanced_accessibility,
            )
          },
          frame=fn() { @sys.sp_speech_frame_count() },
        )
      KeyProblem(_) => ()
      VoiceState(state~, pct~, msg~) => {
        let v : @core.Voice = match state {
          0 => Preparing
          1 => Downloading(pct)
          2 => Ready
          _ => Unavailable(msg)
        }
        let label = if v == Ready { "ready" } else { v.label() }
        @sys.sp_eprintln("voice: \{label}")
        ctrl.send(@core.VoiceChanged(v))
        // A take the last run did not finish decodes once voice is ready.
        if v == Ready && ctrl.take_interrupted() is Some((spool, from, cuts)) {
          @sys.sp_recover_take(spool, from, FixedArray::from_array(cuts[:]))
        }
      }
      SpeechFinal(take~, heard~, parts~) =>
        ctrl.send(@core.Final(take~, heard~, parts))
      SpeechPart(take~, index~, heard~, until~, text~) =>
        ctrl.send(@core.PartFinal(take~, index~, heard~, until~, text))
      TakeRecovered(ok~, heard~, parts~) =>
        ctrl.on_take_recovered(ok~, heard~, parts)
      SpeechFailed(take~, reason~, msg~) => {
        let failure : @core.VoiceFailure = if reason == 1 {
          MicUnavailable
        } else {
          ModelNotLoaded
        }
        @sys.sp_eprintln("voice: \{failure.message()} \{msg}")
        ctrl.send(@core.VoiceFailed(take~, failure))
      }
    }
  })

  let is_first_run = ctrl.load_config_once(
    default_voice_model=@core.VoiceModel::parse(@sys.sp_default_voice_model()),
  )
  @sys.sp_keys_bind(ctrl.world.record.config.keys)
  ctrl.find_interrupted_take()
  @sys.sp_spool_set_path(@host.take_spool_path(ctrl.data_dir))
  @host.watch_dictate_key(key=fn() { ctrl.world.record.config.dictate }, on_signal=fn(
    signal,
    at_ms,
  ) {
    ctrl.on_dictate(
      signal,
      read_sel=fn() { @sys.sp_selection_read() },
      ts_ms=at_ms,
    )
  })

  // Preload the configured voice model into memory at launch ONLY when its
  // weights are already cached on disk; never trigger a network download
  // silently before the user presses Speak.
  if @sys.sp_speech_model_cached(ctrl.world.record.config.voice_model.id()) {
    ctrl.send(@core.VoiceChanged(@core.Preparing))
    @sys.sp_speech_load_model(ctrl.world.record.config.voice_model.id())
  }

  ignore(
    timers.every(1.0, fn(_t) {
      live.render_status_menu(ctrl.world)
      // Dark Mode can switch while nothing else redraws.
      panels.follow_appearance()
    }),
  )

  if is_first_run {
    ctrl.send(@core.Capture(selection="", aim=Off))
  } else {
    ctrl.render()
  }
  app.run()
}
