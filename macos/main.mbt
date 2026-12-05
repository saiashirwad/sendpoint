///|
pub struct AppController {
  mut world : @core.World
  data_dir : String
  config_path : String
  stack_files : Array[String]
  mut panels : Panels?
  mut status_menu : StatusMenu?
  timers : Array[@Foundation.NSTimer]
  subs : Array[@Objc2Runtime.Subscription]
  mut custom_effect_handler : ((AppController, @core.Effect) -> Bool)?
  mut custom_render_handler : ((AppController) -> Unit)?
}

///|
pub fn now_ms() -> Int64 {
  (@Foundation.NSDate::new().time_interval_since1970() * 1000.0).to_int64()
}

///|
pub fn stack_path(data_dir : String, i : Int) -> String {
  data_dir + "/stack-" + (i + 1).to_string() + ".md"
}

///|
pub fn AppController::stack_path_in(self : AppController, i : Int) -> String {
  stack_path(self.data_dir, i)
}

///|
pub fn load_world_from_disk(data_dir : String) -> (@core.World, Array[String]) {
  let stack_files : Array[String] = []
  let stacks : Array[Array[@core.Note]] = []
  let prompts : Array[String] = []
  for i = 0; i < @core.stack_count; i = i + 1 {
    let path = stack_path(data_dir, i)
    match sp_read_text_file(path) {
      Some(text) => {
        stack_files.push(text)
        let (prompt, notes) = @core.parse_stack_document_full(text)
        prompts.push(prompt)
        stacks.push(notes)
      }
      None => {
        stack_files.push("")
        prompts.push("")
        stacks.push([])
      }
    }
  }
  (@core.World::new(stacks~, prompts~), stack_files)
}

///|
pub fn AppController::load_config_once(self : AppController) -> Unit {
  match sp_read_text_file(self.config_path) {
    None =>
      ignore(
        sp_write_text_atomic(self.config_path, @core.format_config(self.world.config)),
      )
    Some(text) => {
      let cfg = @core.parse_config(text)
      if cfg != self.world.config {
        self.send(@core.Configure(cfg))
      }
    }
  }
}

///|
pub fn AppController::save_config(self : AppController) -> Unit {
  ignore(
    sp_write_text_atomic(self.config_path, @core.format_config(self.world.config)),
  )
}

///|
pub fn AppController::save_stacks(self : AppController) -> Unit {
  for i = 0; i < @core.stack_count; i = i + 1 {
    let path = self.stack_path_in(i)
    let name = self.world.config.names[i]
    let prompt = if i < self.world.prompts.length() { self.world.prompts[i] } else { "" }
    let doc = @core.stack_document(name~, notes=self.world.stacks[i], prompt~)
    if doc != self.stack_files[i] {
      ignore(sp_write_text_atomic(path, doc))
      self.stack_files[i] = doc
    }
  }
}

///|
pub fn AppController::poll_stacks(self : AppController) -> Unit {
  for i = 0; i < @core.stack_count; i = i + 1 {
    let path = self.stack_path_in(i)
    match sp_read_text_file(path) {
      Some(disk) =>
        if disk != self.stack_files[i] {
          self.stack_files[i] = disk
          let (prompt, notes) = @core.parse_stack_document_full(disk)
          self.send(@core.EditedPrompt(stack=i, prompt))
          self.send(@core.Edited(stack=i, notes))
        }
      None => ()
    }
  }
}

///|
pub fn AppController::render(self : AppController) -> Unit {
  match self.custom_render_handler {
    Some(handler) => {
      handler(self)
      return
    }
    None => ()
  }
  match self.panels {
    Some(p) => p.render(self.world)
    None => ()
  }
  match self.status_menu {
    Some(sm) => sm.render(self.world)
    None => ()
  }
}

///|
pub fn AppController::perform_effect(
  self : AppController,
  effect : @core.Effect,
) -> Unit {
  match self.custom_effect_handler {
    Some(handler) =>
      if handler(self, effect) {
        return
      }
    None => ()
  }
  match effect {
    MicStart(take~) => sp_speech_start(take)
    MicStop(take~, quote~) => sp_speech_stop(take, quote)
    MicCancel => sp_speech_cancel()
    ReloadVoiceModel(model) => sp_speech_load_model(model)
    PasteText(text) => sp_selection_paste(text, self.timers)
    Save => self.save_stacks()
    SaveConfig => self.save_config()
    OpenStack(idx) => {
      self.save_stacks()
      sp_open_in_editor(self.stack_path_in(idx))
    }
    BindKeys => {
      sp_keys_bind(self.world.config.keys)
      self.render()
    }
    ExpirePreview(n) => {
      let timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
        1.2,
        false,
        block=fn(_t) { self.send(@core.PreviewElapsed(n)) },
      )
      @Foundation.NSRunLoop::main_run_loop().add_timer(
        timer,
        for_mode="kCFRunLoopCommonModes",
      )
      self.timers.push(timer)
    }
    ExpireToast(n) => {
      let timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
        4.0,
        false,
        block=fn(_t) { self.send(@core.ToastElapsed(n)) },
      )
      @Foundation.NSRunLoop::main_run_loop().add_timer(
        timer,
        for_mode="kCFRunLoopCommonModes",
      )
      self.timers.push(timer)
    }
  }
}

