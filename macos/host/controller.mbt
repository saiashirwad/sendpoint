///|
/// Sendpoint application controller generic over `Host`.

///|
pub struct AppController[H] {
  mut world : @core.World
  data_dir : String
  config_path : String
  stack_files : FixedArray[String]
  host : H
}

///|
pub fn now_ms() -> Int64 {
  (@Foundation.NSDate::new().time_interval_since1970() * 1000.0).to_int64()
}

///|
pub fn stack_path(data_dir : String, id : @core.StackId) -> String {
  "\{data_dir}/stack-\{id.index() + 1}.md"
}

///|
pub fn[H] AppController::stack_path_in(
  self : AppController[H],
  id : @core.StackId,
) -> String {
  stack_path(self.data_dir, id)
}

///|
pub fn load_world_from_disk(
  data_dir : String,
) -> (@core.World, FixedArray[String]) {
  let stack_files = FixedArray::make(@core.stack_count, "")
  let mut world = @core.World::default()
  for id in @core.StackId::all() {
    let path = stack_path(data_dir, id)
    if read_text_file(path) is Some(text) {
      stack_files[id.index()] = text
      let (prompt, notes) = @core.parse_stack_document_full(text)
      world = world.with_stack(id, fn(s) { { ..s, prompt, notes, } })
    }
  }
  (world, stack_files)
}

///|
pub fn[H] AppController::new(
  data_dir~ : String,
  config_path~ : String,
  host~ : H,
) -> AppController[H] {
  let (world, stack_files) = load_world_from_disk(data_dir)
  { world, data_dir, config_path, stack_files, host, }
}

///|
pub fn[H : Host] AppController::load_config_once(
  self : AppController[H],
) -> Bool {
  match read_text_file(self.config_path) {
    None => {
      write_text_atomic(
        self.config_path,
        @core.format_config(self.world.config),
      ) catch {
        err => @sys.sp_eprintln("config write failed: \{err}")
      }
      true
    }
    Some(text) => {
      let (cfg, warnings) = @core.parse_config(text)
      for w in warnings {
        @sys.sp_eprintln("config.toml:\{w.line}: \{w.message}")
      }
      if cfg != self.world.config {
        self.send(@core.Configure(cfg))
      }
      false
    }
  }
}

///|
pub fn[H] AppController::save_config(self : AppController[H]) -> Unit {
  write_text_atomic(self.config_path, @core.format_config(self.world.config)) catch {
    err => @sys.sp_eprintln("config save failed: \{err}")
  }
}

///|
/// Persist any dirty stacks to disk. Only marks a stack as saved after
/// `write_text_atomic` succeeds, preventing lost edits on I/O errors.
pub fn[H] AppController::save_stacks(self : AppController[H]) -> Unit {
  for id in @core.StackId::all() {
    let idx = id.index()
    let stack = self.world.stack(id)
    let path = self.stack_path_in(id)
    let doc = @core.stack_document(
      name=stack.name,
      notes=stack.notes,
      prompt=stack.prompt,
    )
    if doc != self.stack_files[idx] {
      try write_text_atomic(path, doc) catch {
        err => @sys.sp_eprintln("stack save failed (\{path}): \{err}")
      } noraise {
        _ => self.stack_files[idx] = doc
      }
    }
  }
}

///|
pub fn[H : Host] AppController::poll_stacks(self : AppController[H]) -> Unit {
  for id in @core.StackId::all() {
    let idx = id.index()
    let path = self.stack_path_in(id)
    if read_text_file(path) is Some(disk) && disk != self.stack_files[idx] {
      self.stack_files[idx] = disk
      let (prompt, notes) = @core.parse_stack_document_full(disk)
      self.send(@core.EditedPrompt(stack=id, prompt))
      self.send(@core.Edited(stack=id, notes))
    }
  }
}

///|
pub fn[H : Host] AppController::render(self : AppController[H]) -> Unit {
  self.host.render(self.world)
}

///|
pub fn[H : Host] AppController::perform_effect(
  self : AppController[H],
  effect : @core.Effect,
) -> Unit {
  match effect {
    MicStart(take~) => self.host.mic_start(take)
    MicStop(take~, quote~) => self.host.mic_stop(take, quote)
    MicCancel => self.host.mic_cancel()
    AnnotateBegin => self.host.annotate_begin()
    AnnotateKeyEvent(down~) => self.host.annotate_key(down)
    AnnotateEnd => self.host.annotate_end()
    ReloadVoiceModel(model) => self.host.reload_voice_model(model)
    PasteText(text) => self.host.paste_text(text)
    Save => self.save_stacks()
    SaveConfig => self.save_config()
    OpenStack(id) => {
      self.save_stacks()
      self.host.open_file(self.stack_path_in(id))
    }
    BindKeys => {
      self.host.bind_keys(self.world.config.keys)
      self.render()
    }
    ExpirePreview(n) =>
      self.host.schedule_preview_expiry(n, fn() {
        self.send(@core.PreviewElapsed(n))
      })
    ExpireToast(n) =>
      self.host.schedule_toast_expiry(n, fn() {
        self.send(@core.ToastElapsed(n))
      })
  }
}

///|
pub fn[H : Host] AppController::send(
  self : AppController[H],
  event : @core.Event,
) -> Unit {
  let (next_w, effects) = @core.step(self.world, event)
  self.world = next_w
  self.render()
  for eff in effects {
    self.perform_effect(eff)
  }
}

///|
pub fn[H : Host] AppController::handle_ui_out(
  self : AppController[H],
  out : @ui.Out,
) -> Unit {
  match out {
    Core(ev) => self.send(ev)
    ToggleVoice =>
      match self.world.mode {
        Recording(_, ..) => self.send(@core.SpeakStopNow)
        _ => self.send(@core.SpeakDown(selection="", now_ms=now_ms()))
      }
    OpenMicSettings => open_microphone_settings()
    OpenFile(path) => self.host.open_file(path)
    RecordingShortcut(_) | DrawerOptionsChanged(_) => ()
  }
}

///|
pub fn[H : Host] AppController::on_key(
  self : AppController[H],
  action_idx : Int32,
  down : Bool,
  read_sel : () -> String?,
  request_fallback : () -> Unit,
  ts_ms~ : Int64 = now_ms(),
) -> Unit {
  let actions = @core.Action::all()
  guard action_idx >= 0 && action_idx < actions.length() else { return }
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
    (Annotate, down) => self.send(@core.AnnotateKey(down~))
    (Clear, true) => self.send(@core.Clear)
    _ => ()
  }
}
