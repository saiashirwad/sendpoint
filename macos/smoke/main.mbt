///|
/// Standalone smoke-test and Retina screenshot runner (excluded from prod binary).

///|

///|
#borrow(dir)
extern "C" fn cc_sp_compose_all_screens(dir : Bytes) -> Bool = "mbt_sp_compose_all_screens"

///|
#borrow(baseline_dir, current_dir, out_dir)
extern "C" fn cc_sp_compare_shots(
  baseline_dir : Bytes,
  current_dir : Bytes,
  out_dir : Bytes,
) -> Int32 = "mbt_sp_compare_shots"

///|
struct MockHost {
  mut renders : Int32
  pasted : Array[String]
  copied : Array[String]
  mut editable_focused : Bool
  mut paste_outcome : @input.Outcome
  mut keys : FixedArray[@core.Shortcut?]
  started : Array[Int32]
  stopped_takes : Array[Int32]
  mut cancelled : Bool
  reloaded_models : Array[@core.VoiceModel]
}

///|
fn MockHost::new() -> MockHost {
  {
    renders: 0,
    pasted: [],
    copied: [],
    editable_focused: true,
    paste_outcome: Unverified(Paste, Restored(lost=[])),
    keys: [],
    started: [],
    stopped_takes: [],
    cancelled: false,
    reloaded_models: [],
  }
}

///|
impl @host.Host for MockHost with fn render(self, _world) {
  self.renders += 1
}

///|
impl @host.Host for MockHost with fn mic_start(self, take) {
  self.started.push(take)
}

///|
impl @host.Host for MockHost with fn mic_stop(self, take, _cuts) {
  self.stopped_takes.push(take)
}

///|
impl @host.Host for MockHost with fn mic_cancel(self) {
  self.cancelled = true
}

///|
impl @host.Host for MockHost with fn mic_warm(_self, _want) {
  ()
}

///|
impl @host.Host for MockHost with fn reload_voice_model(self, model) {
  self.reloaded_models.push(model)
}

///|
impl @host.Host for MockHost with fn paste_text(self, text, on_done) {
  self.pasted.push(text)
  on_done(self.paste_outcome)
}

///|
impl @host.Host for MockHost with fn type_text(self, text, on_done) {
  self.pasted.push(text)
  on_done(self.paste_outcome)
}

///|
impl @host.Host for MockHost with fn copy_text(self, text) {
  self.copied.push(text)
}

///|
impl @host.Host for MockHost with fn is_editable_focused(self) -> Bool {
  self.editable_focused
}

///|
impl @host.Host for MockHost with fn begin_dictation(self) -> Bool {
  self.editable_focused
}

///|
impl @host.Host for MockHost with fn front_app(_self) -> String {
  "Safari"
}

///|
impl @host.Host for MockHost with fn bind_keys(self, keys) {
  self.keys = keys
}

///|
fn write_text(path : String, content : String) -> Bool {
  let raw = @utf8.encode(content)
  @Foundation.NSData::data_with_bytes(raw, length=raw.length().to_uint64()).write_to_file(
    path,
    atomically=true,
  )
}

///|
impl @host.Host for MockHost with fn schedule(_self, _s, _f) {
  ()
}

///|
/// Stay out of the Dock and never take focus.
fn be_accessory(app : @AppKit.NSApplication) -> Unit {
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::accessory(),
    ),
  )
}

///|
fn sid(i : Int32) -> @core.StackId {
  @core.StackId::from_int(i).unwrap()
}

///|
fn smoke_require(cond : Bool, root : String, message : String) -> Unit {
  if !cond {
    @host.rm_rf(root)
    @sys.sp_eprintln("Smoke failed: \{message}")
    @sys.sp_exit(1)
  }
}

///|
/// Open the smoke database as a new launch would.
fn smoke_open(root : String) -> @store.Opened {
  @store.Store::open(data_dir="\{root}/notes", defaults=@core.Config::default())
}

///|
/// The queues and settings a new launch would load.
fn stored(root : String) -> @core.Record {
  let opened = smoke_open(root)
  opened.store.close()
  opened.record
}

///|
/// One text column of a query on the smoke database, opened read-only as an
/// agent would while the app has it open.
fn smoke_query(root : String, sql : String) -> Array[String] {
  let out : Array[String] = []
  try {
    let db = @Sqlite3.Database::open_readonly(
      @store.database_path("\{root}/notes"),
    )
    defer db.close()
    let statement = db.prepare(sql)
    defer statement.finalize()
    while statement.step() {
      out.push(statement.column_text(0))
    }
  } catch {
    err => smoke_require(false, root, "query failed: \{err}")
  }
  out
}

