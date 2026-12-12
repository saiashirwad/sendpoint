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
  let opened = @store.Store::open(
    data_dir=@host.default_data_dir(),
    config_path=@host.legacy_config_path(),
    defaults=@core.Config::default().with_voice_model(@speech.default_model()),
    now=@host.now_ms(),
  )
  let ctrl = @host.AppController::new(opened, host=live)

  let panels = @host.Panels::new(
    app,
    emit=fn(out) { ctrl.handle_ui_out(out) },
    on_meter_tick=fn(level) { ctrl.send(@core.MeterTick(level)) },
  )
  live.set_panels(panels)

  let status_menu = @host.StatusMenu::new(
    on_paste=fn() { ctrl.paste() },
    on_recover=fn(text) { ctrl.perform_effect(@core.CopyText(text)) },
    problems=opened.problems,
    on_event=fn(ev) { ctrl.send(ev) },
    on_dialog=fn(dialog) {
      timers.after(0.0, fn() {
        match dialog {
          EditReplacements =>
            if @host.edit_replacements(ctrl.world.record.config.replacements)
              is Some(replacements) {
              ctrl.send(@core.SetReplacements(replacements))
            }
          ConfirmDeleteHistory =>
            if @host.confirm_delete_history() {
              ctrl.send(@core.DeleteHistory)
            }
        }
      })
    },
    on_quit=fn() { app.terminate() },
  )
  live.set_status_menu(status_menu)

  @sys.sp_on_native_event(fn(ev) {
    match ev {
      Hotkey(action~, down~) =>
        ctrl.on_key(
          action,
          down,
          fn() { @sys.sp_selection_read() },
          fn() { live.copy_selection(fn(q) { ctrl.send(@core.Quoted(q)) }) },
          point=fn() {
            @host.element_at_pointer(
              allow_enhanced_ui=ctrl.world.record.config.browser_enhanced_accessibility,
            )
          },
        )
      KeyProblem(_) => ()
    }
  })
  live.on_speech(fn(event) { ctrl.send(event) })

  @sys.sp_keys_bind(ctrl.world.record.config.keys)
  ignore(
    @hotkeys_macos.watch_modifier(
      key=fn() { ctrl.world.record.config.dictate },
      on_signal=fn(signal) { ctrl.on_dictate(signal) },
    ),
  )

  // Preload the configured voice model into memory at launch ONLY when its
  // weights are already cached on disk; never trigger a network download
  // silently before the user presses Speak.
  if @sys.speech_cache().ready(ctrl.world.record.config.voice_model) {
    ctrl.send(@core.VoiceChanged(@core.Preparing))
    live.prepare_speech(ctrl.world.record.config.voice_model, download=false)
  }

  ignore(
    timers.every(1.0, fn(_t) {
      live.render_status_menu(ctrl.world)
      // Dark Mode can switch while nothing else redraws.
      panels.follow_appearance()
    }),
  )

  if opened.first_run {
    ctrl.send(@core.Capture(selection="", aim=Off))
  } else {
    ctrl.render()
  }
  ctrl.report(opened)
  app.run()
  @speech.Session::shared().close()
}
