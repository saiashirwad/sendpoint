///|
/// Sendpoint application controller generic over `Host`.

///|
/// The take being spoken, as its history row needs it.
priv struct TakeClock {
  started_at : Int64
  mut stopped_at : Int64?
  app : String
}

///|
pub struct AppController[H] {
  mut world : @core.World
  priv store : @store.Store
  priv mut clock : TakeClock
  priv mut history_epoch : Int32
  /// The dictate key went down during a note session.
  priv mut ending_session : Bool
  /// History that could not be written yet, oldest first.
  priv unwritten : Array[() -> Unit raise @store.StoreError]
  host : H
}

///|
pub fn now_ms() -> Int64 {
  (@Foundation.NSDate::new().time_interval_since1970() * 1000.0).to_int64()
}

///|
pub fn[H] AppController::new(
  opened : @store.Opened,
  host~ : H,
) -> AppController[H] {
  let world : @core.World = {
    ..@core.World::default(),
    record: opened.record,
    next_note: opened.next_note,
  }
  let clock = { started_at: 0L, stopped_at: None, app: "", }
  {
    world,
    store: opened.store,
    clock,
    history_epoch: 0,
    ending_session: false,
    unwritten: [],
    host,
  }
}

///|
/// Say what went wrong opening the database or importing the old files: the
/// details on stderr, one line as a notice (the menu bar keeps them all).
pub fn[H : Host] AppController::report(
  self : AppController[H],
  opened : @store.Opened,
) -> Unit {
  for problem in opened.problems {
    @sys.sp_eprintln("storage: \{problem.detail}")
  }
  if opened.failure is Some(failure) {
    @sys.sp_eprintln("storage: \{failure}; nothing is saved this run")
    self.send(@core.StorageChanged(Some("\{failure}")))
    self.send(@core.ShowNotice("Nothing is being saved: \{failure}"))
  } else if opened.problems is [first, .. rest] {
    let more = if rest.is_empty() { "" } else { " (+\{rest.length()})" }
    self.send(@core.ShowNotice(first.notice + more))
  }
}

///|
/// Do one write and say whether it worked. A failure is never silent: it is
/// on stderr, in a notice, and in the menu bar until a write succeeds. What
/// was not written stays in the world, so the next success writes it too.
fn[H : Host] AppController::storing(
  self : AppController[H],
  write : () -> Unit raise @store.StoreError,
) -> Bool {
  try {
    write()
    if self.world.storage_problem is Some(_) {
      self.store.save_config(self.world.record.config)
      self.store.save_notes(self.world.persisted_stacks(), now=now_ms())
      self.write_history()
    }
  } catch {
    err => {
      // A database that never opened has already said why.
      let reason = match (err, self.world.storage_problem) {
        (NotOpen, Some(reason)) => reason
        _ => "\{err}"
      }
      @sys.sp_eprintln("storage: write failed: \{reason}")
      self.send(@core.StorageChanged(Some(reason)))
      // The paste toast holds the way back (⌘Z); leave it up.
      if !(self.world.mode is PasteToast(..)) {
        self.send(@core.ShowNotice("Not saved: \{reason}"))
      }
      false
    }
  } noraise {
    _ => {
      if self.world.storage_problem is Some(_) {
        self.send(@core.StorageChanged(None))
      }
      true
    }
  }
}

///|
/// Keep something in the history. What cannot be written waits, in order, for
/// the next write that works.
fn[H : Host] AppController::log(
  self : AppController[H],
  write : () -> Unit raise @store.StoreError,
) -> Unit {
  self.unwritten.push(write)
  ignore(self.storing(() => self.write_history()))
}

///|
fn[H] AppController::write_history(
  self : AppController[H],
) -> Unit raise @store.StoreError {
  while self.unwritten is [write, ..] {
    write()
    ignore(self.unwritten.remove(0))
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
    MicStart(take~) => {
      let app = if self.world.record.config.keep_history {
        self.host.front_app()
      } else {
        ""
      }
      self.clock = { started_at: now_ms(), stopped_at: None, app, }
      self.host.mic_start(take)
    }
    MicStop(take~, cuts~) => {
      self.clock.stopped_at = Some(now_ms())
      self.host.mic_stop(take, cuts)
    }
    MicCancel => self.host.mic_cancel()
    ReloadVoiceModel(model) => self.host.reload_voice_model(model)
    PasteText(text, paste~) =>
      self.host.paste_text(text, fn(outcome) {
        self.send(
          match outcome {
            NotSent(why, _) => PasteRefused(paste, why)
            Inserted(_, _) | Unverified(_, _) => PasteSent(paste)
          },
        )
      })
    TypeText(text) =>
      self.host.type_text(text, fn(outcome) {
        if outcome is NotSent(why, _) {
          self.send(TypeRefused(text, why))
        }
      })
    CopyText(text) => self.host.copy_text(text)
    Save =>
      ignore(
        self.storing(() => {
          self.store.save_notes(self.world.persisted_stacks(), now=now_ms())
        }),
      )
    SaveConfig =>
      ignore(
        self.storing(() => self.store.save_config(self.world.record.config)),
      )
    LogTake(record) => {
      let { started_at, stopped_at, app, } = self.clock
      let duration_ms = stopped_at.unwrap_or(now_ms()) - started_at
      self.log(() => {
        self.store.log_take(record, started_at~, duration_ms~, app~)
      })
    }
    LogNotes(event, ids) => {
      let app = self.host.front_app()
      let now = now_ms()
      self.log(() => self.store.log_notes(event, ids, app~, now~))
    }
    DeleteHistory =>
      if self.storing(() => self.store.delete_history()) {
        self.send(@core.ShowNotice("History deleted"))
      }
    BindKeys => {
      self.host.bind_keys(self.world.record.config.keys)
      self.render()
    }
    ExpirePreview(n) =>
      self.host.schedule(1.8, fn() { self.send(@core.PreviewElapsed(n)) })
    ExpireToast(n) =>
      self.host.schedule(4.0, fn() { self.send(@core.ToastElapsed(n)) })
  }
}