///|
fn run_integration_smoke() -> Unit {
  let root = @host.mkdtemp("sendpoint-smoke") catch {
    err => {
      @sys.sp_eprintln("Cannot create smoke directory: \{err}")
      @sys.sp_exit(1)
      return
    }
  }
  let data_dir = "\{root}/notes"
  @host.mkdir_p(data_dir) catch {
    err => {
      smoke_require(false, root, "mkdir_p: \{err}")
      return
    }
  }

  // What an earlier launch left behind.
  let seeded = smoke_open(root)
  let stacks = @core.Stack::default_all()
  stacks[0] = @core.Stack::with_notes([
    @core.Note::new(id=1L, anchor=Passage("Seed quote"), body="Seed body"),
  ])
  try {
    seeded.store.save_notes(stacks, now=1L)
    seeded.store.save_config(seeded.record.config.set(Note, None))
  } catch {
    err => smoke_require(false, root, "seeding: \{err}")
  }
  seeded.store.close()

  let mock = MockHost::new()
  let opened = smoke_open(root)
  let ctrl = @host.AppController::new(opened, host=mock)
  ctrl.report(opened)
  let selection_val : Ref[String?] = { val: Some("Selected passage"), }

  // 1. Launch loads the queues and says nothing when all is well
  smoke_require(
    ctrl.world.stack(sid(0)).notes ==
    [@core.Note::new(id=1L, anchor=Passage("Seed quote"), body="Seed body")] &&
    ctrl.world.mode == Idle &&
    ctrl.world.storage_problem is None,
    root,
    "launch loads the notes",
  )

  // 2. Startup settings
  smoke_require(
    ctrl.world.record.config.key(Note) is None &&
    ctrl.world.record.config.key(Speak) is Some(_) &&
    !ctrl.world.record.config.keep_history,
    root,
    "launch loads the settings, with history off",
  )

  // 3. Typing note persists to disk
  ctrl.on_key(Note, true, fn() { selection_val.val }, fn() { () })
  ctrl.send(@core.Edit("Typed note"))
  ctrl.send(@core.Commit)
  smoke_require(
    stored(root).stacks[0].notes == ctrl.world.stack(sid(0)).notes,
    root,
    "typed note persisted",
  )

  // 3b. Point note (index 4): never reads the selection; the draft is about
  // the element under the pointer, or seeks one until it answers.
  let pointed : @core.ElementAnchor = {
    app: "Finder",
    role: "button",
    label: "Share",
    help: "",
    window: "texoport",
    page: "",
    link: "",
    file: "",
    dom: "",
    frame: { x: 10.0, y: 20.0, w: 60.0, h: 24.0, },
  }
  let sel_reads : Ref[Int32] = { val: 0, }
  let counting_sel = fn() {
    sel_reads.val += 1
    selection_val.val
  }
  ctrl.on_key(PointNote, true, counting_sel, fn() { () }, point=fn() {
    Some(pointed)
  })
  smoke_require(
    sel_reads.val == 0 &&
    ctrl.world.mode is Drafting(d, ..) &&
    d.element() == Some(pointed) &&
    d.quote().is_empty(),
    root,
    "point note anchors the pointed element",
  )
  ctrl.send(@core.Cancel)
  ctrl.on_key(PointNote, true, counting_sel, fn() { () }, point=fn() { None })
  smoke_require(
    sel_reads.val == 0 &&
    ctrl.world.mode is Drafting(d, ..) &&
    d.target is Seeking &&
    d.quote().is_empty(),
    root,
    "point note with nothing under the pointer seeks an element",
  )
  ctrl.send(@core.AimElement(pointed))
  smoke_require(
    ctrl.world.mode is Drafting(d, ..) && d.element() == Some(pointed),
    root,
    "a seeking point note takes the first element that answers",
  )
  ctrl.send(@core.Cancel)
  ctrl.on_key(Note, true, counting_sel, fn() { () }, point=fn() {
    Some(pointed)
  })
  smoke_require(
    sel_reads.val == 1 &&
    ctrl.world.mode is Drafting(d, ..) &&
    !d.pointing() &&
    d.quote() == "Selected passage",
    root,
    "plain note ignores the pointer",
  )
  ctrl.send(@core.Cancel)

  // 4. Unfocused Paste keeps queue intact and copies to clipboard
  mock.editable_focused = false
  let expected_paste = @core.export_markdown(ctrl.world.stack(sid(0)).notes)
  ctrl.on_key(Paste, true, fn() { selection_val.val }, fn() { () })
  smoke_require(
    mock.copied == [expected_paste] &&
    ctrl.world.stack(sid(0)).notes.length() == 2,
    root,
    "unfocused paste copies without clearing queue",
  )
  mock.editable_focused = true

  // 5. Focused Paste shows PasteToast, and UndoPaste restores
  ctrl.on_key(Paste, true, fn() { selection_val.val }, fn() { () })
  smoke_require(
    mock.pasted == [expected_paste] &&
    stored(root).stacks[0].notes.is_empty() &&
    ctrl.world.undo is Some(_),
    root,
    "paste with archive and persisted clear",
  )
  // A note started while the toast is still up is about the new selection.
  ctrl.on_key(Note, true, fn() { Some("Next passage") }, fn() { () })
  smoke_require(
    ctrl.world.mode.draft() is Some(d) && d.quote() == "Next passage",
    root,
    "a note over the paste toast quotes the selection",
  )
  ctrl.send(@core.Cancel)
  ctrl.send(@core.UndoPaste)
  smoke_require(
    ctrl.world.stack(sid(0)).notes.length() == 2 && ctrl.world.undo is None,
    root,
    "undo paste restores queue",
  )

  // A paste that sent nothing brings the notes back by itself
  mock.paste_outcome = NotSent(FocusChanged, Untouched)
  ctrl.on_key(Paste, true, fn() { selection_val.val }, fn() { () })
  smoke_require(
    ctrl.world.stack(sid(0)).notes.length() == 2 &&
    ctrl.world.mode is @core.Notice(_, ..) &&
    stored(root).stacks[0].notes.length() == 2 &&
    mock.copied == [expected_paste, expected_paste],
    root,
    "refused paste keeps the notes",
  )
  mock.paste_outcome = Unverified(Paste, Restored(lost=[]))
  ctrl.send(@core.Clear)
  smoke_require(
    ctrl.world.mode is @core.PasteToast(..) &&
    ctrl.world.stack(sid(0)).notes.is_empty(),
    root,
    "clear enters undoable PasteToast",
  )
  ctrl.send(@core.Cancel)

  // 6. Hybrid voice: hold >= 250ms stops on release and enters VoicePreview
  selection_val.val = None
  ctrl.send(@core.VoiceChanged(@core.Ready))
  let mut speech_fallback = false
  ctrl.on_key(
    Speak,
    true,
    fn() { selection_val.val },
    fn() { speech_fallback = true },
    ts_ms=1000L,
  )
  smoke_require(speech_fallback, root, "fallback requested for SpeakDown")
  ctrl.send(@core.Quoted("Fallback speech quote"))
  let take1 = ctrl.world.take
  smoke_require(mock.started == [take1], root, "mic start effect")
  ctrl.on_key(
    Speak,
    false,
    fn() { selection_val.val },
    fn() { () },
    ts_ms=1350L,
  )
  smoke_require(
    ctrl.world.mode ==
    @core.Transcribing(
      closed=[],
      @core.Draft::new(target=Passage("Fallback speech quote")),
      dest=@core.IntoStack,
    ) &&
    mock.stopped_takes == [take1],
    root,
    "stopping capture keeps the late quote in the draft",
  )
  ctrl.send(@core.Final(take=take1, heard=true, ["Spoken note"]))
  smoke_require(
    stored(root).stacks[0].notes ==
    [
      @core.Note::new(
        id=3L,
        anchor=Passage("Fallback speech quote"),
        body="Spoken note",
      ),
    ],
    root,
    "final speech persisted with quote",
  )
  ctrl.send(@core.EditVoicePreview)
  ctrl.send(@core.Edit("Spoken note fixed"))
  smoke_require(
    stored(root).stacks[0].notes.map(n => n.body) == ["Spoken note fixed"],
    root,
    "a reopened note is stored as typed, so quitting keeps it",
  )
  ctrl.send(@core.Commit)
  smoke_require(
    ctrl.world.stack(sid(0)).notes ==
    [
      @core.Note::new(
        id=3L,
        anchor=Passage("Fallback speech quote"),
        body="Spoken note fixed",
      ),
    ],
    root,
    "EditVoicePreview updates saved note without duplicating",
  )

  // 7. Hybrid voice: tap < 250ms latches until second tap
  selection_val.val = Some("Q2")
  ctrl.on_key(Speak, true, fn() { selection_val.val }, fn() { () }, ts_ms=2000L)
  ctrl.on_key(
    Speak,
    false,
    fn() { selection_val.val },
    fn() { () },
    ts_ms=2100L,
  )
  let take2 = ctrl.world.take
  smoke_require(
    ctrl.world.mode ==
    @core.Recording(
      closed=[],
      @core.Draft::new(target=Passage("Q2")),
      dest=@core.IntoStack,
      latched=true,
      down_ms=2000L,
    ),
    root,
    "short tap latches recording",
  )
  ctrl.on_key(Speak, true, fn() { selection_val.val }, fn() { () }, ts_ms=2800L)
  ctrl.send(@core.Cancel)
  ctrl.send(@core.Final(take=take2, heard=true, ["Cancelled result"]))
  smoke_require(
    mock.cancelled &&
    ctrl.world.stack(sid(0)).notes.length() == 1 &&
    ctrl.world.mode == @core.Idle,
    root,
    "cancelled speech ignored",
  )

  // 7b. Point speak (index 5): held like Speak, re-aimed before the first
  // word, and the kept note is about the last element aimed at.
  let aimed : @core.ElementAnchor = {
    ..pointed,
    label: "Tags",
    frame: { x: 80.0, y: 20.0, w: 50.0, h: 24.0, },
  }
  ctrl.on_key(
    PointSpeak,
    true,
    counting_sel,
    fn() { () },
    point=fn() { Some(pointed) },
    ts_ms=3000L,
  )
  let take3 = ctrl.world.take
  smoke_require(
    sel_reads.val == 1 &&
    ctrl.world.mode is Recording(d, ..) &&
    d.element() == Some(pointed) &&
    !@core.floats_voice_tab(ctrl.world.mode),
    root,
    "point speak records about the pointed element",
  )
  ctrl.send(@core.AimElement(aimed))
  ctrl.on_key(PointSpeak, false, counting_sel, fn() { () }, ts_ms=3600L)
  smoke_require(
    ctrl.world.mode is Transcribing(d, ..) && d.element() == Some(aimed),
    root,
    "point speak re-aims and stops on release",
  )
  ctrl.send(@core.Final(take=take3, heard=true, ["Rename this"]))
  smoke_require(
    stored(root).stacks[0].notes.last() is Some(n) &&
    n.element() == Some(aimed) &&
    n.body == "Rename this",
    root,
    "point speak note persisted with its element",
  )
  ctrl.send(@core.Cancel)

  // 8. Shortcuts are off while one is recorded
  ctrl.handle_ui_out(RecordingShortcut(Some(Note)))
  smoke_require(mock.keys.iter().all(k => k is None), root, "recording unbinds")
  ctrl.handle_ui_out(RecordingShortcut(None))
  smoke_require(
    mock.keys == ctrl.world.record.config.keys,
    root,
    "and binds them again",
  )

  // Native Settings: SetShortcut + SetVoiceModel are stored
  let expected_note_opt : @core.Shortcut? = Some(
    @core.Shortcut::parse("ctrl+cmd+n"),
  ) catch {
    _ => None
  }
  ctrl.send(@core.SetVoiceModel(Qwen3))
  ctrl.send(@core.SetShortcut(@core.Note, expected_note_opt))
  let saved_cfg = stored(root).config
  smoke_require(
    mock.keys == ctrl.world.record.config.keys &&
    mock.reloaded_models == [Qwen3] &&
    saved_cfg.voice_model == Qwen3 &&
    saved_cfg.key(Note) is Some(_) &&
    saved_cfg.key(Note) == expected_note_opt,
    root,
    "native settings saved",
  )

  // 9. The menu bar's settings and history items, without showing a menu
  // (their actions go through the shared application).
  be_accessory(@AppKit.ns_app())
  let dialogs : Array[@host.MenuDialog] = []
  let press = (menu : (@core.Config) -> @AppKit.NSMenu, title : String) => {
    let built = menu(ctrl.world.record.config)
    let index = built.index_of_item_with_title(title)
    smoke_require(index >= 0L, root, "menu item \{title}")
    built.perform_action_for_item_at_index(index)
  }
  let subs = []
  let preferences = config => {
    @host.preferences_menu(
      config,
      on_event=ev => ctrl.send(ev),
      on_dialog=d => dialogs.push(d),
      subs~,
    )
  }
  let history = config => {
    @host.history_menu(
      config,
      on_event=ev => ctrl.send(ev),
      on_dialog=d => dialogs.push(d),
      subs~,
    )
  }
  press(preferences, "Keep Microphone Ready Between Takes")
  press(preferences, "Remove Filler Words")
  press(preferences, "Find Exact Positions in Browsers")
  press(preferences, "Edit Replacements…")
  press(history, "Delete History…")
  smoke_require(
    dialogs is [EditReplacements, ConfirmDeleteHistory],
    root,
    "menu dialogs asked for",
  )
  let (alert, text_view) = @host.replacements_alert("teh = the", problem=None)
  smoke_require(
    text_view.as_nstext().string() == "teh = the" && alert.buttons().len() == 2,
    root,
    "replacements editor holds the text",
  )
  ctrl.send(@core.SetReplacements([("teh", "the")]))
  let toggled = stored(root).config
  smoke_require(
    !toggled.keep_mic_warm &&
    !toggled.remove_fillers &&
    !toggled.browser_enhanced_accessibility &&
    toggled.replacements == [("teh", "the")],
    root,
    "menu bar settings saved",
  )

  // 10. History: nothing until it is turned on, text kept while it is, gone
  // when deleted
  let count_history = "SELECT (SELECT count(*) FROM takes) || '/' || (SELECT count(*) FROM take_parts) || '/' || (SELECT count(*) FROM note_events)"
  smoke_require(
    smoke_query(root, count_history) == ["0/0/0"],
    root,
    "no history while it is off",
  )
  press(history, "Keep Transcription History")
  ctrl.send(@core.VoiceChanged(@core.Ready))
  selection_val.val = Some("A passage")
  ctrl.on_key(Speak, true, fn() { selection_val.val }, fn() { () }, ts_ms=1L)
  ctrl.on_key(Speak, false, fn() { selection_val.val }, fn() { () }, ts_ms=900L)
  ctrl.send(@core.Final(take=ctrl.world.take, heard=true, ["teh point"]))
  ctrl.on_key(Paste, true, fn() { selection_val.val }, fn() { () })
  smoke_require(
    smoke_query(
      root, "SELECT t.app || '|' || t.dest || '|' || t.outcome || '|' || p.quote || '|' || p.raw || '|' || p.final || '|' || group_concat(e.kind || ':' || e.app, ',' ORDER BY e.id) FROM takes t JOIN take_parts p ON p.take_id = t.id JOIN note_events e USING (note_id)",
    ) ==
    [
      "Safari|queue|kept|A passage|teh point|the point|created:Safari,pasted:Safari",
    ],
    root,
    "a take is kept with its passage, raw and final text, and its note's fate",
  )
  ctrl.send(@core.Cancel)
  mock.paste_outcome = NotSent(FocusChanged, Untouched)
  ctrl.send(@core.DictateDown(now_ms=1000L, target_editable=true))
  ctrl.send(@core.DictateUp(now_ms=1900L))
  ctrl.send(@core.Final(take=ctrl.world.take, heard=true, ["redirected"]))
  smoke_require(
    smoke_query(root, "SELECT outcome FROM takes WHERE dest='dictation'") ==
    ["copied"] &&
    mock.copied.last() == Some("redirected"),
    root,
    "refused dictation records the clipboard fallback",
  )
  ctrl.send(@core.Cancel)
  // The talk key alone: tap, talk, tap. Used in a shortcut it ends nothing.
  mock.paste_outcome = Unverified(Paste, Restored(lost=[]))
  ctrl.on_dictate(Press, () => Some("Talked about"), ts_ms=0L)
  ctrl.on_dictate(Release, () => Some("Talked about"), ts_ms=100L)
  ctrl.on_dictate(Press, () => None, ts_ms=500L)
  ctrl.on_dictate(Abort, () => None, ts_ms=600L)
  smoke_require(
    @core.mode_in_session(ctrl.world.mode) &&
    ctrl.world.mode.draft() is Some(d) &&
    d.quote() == "Talked about",
    root,
    "a tapped talk key starts a session about the selection",
  )
  ctrl.on_dictate(Press, () => None, ts_ms=900L)
  ctrl.on_dictate(Release, () => None, ts_ms=1000L)
  ctrl.send(@core.Final(take=ctrl.world.take, heard=true, ["my remark"]))
  smoke_require(
    mock.pasted.last() == Some("> Talked about\n\nmy remark") &&
    stored(root).stacks[0].notes.is_empty(),
    root,
    "and the next tap pastes it",
  )
  ctrl.send(@core.DeleteHistory)
  ctrl.send(@core.Cancel)
  press(history, "Keep Transcription History")
  ctrl.send(@core.Capture(selection="", aim=Off))
  ctrl.send(@core.Edit("after"))
  ctrl.send(@core.Commit)
  smoke_require(
    smoke_query(root, "SELECT count(*) FROM takes") == ["0"] &&
    smoke_query(root, "SELECT count(*) FROM note_events WHERE kind = 'created'") ==
    ["0"],
    root,
    "turning history off keeps what is there and adds nothing",
  )
  ctrl.send(@core.DeleteHistory)
  smoke_require(
    smoke_query(root, count_history) == ["0/0/0"] &&
    ctrl.world.mode is Notice("History deleted", ..) &&
    stored(root).stacks[0].notes.map(n => n.body) == ["after"],
    root,
    "deleting history leaves the queues",
  )

  // 11. A write that fails is shown, and the next success writes it all
  let blocker = @Sqlite3.Database::open(@store.database_path(data_dir)) catch {
    err => {
      smoke_require(false, root, "second connection: \{err}")
      return
    }
  }
  let lock = (sql : String) => {
    blocker.exec(sql) catch {
      err => smoke_require(false, root, "\{sql}: \{err}")
    }
  }
  lock("BEGIN IMMEDIATE")
  ctrl.send(@core.EditNote(index=0, body="unsaved"))
  smoke_require(
    ctrl.world.storage_problem is Some(_) &&
    ctrl.world.mode is Notice(_, ..) &&
    ctrl.world.stack(sid(0)).notes[0].body == "unsaved",
    root,
    "a failed save is shown and keeps the note",
  )
  // History waits its turn too.
  ctrl.send(@core.SetToggle(KeepHistory, true))
  ctrl.send(@core.EditNote(index=0, body="unsaved"))
  ctrl.send(@core.EditNote(index=0, body="unsaved, edited"))
  ctrl.send(@core.EditNote(index=0, body="unsaved"))
  lock("ROLLBACK")
  blocker.close()
  ctrl.send(@core.SetAppearance(Dark))
  smoke_require(
    ctrl.world.storage_problem is None &&
    stored(root).stacks[0].notes.map(n => n.body) == ["unsaved"] &&
    stored(root).config.appearance == Dark,
    root,
    "the next write that works saves what could not be",
  )
  smoke_require(
    smoke_query(root, "SELECT DISTINCT kind FROM note_events") == ["edited"],
    root,
    "and the history that could not be written",
  )

  // 12. A damaged database is left alone, and the app says so
  let bad_root = "\{root}/bad"
  let bad_db = @store.database_path("\{bad_root}/notes")
  @host.mkdir_p("\{bad_root}/notes") catch {
    err => smoke_require(false, root, "damaged database: \{err}")
  }
  smoke_require(write_text(bad_db, "not a database"), root, "damaged database")
  let bad = smoke_open(bad_root)
  let bad_ctrl = @host.AppController::new(bad, host=MockHost::new())
  bad_ctrl.report(bad)
  smoke_require(
    bad_ctrl.world.mode is Notice(_, ..) &&
    bad_ctrl.world.storage_problem is Some(_),
    root,
    "a database that cannot be opened is shown at launch",
  )
  bad_ctrl.send(@core.Capture(selection="", aim=Off))
  bad_ctrl.send(@core.Edit("in memory"))
  bad_ctrl.send(@core.Commit)
  smoke_require(
    bad_ctrl.world.stack(sid(0)).notes.length() == 1 &&
    @host.read_text_file(bad_db) == Some("not a database"),
    root,
    "a damaged database is never written over",
  )

  smoke_require(mock.renders > 10, root, "renders occurred")
  @host.rm_rf(root)
  println(
    "Integration smoke: passed (unified panel, point notes, hybrid voice, voice preview, undo paste, native settings, history, storage failures)",
  )
  @sys.sp_exit(0)
}

