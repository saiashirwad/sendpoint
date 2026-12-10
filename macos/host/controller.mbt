///|
/// Sendpoint application controller generic over `Host`.

///|
pub struct AppController[H] {
  mut world : @core.World
  data_dir : String
  config_path : String
  /// What each stack file held when we last read or wrote it. `None`: the
  /// file could not be read as a stack nor moved aside, so it is never saved
  /// over.
  stack_files : FixedArray[String?]
  /// What config.toml held when we last read or wrote it (`None`: no file).
  /// A save finding anything else on disk leaves the file alone.
  mut config_text : String?
  /// What `take.json` holds for the running take (`None`: no file).
  mut take_doc : String?
  /// A take the last run did not finish, waiting to be decoded.
  mut interrupted : Array[@core.PendingPart]
  /// Its audio is being decoded now.
  mut recovering : Bool
  /// A take ran since its spooled audio was last deleted.
  mut spooling : Bool
  host : H
}

///|
pub fn now_ms() -> Int64 {
  (@Foundation.NSDate::new().time_interval_since1970() * 1000.0).to_int64()
}

///|
pub fn stack_path(data_dir : String, id : @core.StackId) -> String {
  "\{data_dir}/stack-\{id.index() + 1}.json"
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
) -> (@core.World, FixedArray[String?]) {
  let stack_files = FixedArray::make(@core.stack_count, Some(""))
  let mut world = @core.World::default()
  for id in @core.StackId::all() {
    let path = stack_path(data_dir, id)
    if read_text_file(path) is Some(text) {
      stack_files[id.index()] = Some(text)
      match @core.parse_stack_json(text) {
        Ok(notes) => world = world.with_stack(id, fn(_) { { notes, } })
        Err(warning) => {
          // The slot starts empty and the next save would overwrite the file:
          // move it aside byte for byte first (never over an existing file).
          let bad = "\{path}.bad-\{now_ms() / 1000L}"
          try move_file(path, bad) catch {
            err => {
              // Leave it untouched and never save over it.
              stack_files[id.index()] = None
              @sys.sp_eprintln(
                "\{path}: \{warning}; could not move it to \{bad} (\{err}); leaving it alone and not saving this stack",
              )
            }
          } noraise {
            _ => {
              stack_files[id.index()] = Some("")
              @sys.sp_eprintln(
                "\{path}: \{warning}; moved to \{bad}, starting empty",
              )
            }
          }
        }
      }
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
  {
    world,
    data_dir,
    config_path,
    stack_files,
    config_text: None,
    take_doc: None,
    interrupted: [],
    recovering: false,
    spooling: false,
    host,
  }
}

///|
pub fn[H : Host] AppController::load_config_once(
  self : AppController[H],
  default_voice_model~ : @core.VoiceModel? = None,
) -> Bool {
  match read_text_file(self.config_path) {
    None => {
      if default_voice_model is Some(model) {
        let cfg = self.world.record.config.with_voice_model(model)
        if cfg != self.world.record.config {
          self.send(@core.Configure(cfg))
        }
      }
      let text = @core.format_config(self.world.record.config)
      try write_text_atomic(self.config_path, text) catch {
        err => @sys.sp_eprintln("config write failed: \{err}")
      } noraise {
        _ => self.config_text = Some(text)
      }
      true
    }
    Some(text) => {
      self.config_text = Some(text)
      let (cfg, warnings) = @core.parse_config(text)
      for w in warnings {
        @sys.sp_eprintln("config.toml:\{w.line}: \{w.message}")
      }
      if cfg != self.world.record.config {
        self.send(@core.Configure(cfg))
      }
      false
    }
  }
}

///|
/// Write the settings to config.toml, unless the file no longer holds what we
/// read or wrote (edited by hand, or by another copy): then it is left alone
/// and a notice asks for a restart.
pub fn[H : Host] AppController::save_config(self : AppController[H]) -> Unit {
  if read_text_file(self.config_path) != self.config_text {
    let message = "config.toml changed on disk; restart to load it"
    @sys.sp_eprintln("config save skipped: \{message}")
    self.send(@core.ShowNotice(message))
    return
  }
  let text = @core.format_config(self.world.record.config)
  try write_text_atomic(self.config_path, text) catch {
    err => @sys.sp_eprintln("config save failed: \{err}")
  } noraise {
    _ => self.config_text = Some(text)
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
    let doc = @core.stack_json(stack.notes)
    if self.stack_files[idx] is Some(saved) && doc != saved {
      try write_text_atomic(path, doc) catch {
        err => @sys.sp_eprintln("stack save failed (\{path}): \{err}")
      } noraise {
        _ => self.stack_files[idx] = Some(doc)
      }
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
    MicStop(take~, quote~, cuts~) => self.host.mic_stop(take, quote, cuts)
    MicCancel => self.host.mic_cancel()
    ClosePart(take~, index~, frame~) =>
      self.host.mic_close_part(take, index, frame)
    ReloadVoiceModel(model) => self.host.reload_voice_model(model)
    PasteText(text) => self.host.paste_text(text)
    CopyText(text) => self.host.copy_text(text)
    Save => self.save_stacks()
    SaveConfig => self.save_config()
    BindKeys => {
      self.host.bind_keys(self.world.record.config.keys)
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
  self.host.mic_warm(self.world.wants_warm_mic())
  self.sync_take_doc()
}

///|
pub fn[H : Host] AppController::handle_ui_out(
  self : AppController[H],
  out : @ui.Out,
) -> Unit {
  match out {
    Core(ev) => self.send(ev)
    OpenMicSettings => open_microphone_settings()
    RecordingShortcut(_) => ()
  }
}

///|
pub fn[H : Host] AppController::on_key(
  self : AppController[H],
  action : @core.Action,
  down : Bool,
  read_sel : () -> String?,
  request_fallback : () -> Unit,
  point~ : () -> @core.ElementAnchor? = fn() { None },
  frame~ : () -> Int32 = fn() { 0 },
  ts_ms~ : Int64 = now_ms(),
) -> Unit {
  let idle = self.world.mode == Idle
  match (action, down) {
    (Note, true) => {
      let sel = if idle { read_sel() } else { Some("") }
      if sel is None {
        request_fallback()
      }
      self.send(@core.Capture(selection=sel.unwrap_or(""), aim=Off))
    }
    (Speak, true) => {
      let sel = if idle { read_sel() } else { Some("") }
      if sel is None {
        request_fallback()
      }
      self.send(
        @core.SpeakDown(selection=sel.unwrap_or(""), now_ms=ts_ms, aim=Off),
      )
    }
    // The point shortcuts never read the selection, and never fall back to
    // a plain note: the note is about the element under the pointer, or
    // seeks one until it answers. They aim from any resting mode (a preview,
    // notice or paste toast still showing after the last note), since each
    // starts a fresh note there; otherwise they act like Note/Speak on the
    // open note or take.
    (PointNote, true) =>
      self.send(@core.Capture(selection="", aim=point_aim(self.world, point)))
    // During a latched take the point key marks an element instead.
    (PointSpeak, true) if self.world.mode.is_latched_stack_take() => {
      // The part ends where the key went down, so read the frame before the
      // hit-test, which takes a moment.
      let at = frame()
      self.send(@core.PointMark(aim=element_aim(point), frame=at))
    }
    (PointSpeak, true) =>
      self.send(
        @core.SpeakDown(
          selection="",
          now_ms=ts_ms,
          aim=point_aim(self.world, point),
        ),
      )
    (Speak | PointSpeak, false) => self.send(@core.SpeakUp(now_ms=ts_ms))
    (Paste, true) =>
      self.send(@core.Paste(target_editable=self.host.is_editable_focused()))
    (Clear, true) => self.send(@core.Clear)
    _ => ()
  }
}

///|
/// The element the hit-test found, or `Seeking` (the aim loop keeps looking).
fn element_aim(point : () -> @core.ElementAnchor?) -> @core.Aim {
  match point() {
    Some(el) => On(el)
    None => Seeking
  }
}

///|
/// What a point shortcut aims a fresh note at. `Off` when none starts.
fn point_aim(
  world : @core.World,
  point : () -> @core.ElementAnchor?,
) -> @core.Aim {
  guard world.mode.is_resting() else { return Off }
  element_aim(point)
}

///|
/// The talk key changed. The selection and whether a text field has focus are
/// asked only when a take can start (Accessibility queries of up to 100 ms
/// each). The selection is read through Accessibility alone: the pasteboard
/// fallback's `⌘C` would count as a chord and abort the held take.
pub fn[H : Host] AppController::on_dictate(
  self : AppController[H],
  signal : @core.DictateSignal,
  read_sel~ : () -> String?,
  ts_ms~ : Int64 = now_ms(),
) -> Unit {
  match signal {
    Press => {
      let starts = self.world.mode.is_resting() && self.world.voice == Ready
      // A press that ends a note session may paste the queue.
      let ends = self.world.mode.is_latched_stack_take()
      let editable = (starts || ends) && self.host.is_editable_focused()
      let selection = if starts { read_sel().unwrap_or("") } else { "" }
      self.send(
        @core.DictateDown(selection~, now_ms=ts_ms, target_editable=editable),
      )
    }
    Release => self.send(@core.DictateUp(now_ms=ts_ms))
    Abort => self.send(@core.DictateAbort)
  }
}