///|
pub fn AppController::send(self : AppController, event : @core.Event) -> Unit {
  let (next_w, effects) = @core.step(self.world, event)
  self.world = next_w
  self.render()
  for eff in effects {
    self.perform_effect(eff)
  }
}

///|
pub fn AppController::on_key(
  self : AppController,
  action_idx : Int,
  down : Bool,
  read_sel : () -> String?,
  request_fallback : () -> Unit,
  ts_ms~ : Int64 = now_ms(),
) -> Unit {
  let actions = @core.Action::all()
  if action_idx < 0 || action_idx >= actions.length() {
    return
  }
  let action = actions[action_idx]
  let idle = self.world.mode == Idle
  match (action, down) {
    (Note, true) => {
      let sel = if idle { read_sel() } else { Some("") }
      if sel is None {
        request_fallback()
      }
      self.send(@core.Capture(selection=sel.unwrap_or("")))
    }
    (Speak, true) => {
      let sel = if idle { read_sel() } else { Some("") }
      if sel is None {
        request_fallback()
      }
      self.send(@core.SpeakDown(selection=sel.unwrap_or(""), now_ms=ts_ms))
    }
    (Speak, false) => self.send(@core.SpeakUp(now_ms=ts_ms))
    (Paste, true) => self.send(@core.Paste)
    _ => ()
  }
}

///|
fn setup_edit_menu(app : @AppKit.NSApplication) -> Unit {
  let menu_bar = @AppKit.NSMenu::new()

  let app_item = @AppKit.NSMenuItem::alloc().init_with_title(
    "",
    action=None,
    key_equivalent="",
  )
  let app_menu = @AppKit.NSMenu::new_with_title("Sendpoint")
  ignore(
    app_menu.add_item_with_title(
      "Quit Sendpoint",
      action=Some(@Objc2Runtime.sel_register(b"terminate:")),
      key_equivalent="q",
    ),
  )
  app_item.set_submenu(Some(app_menu))
  menu_bar.add_item(app_item)

  let edit_item = @AppKit.NSMenuItem::alloc().init_with_title(
    "Edit",
    action=None,
    key_equivalent="",
  )
  let edit_menu = @AppKit.NSMenu::new_with_title("Edit")
  ignore(
    edit_menu.add_item_with_title(
      "Undo",
      action=Some(@Objc2Runtime.sel_register(b"undo:")),
      key_equivalent="z",
    ),
  )
  ignore(
    edit_menu.add_item_with_title(
      "Cut",
      action=Some(@Objc2Runtime.sel_register(b"cut:")),
      key_equivalent="x",
    ),
  )
  ignore(
    edit_menu.add_item_with_title(
      "Copy",
      action=Some(@Objc2Runtime.sel_register(b"copy:")),
      key_equivalent="c",
    ),
  )
  ignore(
    edit_menu.add_item_with_title(
      "Paste",
      action=Some(@Objc2Runtime.sel_register(b"paste:")),
      key_equivalent="v",
    ),
  )
  ignore(
    edit_menu.add_item_with_title(
      "Select All",
      action=Some(@Objc2Runtime.sel_register(b"selectAll:")),
      key_equivalent="a",
    ),
  )
  edit_item.set_submenu(Some(edit_menu))
  menu_bar.add_item(edit_item)

  app.set_main_menu(Some(menu_bar))
}