///|
/// Sample world shared by the UI smoke and the state shots.
fn smoke_base_world() -> @core.World {
  @core.World::default().with_stack(sid(0), fn(_) {
    {
      notes: [
        @core.Note::new(
          anchor=Passage("if next_w.mode != Idle"),
          body="Check edge case in world.mbt",
        ),
        @core.Note::new(
          anchor=Passage("Selection.paste"),
          body="Restore prior clipboard after Cmd+V",
        ),
      ],
    }
  })
}

///|
/// A stand-in page for the voice line shots: a dark rect with two lines of
/// text (the last one the wider), offscreen. Returns the view, its rect and
/// the last line's rect, in AppKit screen points.
fn passage_backdrop(
  text : String,
) -> (@AppKit.NSView, @core.PanelFrame, @core.PanelFrame) {
  let (w, h) = (590.0, 84.0)
  let rect : @core.PanelFrame = { x: -30000.0, y: -30000.0, w, h, }
  let page = @AppKit.NSView::with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, w, h),
  )
  page.set_background_rgba(30.0 / 255.0, 30.0 / 255.0, 32.0 / 255.0, 1.0)
  let line = (s : String, y : Double) => {
    let tf = @AppKit.NSTextField::label(s)
    tf
    .as_nscontrol()
    .set_font(
      Some(@AppKit.NSFont::monospaced_system_font_of_size(13.0, weight=0.0)),
    )
    tf.set_text_color(
      Some(
        @AppKit.NSColor::color_with_srgb_red(
          0.85,
          green=0.85,
          blue=0.83,
          alpha=1.0,
        ),
      ),
    )
    tf.as_nscontrol().size_to_fit()
    let size = tf.as_nsview().frame().size
    tf
    .as_nsview()
    .set_frame(@CoreFoundation.CGRect::new(20.0, y, size.width, size.height))
    page.add_subview(tf.as_nsview())
    size
  }
  ignore(line("/// Paste `text` into the focused field.", 52.0))
  let last = line(text, 30.0)
  (
    page,
    rect,
    { x: rect.x + 20.0, y: rect.y + 30.0, w: last.width, h: last.height, },
  )
}