///|
pub fn[H : Host] AppController::send(
  self : AppController[H],
  event : @core.Event,
) -> Unit {
  let (next_w, effects) = @core.step(self.world, event)
  if event is DeleteHistory ||
    (
      !next_w.record.config.keep_history &&
      self.world.record.config.keep_history
    ) {
    self.history_epoch += 1
    self.unwritten.clear()
  }
  self.world = next_w
  self.render()
  // A refusal redirects dictation to the clipboard. Record its actual
  // destination only after delivery, using the clock for this take.
  if effects is [TypeText(text), LogTake(record)] {
    let epoch = self.history_epoch
    let { started_at, stopped_at, app, } = self.clock
    let duration_ms = stopped_at.unwrap_or(now_ms()) - started_at
    self.host.type_text(text, fn(outcome) {
      let delivered = match outcome {
        NotSent(why, _) => {
          self.send(TypeRefused(text, why))
          { ..record, outcome: Copied, }
        }
        _ => record
      }
      if self.history_epoch == epoch && self.world.record.config.keep_history {
        self.log(() => {
          self.store.log_take(delivered, started_at~, duration_ms~, app~)
        })
      }
    })
  } else {
    for eff in effects {
      self.perform_effect(eff)
    }
  }
  self.host.mic_warm(self.world.wants_warm_mic())
}

///|
pub fn[H : Host] AppController::handle_ui_out(
  self : AppController[H],
  out : @ui.Out,
) -> Unit {
  match out {
    Core(ev) => self.send(ev)
    OpenMicSettings => open_privacy_settings("Microphone")
    // A shortcut in use would run its action instead of being recorded.
    RecordingShortcut(Some(_)) => self.host.bind_keys([])
    RecordingShortcut(None) =>
      self.host.bind_keys(self.world.record.config.keys)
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
  ts_ms~ : Int64 = now_ms(),
) -> Unit {
  // Any resting mode (a preview, notice or paste toast still up) starts a
  // fresh note, about what is selected now.
  let fresh = self.world.mode.is_resting()
  match (action, down) {
    (Note, true) => {
      let sel = if fresh { read_sel() } else { Some("") }
      if sel is None {
        request_fallback()
      }
      self.send(@core.Capture(selection=sel.unwrap_or(""), aim=Off))
    }
    (Speak, true) => {
      let sel = if fresh { read_sel() } else { Some("") }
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
    (PointSpeak, true) =>
      self.send(
        @core.SpeakDown(
          selection="",
          now_ms=ts_ms,
          aim=point_aim(self.world, point),
        ),
      )
    (Speak | PointSpeak, false) => self.send(@core.SpeakUp(now_ms=ts_ms))
    (Paste, true) => self.paste()
    (Clear, true) => self.send(@core.Clear)
    _ => ()
  }
}

///|
/// Paste the active queue into the focused field.
pub fn[H : Host] AppController::paste(self : AppController[H]) -> Unit {
  self.send(@core.Paste(target_editable=self.host.is_editable_focused()))
}

///|
/// What a point shortcut aims at: the element the hit-test found, or
/// `Seeking` (the aim loop keeps looking). `Off` when no fresh note starts.
fn point_aim(
  world : @core.World,
  point : () -> @core.ElementAnchor?,
) -> @core.Aim {
  guard world.mode.is_resting() else { return Off }
  match point() {
    Some(el) => On(el)
    None => Seeking
  }
}

///|
/// The dictate key changed. Whether a text field has focus is asked only when
/// a take can start (it is an Accessibility query of up to 100 ms).
pub fn[H : Host] AppController::on_dictate(
  self : AppController[H],
  signal : @hotkeys.HoldSignal,
  read_sel : () -> String?,
  ts_ms~ : Int64 = now_ms(),
) -> Unit {
  let in_session = @core.mode_in_session(self.world.mode)
  match signal {
    // A session ends when the key comes up: until then this may be a shortcut.
    Press if in_session => self.ending_session = true
    Press => {
      let editable = self.world.mode.is_resting() &&
        self.world.voice == Ready &&
        self.host.begin_dictation()
      self.send(@core.DictateDown(now_ms=ts_ms, target_editable=editable))
    }
    Release if self.ending_session => {
      self.ending_session = false
      if in_session {
        self.send(
          @core.DictateDown(
            now_ms=ts_ms,
            target_editable=self.host.is_editable_focused(),
          ),
        )
      }
    }
    Release => {
      self.send(@core.DictateUp(now_ms=ts_ms))
      // It was a tap, so what is selected is what the first note is about.
      if !in_session &&
        @core.mode_in_session(self.world.mode) &&
        read_sel() is Some(text) &&
        !text.is_empty() {
        self.send(@core.Quoted(text))
      }
    }
    Abort => {
      self.ending_session = false
      self.send(@core.DictateAbort)
    }
  }
}