///|
fn main {
  let args = @env.args()
  for arg in args {
    if arg == "--bridge-check" {
      if sp_bridge_check() {
        println("Bridge check: passed")
        sp_exit(0)
      } else {
        sp_eprintln("ASR check failed")
        sp_exit(1)
      }
      return
    }
    if arg.has_prefix("--integration-smoke") {
      run_integration_smoke(args)
      return
    }
    if arg == "--ui-smoke" {
      run_ui_smoke(@AppKit.ns_app(), args)
      return
    }
  }

  let app = @AppKit.ns_app()
  ignore(app.set_activation_policy(@AppKit.NSApplicationActivationPolicy::accessory()))
  setup_edit_menu(app)

  let data_dir = sp_default_data_dir()
  let config_path = sp_default_config_path()
  let (world, stack_files) = load_world_from_disk(data_dir)

  let ctrl : AppController = {
    world,
    data_dir,
    config_path,
    stack_files,
    panels: None,
    status_menu: None,
    timers: [],
    subs: [],
    custom_effect_handler: None,
    custom_render_handler: None,
  }

  let panels = Panels::new(
    app,
    on_edit=fn(text) { ctrl.send(@core.Edit(text)) },
    on_commit=fn() { ctrl.send(@core.Commit) },
    on_cancel=fn() { ctrl.send(@core.Cancel) },
    on_select_stack=fn(idx) { ctrl.send(@core.Select(idx)) },
    on_detach_excerpt=fn() { ctrl.send(@core.DetachExcerpt) },
    on_reattach_excerpt=fn() { ctrl.send(@core.ReattachExcerpt) },
    on_toggle_voice=fn() {
      match ctrl.world.mode {
        Recording(_, ..) => ctrl.send(@core.SpeakStopNow)
        _ => ctrl.send(@core.SpeakDown(selection="", now_ms=now_ms()))
      }
    },
    on_toggle_drawer=fn() { ctrl.send(@core.ToggleDrawer) },
    on_toggle_settings=fn() { ctrl.send(@core.ToggleSettings) },
    on_rename_stack=fn(name) { ctrl.send(@core.RenameStack(name)) },
    on_set_prompt=fn(prompt) { ctrl.send(@core.SetStackPrompt(prompt)) },
    on_edit_note=fn(idx, body) { ctrl.send(@core.EditNote(index=idx, body~)) },
    on_delete_note=fn(idx) { ctrl.send(@core.DeleteNote(index=idx)) },
    on_edit_voice_preview=fn() { ctrl.send(@core.EditVoicePreview) },
    on_undo_paste=fn() { ctrl.send(@core.UndoPaste) },
    on_set_shortcut=fn(act, sc) { ctrl.send(@core.SetShortcut(act, sc)) },
    on_set_voice_model=fn(model) { ctrl.send(@core.SetVoiceModel(model)) },
  )
  ctrl.panels = Some(panels)

  let status_menu = StatusMenu::new(
    on_select=fn(idx) { ctrl.send(@core.Select(idx)) },
    on_open=fn() { ctrl.send(@core.Open) },
    on_paste=fn() { ctrl.send(@core.Paste) },
    on_undo_paste=fn() { ctrl.send(@core.UndoPaste) },
    on_open_settings=fn() { ctrl.send(@core.ToggleSettings) },
    on_quit=fn() { app.terminate() },
  )
  ctrl.status_menu = Some(status_menu)

  let sub = @Foundation.NSNotificationCenter::default_center().on_notification(
    "SendpointBridgeEventsReady",
    fn(_note) {
      let events = sp_drain_events()
      for ev in events {
        match ev {
          Hotkey(action~, down~) =>
            ctrl.on_key(
              action,
              down,
              fn() { sp_selection_read() },
              fn() {
                copy_selection_fallback(
                  0.3,
                  fn(q) { ctrl.send(@core.Quoted(q)) },
                  ctrl.timers,
                )
              },
            )
          KeyProblem(_) => ()
          VoiceState(state~, pct~, msg~) => {
            let v = match state {
              0 => @core.Preparing
              1 => @core.Downloading(pct)
              2 => @core.Ready
              _ => @core.Unavailable(msg)
            }
            sp_eprintln("voice: " + (if v == @core.Ready { "ready" } else { v.label() }))
            ctrl.send(@core.VoiceChanged(v))
          }
          SpeechFinal(take~, text~) => ctrl.send(@core.Final(take~, text))
        }
      }
    },
  )
  ctrl.subs.push(sub)

  sp_keys_install()
  ctrl.load_config_once()
  sp_keys_bind(ctrl.world.config.keys)
  sp_speech_load_model(ctrl.world.config.voice_model)

  let poll_timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
    1.0,
    true,
    block=fn(_t) {
      ctrl.poll_stacks()
      match ctrl.status_menu {
        Some(sm) => sm.render(ctrl.world)
        None => ()
      }
    },
  )
  @Foundation.NSRunLoop::main_run_loop().add_timer(
    poll_timer,
    for_mode="kCFRunLoopCommonModes",
  )
  ctrl.timers.push(poll_timer)

  ignore(sp_ax_trusted(true))
  ctrl.render()
  app.run()
}