///|
/// A stand-in screen right edge for the tally shots: a neutral dark page rect
/// whose right edge IS the screen's right edge, so the tab's left-only rounding
/// and flush right edge can be checked visually.
fn tally_backdrop(
  w : Double,
  h : Double,
) -> (@AppKit.NSView, @core.PanelFrame, @core.PanelFrame) {
  let screen : @core.PanelFrame = { x: -30000.0, y: -30000.0, w, h, }
  let page = @AppKit.NSView::with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, w, h),
  )
  page.set_background_rgba(44.0 / 255.0, 44.0 / 255.0, 48.0 / 255.0, 1.0)
  (page, screen, screen)
}

///|
fn run_ui_smoke(app : @AppKit.NSApplication, args : Array[String]) -> Unit {
  let mut shot_dir = ""
  let mut temporary_dir = false
  for i in 0..<args.length() {
    if args[i] == "--screenshot" && i + 1 < args.length() {
      shot_dir = args[i + 1]
      break
    }
  }
  if shot_dir.is_empty() {
    shot_dir = @host.mkdtemp("sendpoint-ui-shots") catch { _ => "/tmp" }
    temporary_dir = shot_dir != "/tmp"
  } else {
    @host.mkdir_p(shot_dir) catch {
      _ => ()
    }
  }

  be_accessory(app)

  // The passage-tied voice check below feeds meter ticks back as a
  // controller would, and the tally undo check observes emitted UI events.
  let meter_hook : Ref[(Double) -> Unit] = { val: fn(_) { () }, }
  let emit_hook : Ref[(@ui.Out) -> Unit] = { val: fn(_) { () }, }
  let panels = @host.Panels::new(
    app,
    emit=fn(out) { (emit_hook.val)(out) },
    on_meter_tick=fn(level) { (meter_hook.val)(level) },
    offscreen=true,
  )
  panels.force_theme(stage_theme.val)
  // Shots and films show the shortcut hints, as with the pointer on the card.
  panels.send_card(@ui.CardMsg::SetHintsVisible(true))
  let timers = @host.Timers::new()

  timers.after(0.15, fn() {
    let fail = (what : String) => {
      @sys.sp_eprintln("UI smoke failed: \{what}")
      @sys.sp_exit(1)
    }
    let shot = (name : String, capture : (String) -> Bool) => {
      if !capture("\{shot_dir}/card-\{name}.png") {
        fail("capture card-\{name}.png")
      }
    }
    let base = smoke_base_world()

    let w_draft : @core.World = {
      ..base,
      mode: @core.Drafting(
        @core.Draft::new(
          target=Passage("let final_w = if next_w.mode != Idle"),
          body="Check edge case in world.mbt",
        ),
        queue_open=false,
        view=Capture,
      ),
      voice: @core.Ready,
    }
    // The note beside a passage 360 pt wide: no excerpt, no footer.
    panels.stage_passage(Some(360.0))
    panels.render(w_draft)
    panels.flush()

    let cs = panels.card_surface()
    let tally = panels.tally()
    let card_shot = name => shot(name, p => cs.capture_window_png(p))
    let tally_shot = name => shot(name, p => panels.capture_tally_png(p))
    // One note row: 9 + 20 + 9 tall, the passage plus 14 pt either side.
    let note_ok = (w : Double, h : Double) => {
      let r = cs.frame_by_testid("card-root").unwrap()
      let e = cs.frame_by_testid("note-editor").unwrap()
      r.w == w && r.h == h && e.h >= 20.0 && e.w > 200.0
    }
    if !note_ok(388.0, 38.0) {
      fail("one-line note frame invalid")
    }
    if cs.node_by_testid("excerpt-text") is Some(_) ||
      cs.node_by_testid("card-footer") is Some(_) ||
      cs.text_by_testid("note-return") != Some("↩") {
      fail("note beside a passage has chrome")
    }
    card_shot("drafting")

    let w_empty : @core.World = {
      ..w_draft,
      mode: @core.Drafting(
        @core.Draft::new(
          target=Passage("let final_w = if next_w.mode != Idle"),
          body="",
        ),
        queue_open=false,
        view=Capture,
      ),
    }
    panels.render(w_empty)
    panels.flush()
    if cs.node_by_testid("note-return") is Some(_) {
      fail("empty note shows a return mark")
    }
    card_shot("empty")

    // The note grows with its text: two wrapped lines.
    let w_two : @core.World = {
      ..w_draft,
      mode: @core.Drafting(
        @core.Draft::new(
          target=Passage("let final_w = if next_w.mode != Idle"),
          body="Check the edge case in world.mbt where the mode flips back to Idle",
        ),
        queue_open=false,
        view=Capture,
      ),
    }
    panels.render(w_two)
    panels.flush()
    if !note_ok(388.0, 58.0) {
      fail("two-line note did not grow")
    }
    card_shot("note-two-lines")

    // At the pointer (a selection without bounds): full width, with a
    // one-line excerpt of the quote above the editor.
    panels.stage_passage(None)
    panels.render(w_draft)
    panels.flush()
    if !note_ok(@ui.note_max_width, 54.0) ||
      cs.text_by_testid("excerpt-text") !=
      Some("let final_w = if next_w.mode != Idle") {
      fail("pointer note excerpt mismatch")
    }
    card_shot("note-pointer")

    // Queue open (`↑` / review menu) keeps the card as the slim note (no
    // drawer) and unfurls slips beside the edge tally.
    let slips_notes = [
      @core.Note::new(
        anchor=Passage(
          "Cache tokens in localStorage so sessions survive reloads across browser tabs.",
        ),
        body="Don't put tokens in localStorage. Use an HttpOnly cookie.",
      ),
      @core.Note::new(body="Cap retries at 2 and add jitter."),
      @core.Note::new(body="Check spacing under the footer."),
    ]
    let (slips_page, slips_rect, slips_screen) = tally_backdrop(340.0, 380.0)
    panels.stage_tally_backdrop(slips_page, slips_rect, screen=slips_screen)
    let w_slips : @core.World = {
      ..w_draft.with_active_stack(fn(_) { @core.Stack::with_notes(slips_notes) }),
      mode: @core.Drafting(
        @core.Draft::new(
          target=Passage("let final_w = if next_w.mode != Idle"),
          body="Check edge case in world.mbt",
        ),
        queue_open=true,
        view=Capture,
      ),
    }
    panels.render(w_slips)
    panels.flush()
    if !note_ok(@ui.note_max_width, 54.0) ||
      cs.node_by_testid("card-footer") is Some(_) {
      fail("queue-open state did not keep slim note without footer")
    }
    if !tally.slips_shown() || !tally.is_shown() {
      fail("queue-open state did not open slips")
    }
    let tf = tally.tab_frame()
    let sf = tally.slips_frame()
    if sf.w != @core.slips_width ||
      (tf.x - (sf.x + sf.w) - @core.slips_gap_from_tab).abs() > 0.5 ||
      (sf.y + sf.h * 0.5 - (tf.y + tf.h * 0.5)).abs() > 0.5 {
      fail("slips alignment relative to tally tab invalid")
    }
    let ss = match tally.slips_surface() {
      Some(s) => s
      None => {
        fail("slips surface missing")
        cs
      }
    }
    if ss.node_by_testid("slip-quote-0") is None ||
      ss.node_by_testid("slip-quote-1") is Some(_) ||
      ss.node_by_testid("slip-body-0") is None ||
      ss.node_by_testid("slip-body-1") is None ||
      ss.node_by_testid("slip-body-2") is None ||
      ss.node_by_testid("slips-clear-btn") is None ||
      ss.node_by_testid("slip-delete-0") is None ||
      ss.node_by_testid("slip-delete-2") is None {
      fail("slips list does not match notes")
    }
    if !(@host.slip_field(ss, 0) is Some(field) &&
      field.as_nsview().superview() is Some(node) &&
      field.as_nsview().frame().size.height == node.bounds().size.height) {
      fail("slip body does not fill its node")
    }
    // Hover slip 0 (its `×` goes from soft to full), then capture the slips
    // shot.
    tally.send_slips(@ui.CardMsg::HoverSlip(0, true))
    tally.flush_slips()
    tally_shot("tally-slips")
    // Stage slip 1 in-place editing and capture the editing shot.
    tally.send_slips(@ui.CardMsg::HoverSlip(0, false))
    tally.stage_editing_slip(Some(1))
    if !(@host.slip_field(ss, 1) is Some(field) &&
      field.as_nscontrol().current_editor() is Some(_)) {
      fail("editing a slip did not focus its field")
    }
    tally_shot("tally-slips-editing")
    tally.stage_editing_slip(None)

    // Drive slip interactions offscreen: edit body, delete note + tick, Clear.
    let slips_world : Ref[@core.World] = { val: w_slips, }
    emit_hook.val = fn(out) {
      match out {
        @ui.Core(ev) => {
          slips_world.val = @core.step(slips_world.val, ev).0
          panels.render(slips_world.val)
        }
        _ => ()
      }
    }
    if !ss.edit_testid(
        "slip-body-0", "Use an HttpOnly cookie with SameSite=Lax.",
      ) ||
      slips_world.val.active_stack().notes[0].body !=
      "Use an HttpOnly cookie with SameSite=Lax." {
      fail("editing a slip did not update the note")
    }
    tally.send_slips(@ui.CardMsg::HoverSlip(1, true))
    tally.flush_slips()
    if !ss.click_testid("slip-delete-1") ||
      slips_world.val.active_stack().notes.length() != 2 ||
      tally.state() !=
      Some(@core.Ticks(@core.tick_widths(slips_world.val.active_stack().notes))) {
      fail("deleting a slip did not remove note and tick")
    }
    if !ss.click_testid("slips-clear-btn") ||
      !slips_world.val.active_stack().notes.is_empty() ||
      tally.slips_shown() ||
      !(tally.state() is Some(@core.Undo(_))) {
      fail("Clear in slips did not empty stack and enter undo")
    }
    emit_hook.val = fn(_) { () }

    let w_preview = with_preview(
      w_draft,
      @core.Note::new(
        body="PasteText restores the prior clipboard and supports Cmd+Z undo.",
      ),
      1,
    )
    panels.render(w_preview)
    panels.flush()
    if cs.node_by_testid("voice-preview-banner") is None {
      fail("voice-preview-banner missing")
    }
    card_shot("voice-preview")

    // Edge tally: empty stack hides it; three notes of different lengths show
    // three ticks in every mode; paste shows hollow ticks + `⌘Z` with no card;
    // clicking the chip restores the ticks; expiry hides it.
    let (tally_page, tally_rect, tally_screen) = tally_backdrop(160.0, 96.0)
    panels.stage_tally_backdrop(tally_page, tally_rect, screen=tally_screen)
    panels.render(@core.World::default())
    if tally.is_shown() || tally.state() is Some(_) {
      fail("empty stack should hide the tally")
    }
    let tally_notes = [
      @core.Note::new(body="Fix typo"),
      @core.Note::new(body="Cap retries at 2 and add jitter."),
      @core.Note::new(
        body="Keep Redis for rate limits; workers don't share memory across processes.",
      ),
    ]
    let expected_widths = @core.tick_widths(tally_notes)
    let w_tally = @core.World::default().with_active_stack(fn(_) {
      @core.Stack::with_notes(tally_notes)
    })
    panels.render(w_tally)
    if panels.card_shown() ||
      !tally.is_shown() ||
      tally.state() != Some(@core.Ticks(expected_widths)) {
      fail("tally ticks do not match note count in Idle")
    }
    tally_shot("tally")
    // Tally stays visible with the same ticks while a card is open too.
    panels.render({
      ..w_tally,
      mode: @core.Drafting(
        @core.Draft::new(body="typing"),
        queue_open=false,
        view=Capture,
      ),
    })
    if !panels.card_shown() ||
      !tally.is_shown() ||
      tally.state() != Some(@core.Ticks(expected_widths)) {
      fail("tally missing while note card is shown")
    }
    // Focused Paste clears the stack, hides the card, and shows hollow ticks + `⌘Z`.
    let (w_pasted, _) = @core.step(w_tally, @core.Paste(target_editable=true))
    panels.render(w_pasted)
    if panels.card_shown() ||
      !tally.is_shown() ||
      tally.slips_shown() ||
      tally.state() != Some(@core.Undo(expected_widths)) {
      fail("paste flow did not show tally undo without a card")
    }
    tally_shot("tally-undo")
    // Undoing it restores the solid ticks.
    panels.render(@core.step(w_pasted, @core.UndoPaste).0)
    if panels.card_shown() ||
      !tally.is_shown() ||
      tally.state() != Some(@core.Ticks(expected_widths)) {
      fail("undoing the paste did not restore ticks")
    }
    // Expiring the toast while the stack is empty hides the tally.
    let paste_toast_id = match w_pasted.mode {
      PasteToast(toast_id~) => toast_id
      _ => -1
    }
    let (w_expired, _) = @core.step(
      w_pasted,
      @core.ToastElapsed(paste_toast_id),
    )
    panels.render(w_expired)
    if tally.is_shown() || tally.state() is Some(_) {
      fail("tally did not hide after paste toast expired")
    }

    let w_notice : @core.World = {
      ..w_draft,
      mode: @core.Notice("Nothing recorded", notice_id=1),
    }
    panels.render(w_notice)
    panels.flush()
    if cs.text_by_testid("notice-text") != Some("Nothing recorded") {
      fail("notice-text missing")
    }
    card_shot("notice")

    let w_settings : @core.World = {
      ..w_draft,
      mode: @core.Drafting(
        @core.Draft::new(body=""),
        queue_open=false,
        view=Settings,
      ),
    }
    panels.render(w_settings)
    panels.flush()
    if cs.node_by_testid("settings-panel") is None ||
      [0, 1, 2].map(i => cs.text_by_testid("shortcut-rec-note-key-\{i}")) !=
      [Some("⌃"), Some("⌘"), Some("N")] {
      fail("settings-panel missing or shortcut label mismatch")
    }
    card_shot("settings")

    // Picking another appearance moves the raised key across the track; the
    // track must redraw whole (each label, one key the segment's width).
    // Click "Dark" as a person would. Like the controller, render the new
    // settings right inside the click, while the card is still handling it,
    // and lay nothing out afterwards (the app does not either).
    let picked : Ref[@core.Appearance?] = { val: None, }
    emit_hook.val = fn(out) {
      if out is @ui.Core(@core.SetAppearance(a)) {
        picked.val = Some(a)
        panels.render({
          ..w_settings,
          record: {
            ..w_settings.record,
            config: { ..w_settings.record.config, appearance: a, },
          },
        })
      }
    }
    if !cs.click_testid("appearance-seg-2") {
      fail("could not click the Dark segment")
    }
    emit_hook.val = fn(_) { () }
    if picked.val is None {
      fail("Dark segment emitted nothing")
    }
    if [0, 1, 2].map(i => cs.text_by_testid("appearance-seg-label-\{i}")) !=
      [Some("System"), Some("Light"), Some("Dark")] ||
      [0, 1, 2].any(i => {
        !(cs.frame_by_testid("appearance-seg-label-\{i}") is Some(r) &&
        r.w > 0.0)
      }) {
      fail("appearance track lost its labels")
    }
    card_shot("settings-appearance")
    panels.render(w_settings)
    panels.flush()
    panels.send_card(@ui.CardMsg::ToggleRecordShortcut(@core.Paste))
    panels.flush()
    if cs.text_by_testid("shortcut-rec-paste-label") != Some("Type shortcut…") {
      fail("shortcut recorder label mismatch")
    }
    card_shot("settings-recording")
    panels.send_card(@ui.CardMsg::ClearRecordShortcut)
    panels.flush()

    let rec_quote = "pub fn Selection::paste(self, text : String) -> Unit"
    let mut w_rec : @core.World = {
      ..w_draft,
      mode: @core.Recording(
        closed=[],
        @core.Draft::new(target=Passage(rec_quote), body=""),
        dest=@core.IntoStack,
        latched=true,
        down_ms=0L,
      ),
    }
    for i in 0..<132 {
      let lvl = ((i * 37 + i / 3 * 11) % 29).to_double() / 29.0
      w_rec = @core.step(w_rec, @core.MeterTick(lvl)).0
    }
    panels.render(w_rec)
    panels.flush()
    if cs.node_by_testid("voice-wave") is None ||
      cs.text_by_testid("voice-status") != Some("0:04") {
      fail("recording waveform or timer missing")
    }
    card_shot("recording")

    let w_trans : @core.World = {
      ..w_rec,
      mode: @core.Transcribing(
        closed=[],
        @core.Draft::new(target=Passage(rec_quote), body=""),
        dest=@core.IntoStack,
      ),
    }
    panels.render(w_trans)
    panels.flush()
    if cs.text_by_testid("voice-status") != Some("Transcribing") {
      fail("transcribing status label missing")
    }
    card_shot("transcribing")

    let w_setup : @core.World = {
      ..w_rec,
      voice: @core.Downloading(64),
      mode: @core.VoiceSetup(
        @core.Draft::new(target=Passage(rec_quote), body=""),
        save=true,
      ),
    }
    panels.render(w_setup)
    panels.flush()
    card_shot("voice-setup")

    // Speak with nothing selected floats the voice tab too, not the capsule.
    panels.render({
      ..w_rec,
      mode: @core.Recording(
        closed=[],
        @core.Draft::new(body=""),
        dest=@core.IntoStack,
        latched=true,
        down_ms=0L,
      ),
    })
    panels.flush()
    if panels.card_shown() ||
      !(panels.underline_state() is Some(Wave(_, seconds=4))) {
      fail("Speak with nothing selected shows the capsule")
    }

    // Dictation into another app has no passage: the voice tab floats at the
    // bottom of the screen in place of the capsule, shakes `nothing heard`
    // when the take is empty, and no card shows.
    let dictate_shot = name => {
      shot("dictate-\{name}", p => panels.capture_underline_png(p))
    }
    let dictate_draft = @core.Draft::new(body="")
    let w_dictate : @core.World = {
      ..w_rec,
      mode: @core.Recording(
        closed=[],
        dictate_draft,
        dest=@core.IntoApp(editable=true),
        latched=false,
        down_ms=0L,
      ),
    }
    panels.render(w_dictate)
    panels.flush()
    if panels.card_shown() ||
      !(panels.underline_state() is Some(Wave(_, seconds=4))) {
      fail("dictation shows the card, not the tab")
    }
    dictate_shot("recording")
    // A pause between words: the sphere dims until you talk again.
    let mut w_paused = w_dictate
    for _ in 0..<(2 * @core.voice_dot_hold) {
      w_paused = @core.step(w_paused, @core.MeterTick(0.05)).0
    }
    panels.render(w_paused)
    panels.flush()
    if !(panels.underline_state() is Some(Wave(_, seconds=4))) {
      fail("paused dictation lost the tab")
    }
    dictate_shot("paused")
    panels.render({
      ..w_dictate,
      mode: @core.Transcribing(
        closed=[],
        dictate_draft,
        dest=@core.IntoApp(editable=true),
      ),
    })
    if panels.card_shown() ||
      !(panels.underline_state() is Some(Busy(_, seconds=4))) {
      fail("dictation transcribing lacks the tab")
    }
    dictate_shot("transcribing")
    panels.render(w_notice)
    if panels.card_shown() ||
      panels.underline_state() != Some(Ended("nothing heard")) {
      fail("empty dictation shows the pill")
    }

    // Approximate passage geometry (e.g. Chromium basic mode): copied-quote
    // line stays visible and voice uses the waveform underline.
    let (page, page_rect, last_line) = passage_backdrop(rec_quote)
    panels.stage_passage(Some(last_line.w), last_line~, approximate=true)
    panels.render(w_draft)
    panels.flush()
    if cs.text_by_testid("excerpt-text") !=
      Some("let final_w = if next_w.mode != Idle") {
      fail("approximate passage hid the copied-quote excerpt")
    }
    panels.render(w_rec)
    panels.flush()
    if panels.card_shown() || panels.underline_state() is None {
      fail(
        "approximate passage kept the capsule instead of the voice underline",
      )
    }

    // Voice beside a passage: the line under its last line stands in for
    // the card. A dark page with two lines of text sits under the overlay.
    panels.stage_passage(Some(last_line.w), last_line~)
    panels.stage_backdrop(page, page_rect)
    let line_shot = name => {
      shot("line-\{name}", p => panels.capture_underline_png(p))
    }
    panels.render(w_rec)
    panels.flush()
    if panels.card_shown() ||
      !(panels.underline_state() is Some(Wave(_, seconds=4))) {
      fail("recording beside a passage shows the card, not the line")
    }
    line_shot("recording")
    // Voice annotation: the sphere is lit while you talk and dims in a pause.
    let dot_near = (want : Double) => {
      panels.voice_dot_opacity() is Some(o) && (o - want).abs() < 0.01
    }
    if !dot_near(1.0) {
      fail("voice annotation sphere is not lit while talking")
    }
    let mut w_rec_paused = w_rec
    for _ in 0..<(2 * @core.voice_dot_hold) {
      w_rec_paused = @core.step(w_rec_paused, @core.MeterTick(0.05)).0
    }
    panels.render(w_rec_paused)
    if !dot_near(@core.voice_dot_dim) {
      fail("voice annotation sphere did not dim in a pause")
    }
    panels.render(w_rec)
    if !dot_near(1.0) {
      fail("voice annotation sphere did not light again when talking")
    }
    panels.render(w_trans)
    if panels.card_shown() || panels.underline_state() != Some(Flat) {
      fail("transcribing beside a passage shows the card, not the flat line")
    }
    line_shot("transcribing")
    panels.render(w_notice)
    if panels.card_shown() ||
      panels.underline_state() != Some(Ended("nothing heard")) {
      fail("nothing heard beside a passage shows the pill")
    }
    line_shot("nothing-heard")

    // The voice model download: the line is the progress bar and the note
    // stays to type into instead.
    panels.render(w_setup)
    panels.flush()
    if !panels.card_shown() ||
      panels.underline_state() != Some(Progress(Some(64))) {
      fail("voice setup beside a passage lacks the note or the progress line")
    }
    line_shot("voice-setup")
    if cs.node_by_testid("voice-setup-body") is Some(_) ||
      !note_ok(@ui.note_width(Some(last_line.w)), 38.0) {
      fail("voice setup note frame invalid")
    }
    card_shot("voice-setup-note")

    // The transcript, read-only in the note under the passage.
    let w_preview_note = with_preview(
      w_draft,
      @core.Note::new(
        anchor=Passage(rec_quote),
        body="Paste should restore the clipboard it replaced.",
      ),
      2,
    )
    panels.render(w_preview_note)
    panels.flush()
    if panels.underline_state() is Some(_) ||
      cs.text_by_testid("voice-preview-hint") != Some("␣ edit") ||
      cs.node_by_testid("voice-preview-banner") is Some(_) {
      fail("preview beside a passage is not the read-only note")
    }
    card_shot("voice-preview-note")

    // Element notes: the ring and chip around a pointed-at button on a light
    // page, and on a dark page with the voice tab hanging under the button.
    let element_page = (dark : Bool) => {
      let (w, h) = (420.0, 150.0)
      let rect : @core.PanelFrame = { x: -30000.0, y: -30000.0, w, h, }
      let page = @AppKit.NSView::with_frame(
        @CoreFoundation.CGRect::new(0.0, 0.0, w, h),
      )
      let (bx, by, bw, bh) = (40.0, 60.0, 84.0, 28.0)
      let button = @AppKit.NSView::with_frame(
        @CoreFoundation.CGRect::new(bx, by, bw, bh),
      )
      button.set_wants_layer(true)
      button.set_corner_radius(6.0)
      if dark {
        page.set_background_rgba(30.0 / 255.0, 30.0 / 255.0, 32.0 / 255.0, 1.0)
        button.set_background_rgba(
          58.0 / 255.0,
          58.0 / 255.0,
          62.0 / 255.0,
          1.0,
        )
      } else {
        page.set_background_rgba(
          242.0 / 255.0,
          241.0 / 255.0,
          238.0 / 255.0,
          1.0,
        )
        button.set_background_rgba(1.0, 1.0, 1.0, 1.0)
        if button.layer() is Some(l) {
          l.set_border_width(1.0)
          l.set_border_color_rgba(0.0, 0.0, 0.0, 0.14)
        }
      }
      let tf = @AppKit.NSTextField::label("Share")
      tf
      .as_nscontrol()
      .set_font(Some(@AppKit.NSFont::system_font_of_size_weight(13.0, 0.0)))
      let ink = if dark { 0.92 } else { 0.12 }
      tf.set_text_color(
        Some(
          @AppKit.NSColor::color_with_srgb_red(
            ink,
            green=ink,
            blue=ink,
            alpha=1.0,
          ),
        ),
      )
      tf.as_nscontrol().size_to_fit()
      let ts = tf.as_nsview().frame().size
      tf
      .as_nsview()
      .set_frame(
        @CoreFoundation.CGRect::new(
          ((bw - ts.width) * 0.5).round(),
          ((bh - ts.height) * 0.5).round(),
          ts.width,
          ts.height,
        ),
      )
      button.add_subview(tf.as_nsview())
      page.add_subview(button)
      let btn : @core.PanelFrame = { x: bx, y: by, w: bw, h: bh, }
      (page, rect, btn)
    }
    let share : @core.ElementAnchor = {
      app: "Finder",
      role: "button",
      label: "Share",
      help: "",
      window: "texoport",
      page: "",
      link: "",
      file: "",
      dom: "",
      frame: { x: 0.0, y: 0.0, w: 84.0, h: 28.0, },
    }
    let ring_shot = (name : String, dark : Bool, voice : Bool) => {
      let (page, rect, btn) = element_page(dark)
      if voice {
        let tab = @host.UnderlineView::new()
        tab.set_theme(stage_theme.val)
        tab.view().set_frame(page.bounds())
        page.add_subview(tab.view())
        let line : @core.PanelFrame = {
          ..btn,
          y: btn.y - @host.element_tab_drop,
        }
        match @core.underline_for(w_rec.mode, w_rec.voice, w_rec.meter) {
          Some(u) => tab.update(u, Under(line))
          None => fail("no voice tab for the element shot")
        }
      }
      panels.stage_element_ring(
        { ..btn, x: rect.x + btn.x, y: rect.y + btn.y, },
        share.chip(),
        screen=rect,
        backdrop=(page, rect),
      )
      shot("element-\{name}", p => panels.capture_ring_png(p))
    }
    ring_shot("ring", false, false)
    ring_shot("voice", true, true)

    // A point take hangs its tab under the element instead of floating.
    panels.stage_passage(Some(last_line.w), last_line~)
    panels.render({
      ..w_rec,
      mode: @core.Recording(
        closed=[],
        @core.Draft::new(body="", target=Element(share)),
        dest=@core.IntoStack,
        latched=true,
        down_ms=0L,
      ),
    })
    panels.flush()
    if panels.card_shown() ||
      !(panels.underline_state() is Some(Wave(_, seconds=4))) {
      fail("point take shows the card instead of the voice tab")
    }

    // VoicePreview click-away: clicking outside closes the preview via
    // PreviewElapsed (keeping the note, hiding card & underline), clicking
    // inside edits it.
    let click_world : Ref[@core.World] = {
      val: { ..@core.World::default(), voice: @core.Ready, },
    }
    let click_events : Array[@core.Event] = []
    emit_hook.val = fn(out) {
      match out {
        @ui.Core(ev) => {
          click_events.push(ev)
          click_world.val = @core.step(click_world.val, ev).0
          panels.render(click_world.val)
        }
        _ => ()
      }
    }
    let start_voice_preview = (spoken : String) => {
      let (w1, _) = @core.step(
        click_world.val,
        @core.SpeakDown(selection=rec_quote, now_ms=1000L, aim=Off),
      )
      let (w2, _) = @core.step(w1, @core.SpeakUp(now_ms=1400L))
      let (w3, _) = @core.step(
        w2,
        @core.Final(take=w2.take, heard=true, [spoken]),
      )
      click_world.val = w3
      panels.stage_passage(Some(last_line.w), last_line~)
      panels.render(click_world.val)
      panels.flush()
    }
    start_voice_preview("Keep this spoken note.")
    let kept_count = click_world.val.active_stack().notes.length()
    if !panels.card_shown() || panels.underline_state() is Some(_) {
      fail("voice preview did not show card without underline")
    }
    let outside_consumed = panels.handle_preview_click(inside_preview=false)
    if outside_consumed ||
      click_world.val.mode != @core.Idle ||
      click_world.val.active_stack().notes.length() != kept_count ||
      panels.card_shown() ||
      panels.underline_state() is Some(_) {
      fail("outside click in VoicePreview did not close preview and keep note")
    }
    // Inside click in VoicePreview enters Drafting to edit the transcript.
    start_voice_preview("Edit this spoken note.")
    let inside_consumed = panels.handle_preview_click(inside_preview=true)
    let editing_ok = match click_world.val.mode {
      @core.Drafting(d, ..) => d.body == "Edit this spoken note."
      _ => false
    }
    if !inside_consumed || !editing_ok || !panels.card_shown() {
      fail("inside click in VoicePreview did not open editor")
    }
    emit_hook.val = fn(_) { () }

    // With no card on screen the meter still runs: a passage-tied
    // recording's ticks reach the world and redraw the line.
    let live : Ref[@core.World] = {
      val: {
        ..w_rec,
        meter: @core.Meter::empty(),
        mode: @core.Recording(
          closed=[],
          @core.Draft::new(target=Passage(rec_quote), body=""),
          dest=@core.IntoStack,
          latched=true,
          down_ms=0L,
        ),
      },
    }
    meter_hook.val = fn(level) {
      live.val = @core.step(live.val, @core.MeterTick(level)).0
      panels.render(live.val)
    }
    panels.render(@core.World::default())
    panels.stage_passage(Some(last_line.w), last_line~)
    panels.render(live.val)
    timers.after(0.5, fn() {
      meter_hook.val = fn(_) { () }
      if panels.card_shown() ||
        live.val.meter.ticks < 5 ||
        !(panels.underline_state() is Some(Wave(_, ..))) {
        fail("meter stalled without a card (\{live.val.meter.ticks} ticks)")
      }
      if temporary_dir {
        @host.rm_rf(shot_dir)
      } else {
        if !cc_sp_compose_all_screens(@utf8.encode("\{shot_dir}\u{00}")) {
          fail("write all-screens.png")
        }
        println("All screens sheet: \{shot_dir}/all-screens.png")
      }
      panels.close()
      println(
        "UI smoke: passed (meter ran \{live.val.meter.ticks} ticks without a card)",
      )
      @sys.sp_exit(0)
    })
  })

  timers.after(8.0, fn() {
    @sys.sp_eprintln("UI smoke timed out")
    @sys.sp_exit(1)
  })

  app.run()
}

