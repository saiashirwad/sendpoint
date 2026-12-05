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

  let subs : Array[@Objc2Runtime.Subscription] = []
  subs.push(
    @Foundation.NSNotificationCenter::default_center().on_notification(
      "SendpointBridgeEventsReady",
      fn(_note) {
        for ev in @sys.sp_drain_events() {
          match ev {
            Hotkey(action~, down~) =>
              ctrl.on_key(action, down, fn() { @sys.sp_selection_read() }, fn() {
                @host.copy_selection_fallback(
                  0.3,
                  fn(q) { ctrl.send(@core.Quoted(q)) },
                  timers,
                )
              })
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
            }
            SpeechFinal(take~, text~) => ctrl.send(@core.Final(take~, text))
            AnnotateDone(path) =>
              ctrl.send(@core.AnnotateFinish(image_path=path))
            AnnotateCancel => ctrl.send(@core.Cancel)
            AnnotateError(msg) => ctrl.send(@core.AnnotateError(msg))
          }
        }
      },
    ),
  )

  @sys.sp_keys_install()
  let is_first_run = ctrl.load_config_once(
    default_voice_model=@sys.sp_default_voice_model(),
  )
  @sys.sp_keys_bind(ctrl.world.config.keys)

  // Preload the configured voice model into memory at launch ONLY when its
  // weights are already cached on disk; never trigger a network download
  // silently before the user presses Speak.
  if @sys.sp_speech_model_cached(ctrl.world.config.voice_model) {
    ctrl.send(@core.VoiceChanged(@core.Preparing))
    @sys.sp_speech_load_model(ctrl.world.config.voice_model)
  }

  ignore(timers.every(1.0, fn(_t) { live.render_status_menu(ctrl.world) }))

  if is_first_run {
    ctrl.send(@core.Capture(selection=""))
  } else {
    ctrl.render()
  }
  app.run()
  ignore(subs)
}