///|
fn parse_positive(s : String) -> Int32? {
  let n = @string.parse_int(s, radix=10) catch { _ => return None }
  if n > 0 {
    Some(n)
  } else {
    None
  }
}

///|
fn usage(message : String) -> Unit {
  @sys.sp_eprintln(message)
  @sys.sp_exit(2)
}

///|
/// The number after `flag`, if it is there; anything else after it is an error.
fn positive_option(args : Array[String], flag : String) -> Int32? {
  guard args.search(flag) is Some(i) else { return None }
  let value = args.get(i + 1).bind(parse_positive)
  if value is None {
    usage("\{flag} needs a positive number")
  }
  value
}

///|
fn round_ms(s : Double) -> Double {
  (s * 1000.0 * 100.0).round() / 100.0
}

///|
fn run_selection_query_probe(pid : Int32) -> Unit {
  let uptime = () => @Foundation.NSProcessInfo::process_info().system_uptime()
  let t0 = uptime()
  let found = @ax.selection(pid~)
  let cap_ms = round_ms(uptime() - t0)
  let switched = @ax.enhanced_ui_enabled(pid)
  let cap_desc = match found.geometry {
    Some(g) => {
      let b = g.bounds
      let l = g.last_line
      let kind = if g.approximate { "approximate" } else { "exact" }
      "kind=\{kind} bounds=(\{b.x},\{b.y},\{b.w},\{b.h}) last_line=(\{l.x},\{l.y},\{l.w},\{l.h})"
    }
    None => "result=no geometry"
  }
  println(
    "selection-query-probe capture pid=\{pid} wall_ms=\{cap_ms} calls=\{found.calls} target=\{found.target is Some(_)} enhanced_ui=\{switched} \{cap_desc}",
  )
  match found.target {
    Some(t) => {
      let n : Int32 = 5
      let times : Array[Double] = []
      let mut total_s = 0.0
      let mut last_calls : Int32 = 0
      let mut exact_hits : Int32 = 0
      let mut approx_hits : Int32 = 0
      for _ in 0..<n {
        let rt0 = uptime()
        let again = t.refresh()
        let dt = uptime() - rt0
        total_s += dt
        times.push(round_ms(dt))
        last_calls = again.calls
        match again.geometry {
          Some(g) =>
            if g.approximate {
              approx_hits += 1
            } else {
              exact_hits += 1
            }
          None => ()
        }
      }
      t.release()
      let hits = exact_hits + approx_hits
      let mean_ms = round_ms(total_s / n.to_double())
      let times_str = times.map(fn(v) { "\{v}" }).join(",")
      println(
        "selection-query-probe refresh pid=\{pid} runs=\{n} mean_ms=\{mean_ms} calls=\{last_calls} hits=\{hits}/\{n} exact=\{exact_hits} approx=\{approx_hits} times_ms=[\{times_str}]",
      )
    }
    None =>
      println(
        "selection-query-probe refresh pid=\{pid} skipped (no focused AX element)",
      )
  }
  @ax.restore_enhanced_ui()
  @sys.sp_exit(0)
}

///|
fn print_element_hit(label : String, hit : @ax.ElementHit) -> Unit {
  println(
    "\{label} pid=\{hit.pid} app=\{hit.app} wall_ms=\{(hit.elapsed_ms * 100.0).round() / 100.0} calls=\{hit.calls} nodes=\{hit.chain.length()}",
  )
  for i, n in hit.chain {
    let fields : Array[String] = [n.role]
    let add = (k : String, v : String) => {
      if !v.is_empty() {
        fields.push("\{k}=\{v.escape()}")
      }
    }
    add("sub", n.subrole)
    add("rd", n.role_description)
    add("desc", n.description)
    add("title", n.title)
    add("value", n.value)
    add("ph", n.placeholder)
    add("help", n.help)
    add("id", n.identifier)
    add("dom_id", n.dom_id)
    add("classes", n.classes.join(" "))
    add("url", n.url)
    add("doc", n.document)
    add("file", n.filename)
    if n.frame is Some(f) {
      fields.push("frame=\{f.x},\{f.y},\{f.w},\{f.h}")
    }
    println("  [\{i}] \{fields.join(" ")}")
  }
  match @core.element_anchor(app=hit.app, hit.chain) {
    Some(a) => {
      println("headline: \{a.headline()}")
      for line in a.paste_lines() {
        println("paste: \{line}")
      }
      let f = a.frame
      println("frame: \{f.x},\{f.y},\{f.w},\{f.h}")
    }
    None => println("anchor: none")
  }
}

///|
/// Read-only element probe: hit-test `(x, y)` (top-left global points), or
/// that point in app `pid` alone, up to `tries` times 0.2 s apart while the
/// page has no tree yet (Chromium builds it once asked).
fn run_element_probe(
  x : Double,
  y : Double,
  pid : Int32?,
  tries : Int32,
) -> Unit {
  println(
    "element-probe at \{x},\{y} pids under point: \{@ax.window_owners_at(x, y).map(o => o.pid.to_string()).join(",")}",
  )
  let mut last : @ax.ElementHit? = None
  for t in 0..<tries {
    if t > 0 {
      @Foundation.NSThread::sleep_for_time_interval(0.2)
    }
    let hit = @ax.element_at(x, y, pid?)
    match hit {
      Some(h) => {
        last = hit
        println(
          "try \{t}: wall_ms=\{(h.elapsed_ms * 100.0).round() / 100.0} calls=\{h.calls} nodes=\{h.chain.length()} leaf=\{h.chain[0].role}",
        )
        if h.chain[0].role != "AXWebArea" && h.chain[0].role != "AXWindow" {
          break
        }
      }
      None => println("try \{t}: no element")
    }
  }
  match last {
    Some(h) => print_element_hit("element-probe", h)
    None => println("element-probe: no element")
  }
  @ax.restore_enhanced_ui()
  @sys.sp_exit(0)
}

///|
fn parse_coord(s : String) -> Double? {
  Some(@string.parse_double(s)) catch {
    _ => None
  }
}

///|
/// The theme offscreen shots and films render in (`--theme dark`).
let stage_theme : Ref[@ui.Theme] = { val: Light, }

///|
fn main {
  let args = @env.args()
  if args.search("--theme") is Some(i) && i + 1 < args.length() {
    stage_theme.val = match args[i + 1] {
      "light" => Light
      "dark" => Dark
      other => {
        usage("unknown theme '\{other}'")
        return
      }
    }
  }
  for i, arg in args {
    if arg == "--appearance-probe" {
      let app = @AppKit.ns_app()
      be_accessory(app)
      println("effective: \{app.effective_appearance().name()}")
      println("theme: \{@host.system_theme().name()}")
      return
    }
    if arg == "--selection-query-probe" {
      guard i + 1 < args.length() && parse_positive(args[i + 1]) is Some(pid) else {
        @sys.sp_eprintln("--selection-query-probe needs a positive numeric PID")
        @sys.sp_exit(2)
        return
      }
      run_selection_query_probe(pid)
      return
    }
    if arg == "--element-at" {
      // Read-only: the Accessibility element at X Y (top-left global
      // points); `--pid P` hit-tests that app alone, `--tries N` retries.
      guard i + 2 < args.length() &&
        parse_coord(args[i + 1]) is Some(x) &&
        parse_coord(args[i + 2]) is Some(y) else {
        @sys.sp_eprintln("--element-at needs X Y")
        @sys.sp_exit(2)
        return
      }
      let pid = positive_option(args, "--pid")
      let tries = positive_option(args, "--tries").unwrap_or(6)
      run_element_probe(x, y, pid, tries)
      return
    }
    if arg == "--element-under-pointer" {
      // Read-only: the Accessibility element under the pointer.
      let m = @AppKit.NSEvent::mouse_location()
      let h = @AppKit.NSScreen::primary_screen().map_or(900.0, sc => {
        sc.frame().size.height
      })
      run_element_probe(m.x, h - m.y, None, 6)
      return
    }
    if arg == "--selection-rects" {
      // Manual probe of the margin-rail AX query: prints the frontmost app's
      // selection bounding box and last-line rect (top-left screen coords).
      match @ax.selection().geometry {
        Some(g) => {
          let kind = if g.approximate { "approximate" } else { "exact" }
          println("kind: \{kind}")
          println(
            "bounds: \{g.bounds.x} \{g.bounds.y} \{g.bounds.w} \{g.bounds.h}",
          )
          println(
            "last_line: \{g.last_line.x} \{g.last_line.y} \{g.last_line.w} \{g.last_line.h}",
          )
        }
        None => println("selection geometry: none")
      }
      @ax.restore_enhanced_ui()
      @sys.sp_exit(0)
      return
    }
    if arg == "--capsule-demo" {
      // Manual probe: the on-screen recording capsule for
      // 4 seconds at the bottom centre of the screen.
      let app = @AppKit.ns_app()
      be_accessory(app)
      let panels = @host.Panels::new(app, emit=fn(_out) { () })
      let world : @core.World = {
        ..@core.World::default(),
        voice: @core.Ready,
        mode: @core.Recording(
          closed=[],
          @core.Draft::new(target=Passage("two\nlines"), body=""),
          dest=@core.IntoStack,
          latched=true,
          down_ms=0L,
        ),
      }
      panels.render(world)
      let timers = @host.Timers::new()
      timers.after(4.0, fn() { @sys.sp_exit(0) })
      app.run()
      return
    }
    if arg == "--margin-demo" {
      // Manual probe: the typing card tied to the frontmost app's selection
      // for 6 seconds: under the passage and following it where the app
      // reports selection bounds, at the pointer where it does not.
      let app = @AppKit.ns_app()
      be_accessory(app)
      let panels = @host.Panels::new(app, emit=fn(_out) { () })
      let world : @core.World = {
        ..@core.World::default(),
        mode: @core.Drafting(
          @core.Draft::new(target=Passage("the selected passage"), body=""),
          queue_open=false,
          view=Capture,
        ),
      }
      panels.render(world)
      let timers = @host.Timers::new()
      timers.after(6.0, fn() { @sys.sp_exit(0) })
      app.run()
      return
    }
    if arg == "--bridge-check" {
      if @sherpa.available(@sys.speech_cache().library) {
        println("Bridge check: passed")
        @sys.sp_exit(0)
      } else {
        @sys.sp_eprintln("ASR check failed")
        @sys.sp_exit(1)
      }
      return
    }
    if arg == "--transcribe-wav" {
      // Offscreen post-capture path over an audio file: level gate, VAD,
      // pause chunks, padding, decode, then the transcript cleanup. Optional
      // voice model id and `--cuts S1,S2,...` (seconds) splitting the take.
      guard i + 1 < args.length() else {
        @sys.sp_eprintln(
          "--transcribe-wav needs PATH [MODEL] [--cuts S1,S2,...]",
        )
        @sys.sp_exit(2)
        return
      }
      let mut model : @core.VoiceModel? = None
      let cut_frames : Array[Int32] = []
      let mut j = i + 2
      while j < args.length() {
        if args[j] == "--cuts" {
          guard j + 1 < args.length() else {
            @sys.sp_eprintln("--cuts needs S1,S2,...")
            @sys.sp_exit(2)
            return
          }
          for piece in args[j + 1].split(",") {
            guard parse_coord(piece.trim().to_owned()) is Some(secs) else {
              usage("--cuts needs S1,S2,...")
              return
            }
            // 20 ms frames: 50 per second.
            cut_frames.push((secs * 50.0).round().to_int())
          }
          j += 2
        } else {
          guard @core.VoiceModel::parse(args[j]) is Some(m) else {
            @sys.sp_eprintln("unknown voice model '\{args[j]}'")
            @sys.sp_exit(2)
            return
          }
          model = Some(m)
          j += 1
        }
      }
      let config = match model {
        Some(m) => @core.Config::default().with_voice_model(m)
        None => @core.Config::default()
      }
      match
        @speech.Session::shared().transcribe_file(
          @sys.speech_cache(),
          config.voice_model,
          args[i + 1],
          marks=@sys.speech_marks(cut_frames[:])[:],
        ) {
        Ok(result) => {
          let heard = result.heard().unwrap_or(result.gate != Silent)
          let parts = result.parts.map(p => p.text())
          println("heard speech: \{heard}")
          for idx, part in parts {
            println("raw[\{idx}]: \{part}")
            println(
              "final[\{idx}]: \{@core.transcript_text(part, heard~, config)}",
            )
          }
          @sys.sp_exit(0)
        }
        Err(err) => {
          @sys.sp_eprintln("transcribe failed: \{err}")
          @sys.sp_exit(1)
        }
      }
      return
    }
    if arg == "--integration-smoke" {
      run_integration_smoke()
      return
    }
    if arg == "--state-shots" {
      guard i + 1 < args.length() else {
        @sys.sp_eprintln("--state-shots needs an output directory")
        @sys.sp_exit(2)
        return
      }
      run_states_stage(@AppKit.ns_app(), Shots(args[i + 1]))
      return
    }
    if arg == "--compare-shots" {
      guard i + 3 < args.length() else {
        @sys.sp_eprintln(
          "--compare-shots needs BASELINE_DIR CURRENT_DIR OUT_DIR",
        )
        @sys.sp_exit(2)
        return
      }
      @host.mkdir_p(args[i + 3]) catch {
        _ => ()
      }
      let rc = cc_sp_compare_shots(
        @utf8.encode("\{args[i + 1]}\u{00}"),
        @utf8.encode("\{args[i + 2]}\u{00}"),
        @utf8.encode("\{args[i + 3]}\u{00}"),
      )
      @sys.sp_exit(rc)
      return
    }
    if arg == "--film-states" {
      guard i + 1 < args.length() else {
        @sys.sp_eprintln(
          "\{arg} needs an output base path (writes BASE.svg and/or BASE.mp4, see FILM_FORMATS)",
        )
        @sys.sp_exit(2)
        return
      }
      run_states_stage(@AppKit.ns_app(), Film(args[i + 1]))
      return
    }
    if arg == "--ui-smoke" {
      run_ui_smoke(@AppKit.ns_app(), args)
      return
    }
  }
  @sys.sp_eprintln(
    "Usage: smoke [--bridge-check | --integration-smoke | --ui-smoke [--screenshot DIR] | --state-shots DIR | --compare-shots BASE CURR OUT | --film-states OUT_BASE]",
  )
  @sys.sp_exit(2)
}

///|
/// `w` showing a voice preview of `note`, saved at the end of its active queue.
fn with_preview(
  w : @core.World,
  note : @core.Note,
  preview_id : Int32,
) -> @core.World {
  let index = w.active_stack().notes.length()
  {
    ..w.keep_notes([note]),
    mode: @core.VoicePreview(stack=w.active, index~, preview_id~),
  }
}
