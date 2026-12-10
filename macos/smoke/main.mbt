///|
/// Standalone smoke-test and Retina screenshot runner (excluded from prod binary).

///|

///|
#borrow(dir)
extern "C" fn cc_sp_compose_all_screens(dir : Bytes) -> Unit = "mbt_sp_compose_all_screens"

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
  mut bound : Bool
  started : Array[Int32]
  stopped_quotes : Array[(Int32, String)]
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
    bound: false,
    started: [],
    stopped_quotes: [],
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
impl @host.Host for MockHost with fn mic_stop(self, take, quote, _cuts) {
  self.stopped_quotes.push((take, quote))
}

///|
impl @host.Host for MockHost with fn mic_cancel(self) {
  self.cancelled = true
}

///|
impl @host.Host for MockHost with fn mic_close_part(
  _self,
  _take,
  _index,
  _frame,
) {
  ()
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
impl @host.Host for MockHost with fn paste_text(self, text) {
  self.pasted.push(text)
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
impl @host.Host for MockHost with fn bind_keys(self, _keys) {
  self.bound = true
}

///|
impl @host.Host for MockHost with fn schedule_preview_expiry(_self, _id, _f) {
  ()
}

///|
impl @host.Host for MockHost with fn schedule_toast_expiry(_self, _id, _f) {
  ()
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
fn run_integration_smoke(args : Array[String]) -> Unit {
  if args.length() != 2 || args[1] != "--integration-smoke" {
    @sys.sp_eprintln("Invalid integration smoke arguments")
    @sys.sp_exit(2)
    return
  }

  let root = @host.mkdtemp("sendpoint-smoke") catch {
    err => {
      @sys.sp_eprintln("Cannot create smoke directory: \{err}")
      @sys.sp_exit(1)
      return
    }
  }
  let data_dir = "\{root}/notes"
  let config_path = "\{root}/config.toml"
  @host.mkdir_p(data_dir) catch {
    err => {
      smoke_require(false, root, "mkdir_p: \{err}")
      return
    }
  }

  let seed_notes : Array[@core.Note] = [
    @core.Note::new(anchor=Passage("Seed quote"), body="Seed body"),
  ]
  @host.write_text_atomic(
    @host.stack_path(data_dir, sid(0)),
    @core.stack_json(seed_notes),
  ) catch {
    err => smoke_require(false, root, "seed stack write: \{err}")
  }

  let initial_config =
    #|[keys]
    #|note = ""
    #|[voice]
    #|model = "parakeet-unified-en-0.6b-int8"
    #|
  @host.write_text_atomic(config_path, initial_config) catch {
    err => smoke_require(false, root, "initial config write: \{err}")
  }

  let mock = MockHost::new()
  let ctrl = @host.AppController::new(data_dir~, config_path~, host=mock)
  let selection_val : Ref[String?] = { val: Some("Selected passage"), }

  // 1. Launch load (notes)
  smoke_require(
    ctrl.world.stack(sid(0)).notes == seed_notes,
    root,
    "launch load notes",
  )

  // 2. Startup config load
  ignore(ctrl.load_config_once())
  smoke_require(mock.bound, root, "startup config load and key binding")

  // 3. Typing note persists to disk
  ctrl.on_key(Note, true, fn() { selection_val.val }, fn() { () })
  ctrl.send(@core.Edit("Typed note"))
  ctrl.send(@core.Commit)
  smoke_require(
    @host.load_world_from_disk(data_dir).0.stack(sid(0)).notes ==
    ctrl.world.stack(sid(0)).notes,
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
    @host.load_world_from_disk(data_dir).0.stack(sid(0)).notes.is_empty() &&
    ctrl.world.undo is Some(_),
    root,
    "paste with archive and persisted clear",
  )
  ctrl.send(@core.UndoPaste)
  smoke_require(
    ctrl.world.stack(sid(0)).notes.length() == 2 && ctrl.world.undo is None,
    root,
    "undo paste restores queue",
  )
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
    mock.stopped_quotes == [(take1, "Fallback speech quote")],
    root,
    "mic stop receives late quote context",
  )
  ctrl.send(@core.Final(take=take1, heard=true, ["Spoken note"]))
  smoke_require(
    @host.load_world_from_disk(data_dir).0.stack(sid(0)).notes ==
    [
      @core.Note::new(
        anchor=Passage("Fallback speech quote"),
        body="Spoken note",
      ),
    ],
    root,
    "final speech persisted with quote",
  )
  ctrl.send(@core.EditVoicePreview)
  ctrl.send(@core.Edit("Spoken note fixed"))
  ctrl.send(@core.Commit)
  smoke_require(
    ctrl.world.stack(sid(0)).notes ==
    [
      @core.Note::new(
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
    @host.load_world_from_disk(data_dir).0.stack(sid(0)).notes.last() is Some(n) &&
    n.element() == Some(aimed) &&
    n.body == "Rename this",
    root,
    "point speak note persisted with its element",
  )
  ctrl.send(@core.Cancel)

  // 7c. Talk key: a tap reads the selection through Accessibility and latches
  // onto the stack; the point key then marks an element instead of stopping,
  // and the next talk press stops.
  ctrl.on_dictate(Press, read_sel=fn() { Some("Talked passage") }, ts_ms=4000L)
  ctrl.on_dictate(Release, read_sel=fn() { None }, ts_ms=4100L)
  smoke_require(
    ctrl.world.mode ==
    @core.Recording(
      closed=[],
      @core.Draft::new(target=Passage("Talked passage")),
      dest=@core.IntoStack,
      latched=true,
      down_ms=4000L,
    ),
    root,
    "talk tap latches onto the stack",
  )
  ctrl.on_key(
    PointSpeak,
    true,
    counting_sel,
    fn() { () },
    point=fn() { Some(pointed) },
    frame=fn() { 40 },
    ts_ms=4500L,
  )
  smoke_require(
    sel_reads.val == 1 &&
    ctrl.world.mode is Recording(d, closed~, ..) &&
    d.element() == Some(pointed) &&
    closed.length() == 1,
    root,
    "point key marks an element during a latched take",
  )
  ctrl.on_dictate(Press, read_sel=fn() { None }, ts_ms=5000L)
  smoke_require(
    ctrl.world.mode is Transcribing(_, ..),
    root,
    "talk press stops the latched take",
  )
  ctrl.send(@core.Cancel)

  // 8. Native Settings: SetShortcut + SetVoiceModel write config.toml directly
  let expected_note_opt : @core.Shortcut? = Some(
    @core.Shortcut::parse("ctrl+cmd+n"),
  ) catch {
    _ => None
  }
  ctrl.send(@core.SetVoiceModel(Qwen3))
  ctrl.send(@core.SetShortcut(@core.Note, expected_note_opt))
  let (saved_cfg, _) = @core.parse_config(
    @host.read_text_file(config_path).unwrap_or(""),
  )
  smoke_require(
    mock.reloaded_models == [Qwen3] &&
    saved_cfg.voice_model == Qwen3 &&
    saved_cfg.key(Note) == expected_note_opt,
    root,
    "native settings saved to config.toml",
  )

  // A config.toml changed on disk is never overwritten by a settings save.
  let edited_config = @host.read_text_file(config_path).unwrap_or("") +
    "# edited by hand\n"
  @host.write_text_atomic(config_path, edited_config) catch {
    err => smoke_require(false, root, "external config write: \{err}")
  }
  ctrl.send(@core.SetShortcut(@core.Clear, expected_note_opt))
  smoke_require(
    @host.read_text_file(config_path) == Some(edited_config),
    root,
    "settings save leaves a config changed on disk alone",
  )

  // 9. Take recovery: a running note session keeps take.json beside its
  // spooled audio; a relaunch sets both aside, decodes once, adds the notes.
  let take_doc = "\{data_dir}/take.json"
  let spool = @host.take_spool_path(data_dir)
  ctrl.send(@core.Cancel)
  ctrl.send(@core.VoiceChanged(Ready))
  ctrl.send(
    @core.DictateDown(
      selection="Crash quote",
      now_ms=1000L,
      target_editable=true,
    ),
  )
  ctrl.send(@core.DictateUp(now_ms=1050L))
  // The stub would spool here; the mock host does not.
  @host.write_text_atomic(spool, "pcm") catch {
    err => smoke_require(false, root, "spool write: \{err}")
  }
  smoke_require(
    @host.read_text_file(take_doc).map(@core.parse_recovery_json) ==
    Some(
      Ok([
        { note: @core.Note::new(anchor=Passage("Crash quote")), from_frame: 0, },
      ]),
    ),
    root,
    "a note session keeps take.json",
  )
  let relaunched = @host.AppController::new(
    data_dir~,
    config_path~,
    host=MockHost::new(),
  )
  relaunched.find_interrupted_take()
  smoke_require(
    @host.read_text_file(take_doc) is None &&
    @host.read_text_file(spool) is None &&
    @host.read_text_file("\{data_dir}/recovering-take.pcm") == Some("pcm"),
    root,
    "a relaunch sets the interrupted take aside",
  )
  smoke_require(
    relaunched.take_interrupted() ==
    Some(("\{data_dir}/recovering-take.pcm", 0, [])) &&
    relaunched.take_interrupted() is None,
    root,
    "the interrupted take is decoded once",
  )
  let before = relaunched.world.active_stack().notes.length()
  relaunched.on_take_recovered(ok=true, heard=true, ["recovered words"])
  smoke_require(
    relaunched.world.active_stack().notes.length() == before + 1 &&
    relaunched.world.active_stack().notes.last() ==
    Some(@core.Note::new(anchor=Passage("Crash quote"), body="recovered words")) &&
    @host.read_text_file("\{data_dir}/recovering-take.json") is None &&
    @host.read_text_file("\{data_dir}/recovering-take.pcm") is None,
    root,
    "recovered notes are added and the set-aside files go",
  )
  // A session that ends normally leaves nothing behind.
  ctrl.send(
    @core.DictateDown(selection="", now_ms=3000L, target_editable=false),
  )
  ctrl.send(@core.Final(take=ctrl.world.take, heard=true, ["finished"]))
  smoke_require(
    @host.read_text_file(take_doc) is None &&
    @host.read_text_file(spool) is None,
    root,
    "a finished take deletes its recovery files",
  )

  smoke_require(mock.renders > 10, root, "renders occurred")
  @host.rm_rf(root)
  println(
    "Integration smoke: passed (clean-slate unified panel, point notes, hybrid voice, voice preview, undo paste, native settings, take recovery)",
  )
  @sys.sp_exit(0)
}

///|
/// Sample world shared by the UI smoke and the film storyboard.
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
fn tally_backdrop() -> (@AppKit.NSView, @core.PanelFrame, @core.PanelFrame) {
  let (w, h) = (160.0, 96.0)
  let screen : @core.PanelFrame = { x: -30000.0, y: -30000.0, w, h, }
  let page = @AppKit.NSView::with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, w, h),
  )
  page.set_background_rgba(44.0 / 255.0, 44.0 / 255.0, 48.0 / 255.0, 1.0)
  (page, screen, screen)
}

///|
/// A stand-in screen right edge for the tally + slips shots: wide and tall
/// enough for the 262 pt slips column, 7 pt gap, and 26 pt tab.
fn tally_slips_backdrop() -> (
  @AppKit.NSView,
  @core.PanelFrame,
  @core.PanelFrame,
) {
  let (w, h) = (340.0, 380.0)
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

  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::accessory(),
    ),
  )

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
    // Motion budget: one card motion frame vs one full relayout (120Hz = 8.3ms).
    let (motion_ms, relayout_ms, resize_ms) = panels.measure_motion_cost(
      frames=240,
    )
    let ms = (v : Double) => (v * 1000.0).round() / 1000.0
    println(
      "Motion frame cost: \{ms(motion_ms)}ms (per-frame relayout \{ms(relayout_ms)}ms, per-frame window resize \{ms(resize_ms)}ms)",
    )
    panels.render(w_draft)
    panels.flush()

    let cs = panels.card_surface()
    // One note row: 9 + 20 + 9 tall, the passage plus 14 pt either side.
    let note_ok = (w : Double, h : Double) => {
      let r = cs.frame_by_testid("card-root").unwrap()
      let e = cs.frame_by_testid("note-editor").unwrap()
      r.w == w && r.h == h && e.h >= 20.0 && e.w > 200.0
    }
    if !note_ok(388.0, 38.0) {
      @sys.sp_eprintln("UI smoke failed: one-line note frame invalid")
      @sys.sp_exit(1)
    }
    if cs.node_by_testid("excerpt-text") is Some(_) ||
      cs.node_by_testid("card-footer") is Some(_) ||
      cs.text_by_testid("note-return") != Some("↩") {
      @sys.sp_eprintln("UI smoke failed: note beside a passage has chrome")
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-drafting.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-drafting.png")
      @sys.sp_exit(1)
    }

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
      @sys.sp_eprintln("UI smoke failed: empty note shows a return mark")
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-empty.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-empty.png")
      @sys.sp_exit(1)
    }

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
      @sys.sp_eprintln("UI smoke failed: two-line note did not grow")
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-note-two-lines.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-note-two-lines.png")
      @sys.sp_exit(1)
    }

    // At the pointer (a selection without bounds): full width, with a
    // one-line excerpt of the quote above the editor.
    panels.stage_passage(None)
    panels.render(w_draft)
    panels.flush()
    if !note_ok(@ui.note_max_width, 54.0) ||
      cs.text_by_testid("excerpt-text") !=
      Some("let final_w = if next_w.mode != Idle") {
      @sys.sp_eprintln("UI smoke failed: pointer note excerpt mismatch")
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-note-pointer.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-note-pointer.png")
      @sys.sp_exit(1)
    }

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
    let (slips_page, slips_rect, slips_screen) = tally_slips_backdrop()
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
      @sys.sp_eprintln(
        "UI smoke failed: queue-open state did not keep slim note without footer",
      )
      @sys.sp_exit(1)
    }
    if !panels.slips_shown() || !panels.tally_shown() {
      @sys.sp_eprintln("UI smoke failed: queue-open state did not open slips")
      @sys.sp_exit(1)
    }
    let tf = panels.tally_frame()
    let sf = panels.slips_frame()
    if sf.w != @core.slips_width ||
      (tf.x - (sf.x + sf.w) - @core.slips_gap_from_tab).abs() > 0.5 ||
      (sf.y + sf.h * 0.5 - (tf.y + tf.h * 0.5)).abs() > 0.5 {
      @sys.sp_eprintln(
        "UI smoke failed: slips alignment relative to tally tab invalid",
      )
      @sys.sp_exit(1)
    }
    let ss = match panels.slips_surface() {
      Some(s) => s
      None => {
        @sys.sp_eprintln("UI smoke failed: slips surface missing")
        @sys.sp_exit(1)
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
      @sys.sp_eprintln("UI smoke failed: slips list does not match notes")
      @sys.sp_exit(1)
    }
    if !(@host.slip_field(ss, 0) is Some(field) &&
      field.as_nsview().superview() is Some(node) &&
      field.as_nsview().frame().size.height == node.bounds().size.height) {
      @sys.sp_eprintln("UI smoke failed: slip body does not fill its node")
      @sys.sp_exit(1)
    }
    // Hover slip 0 (its `×` goes from soft to full), then capture the slips
    // shot.
    panels.send_slips(@ui.CardMsg::HoverSlip(0, true))
    panels.flush_slips()
    if ss.node_by_testid("slip-delete-0") is None {
      @sys.sp_eprintln("UI smoke failed: hovering slip 0 lost its ×")
      @sys.sp_exit(1)
    }
    if !panels.capture_tally_png("\{shot_dir}/card-tally-slips.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-tally-slips.png")
      @sys.sp_exit(1)
    }
    // Stage slip 1 in-place editing and capture the editing shot.
    panels.send_slips(@ui.CardMsg::HoverSlip(0, false))
    panels.stage_editing_slip(Some(1))
    if !(@host.slip_field(ss, 1) is Some(field) &&
      field.as_nscontrol().current_editor() is Some(_)) {
      @sys.sp_eprintln(
        "UI smoke failed: editing a slip did not focus its field",
      )
      @sys.sp_exit(1)
    }
    if !panels.capture_tally_png("\{shot_dir}/card-tally-slips-editing.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-tally-slips-editing.png")
      @sys.sp_exit(1)
    }
    panels.stage_editing_slip(None)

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
      @sys.sp_eprintln(
        "UI smoke failed: editing a slip did not update the note",
      )
      @sys.sp_exit(1)
    }
    panels.send_slips(@ui.CardMsg::HoverSlip(1, true))
    panels.flush_slips()
    if !ss.click_testid("slip-delete-1") ||
      slips_world.val.active_stack().notes.length() != 2 ||
      panels.tally_state() !=
      Some(@core.Ticks(@core.tick_widths(slips_world.val.active_stack().notes))) {
      @sys.sp_eprintln(
        "UI smoke failed: deleting a slip did not remove note and tick",
      )
      @sys.sp_exit(1)
    }
    if !ss.click_testid("slips-clear-btn") ||
      !slips_world.val.active_stack().notes.is_empty() ||
      panels.slips_shown() ||
      !(panels.tally_state() is Some(@core.Undo(_))) {
      @sys.sp_eprintln(
        "UI smoke failed: Clear in slips did not empty stack and enter undo",
      )
      @sys.sp_exit(1)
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
      @sys.sp_eprintln("UI smoke failed: voice-preview-banner missing")
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-voice-preview.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-voice-preview.png")
      @sys.sp_exit(1)
    }

    // Edge tally: empty stack hides it; three notes of different lengths show
    // three ticks in every mode; paste shows hollow ticks + `⌘Z` with no card;
    // clicking the chip restores the ticks; expiry hides it.
    let (tally_page, tally_rect, tally_screen) = tally_backdrop()
    panels.stage_tally_backdrop(tally_page, tally_rect, screen=tally_screen)
    panels.render(@core.World::default())
    if panels.tally_shown() || panels.tally_state() is Some(_) {
      @sys.sp_eprintln("UI smoke failed: empty stack should hide the tally")
      @sys.sp_exit(1)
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
      !panels.tally_shown() ||
      panels.tally_state() != Some(@core.Ticks(expected_widths)) {
      @sys.sp_eprintln(
        "UI smoke failed: tally ticks do not match note count in Idle",
      )
      @sys.sp_exit(1)
    }
    if !panels.capture_tally_png("\{shot_dir}/card-tally.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-tally.png")
      @sys.sp_exit(1)
    }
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
      !panels.tally_shown() ||
      panels.tally_state() != Some(@core.Ticks(expected_widths)) {
      @sys.sp_eprintln(
        "UI smoke failed: tally missing while note card is shown",
      )
      @sys.sp_exit(1)
    }
    // Focused Paste clears the stack, hides the card, and shows hollow ticks + `⌘Z`.
    let (w_pasted, _) = @core.step(w_tally, @core.Paste(target_editable=true))
    panels.render(w_pasted)
    if panels.card_shown() ||
      !panels.tally_shown() ||
      panels.slips_shown() ||
      panels.tally_state() != Some(@core.Undo(expected_widths)) {
      @sys.sp_eprintln(
        "UI smoke failed: paste flow did not show tally undo without a card",
      )
      @sys.sp_exit(1)
    }
    if !panels.capture_tally_png("\{shot_dir}/card-tally-undo.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-tally-undo.png")
      @sys.sp_exit(1)
    }
    // Clicking the `⌘Z` chip emits UndoPaste and restores the solid ticks.
    let undo_world : Ref[@core.World] = { val: w_pasted, }
    let saw_undo : Ref[Bool] = { val: false, }
    emit_hook.val = fn(out) {
      if out == @ui.Core(@core.UndoPaste) {
        saw_undo.val = true
        undo_world.val = @core.step(undo_world.val, @core.UndoPaste).0
        panels.render(undo_world.val)
      }
    }
    panels.click_tally_undo()
    emit_hook.val = fn(_) { () }
    if !saw_undo.val ||
      panels.card_shown() ||
      !panels.tally_shown() ||
      panels.tally_state() != Some(@core.Ticks(expected_widths)) {
      @sys.sp_eprintln(
        "UI smoke failed: tally undo click did not restore ticks",
      )
      @sys.sp_exit(1)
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
    if panels.tally_shown() || panels.tally_state() is Some(_) {
      @sys.sp_eprintln(
        "UI smoke failed: tally did not hide after paste toast expired",
      )
      @sys.sp_exit(1)
    }

    let w_notice : @core.World = {
      ..w_draft,
      mode: @core.Notice("Nothing recorded", notice_id=1),
    }
    panels.render(w_notice)
    panels.flush()
    if cs.text_by_testid("notice-text") != Some("Nothing recorded") {
      @sys.sp_eprintln("UI smoke failed: notice-text missing")
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-notice.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-notice.png")
      @sys.sp_exit(1)
    }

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
      @sys.sp_eprintln(
        "UI smoke failed: settings-panel missing or shortcut label mismatch",
      )
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-settings.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-settings.png")
      @sys.sp_exit(1)
    }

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
    if !cs.click_through_window_testid("appearance-seg-2") {
      @sys.sp_eprintln("UI smoke failed: could not click the Dark segment")
      @sys.sp_exit(1)
    }
    emit_hook.val = fn(_) { () }
    if picked.val is None {
      @sys.sp_eprintln("UI smoke failed: Dark segment emitted nothing")
      @sys.sp_exit(1)
    }
    if [0, 1, 2].map(i => cs.text_by_testid("appearance-seg-\{i}-label")) !=
      [Some("System"), Some("Light"), Some("Dark")] ||
      [0, 1, 2].any(i => {
        !(cs.frame_by_testid("appearance-seg-\{i}-label") is Some(r) &&
        r.w > 0.0)
      }) {
      @sys.sp_eprintln("UI smoke failed: appearance track lost its labels")
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-settings-appearance.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-settings-appearance.png")
      @sys.sp_exit(1)
    }
    // Every other control takes a click routed through the window too: the
    // keys and wells drawn on them must not catch it.
    let settings_outs : Array[@ui.Out] = []
    emit_hook.val = fn(out) { settings_outs.push(out) }
    for testid in ["voice-model-seg-1", "dictate-toggle"] {
      if !cs.click_through_window_testid(testid) {
        @sys.sp_eprintln("UI smoke failed: could not click \{testid}")
        @sys.sp_exit(1)
      }
    }
    emit_hook.val = fn(_) { () }
    if !(settings_outs
      is [@ui.Core(@core.SetVoiceModel(_)), @ui.Core(@core.SetDictateKey(_))]) {
      @sys.sp_eprintln(
        "UI smoke failed: model and Talk clicks emitted \{settings_outs.length()} events, want 2",
      )
      @sys.sp_exit(1)
    }
    panels.render(w_settings)
    panels.flush()
    if !cs.click_through_window_testid("shortcut-rec-note") ||
      cs.text_by_testid("shortcut-rec-note-label") != Some("Type shortcut…") {
      @sys.sp_eprintln("UI smoke failed: clicking a shortcut did not record")
      @sys.sp_exit(1)
    }
    panels.send_card(@ui.CardMsg::ClearRecordShortcut)
    panels.flush()
    panels.render(w_settings)
    panels.flush()
    panels.send_card(@ui.CardMsg::ToggleRecordShortcut(@core.Paste))
    panels.flush()
    if cs.text_by_testid("shortcut-rec-paste-label") != Some("Type shortcut…") {
      @sys.sp_eprintln("UI smoke failed: shortcut recorder label mismatch")
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-settings-recording.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-settings-recording.png")
      @sys.sp_exit(1)
    }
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
      @sys.sp_eprintln("UI smoke failed: recording waveform or timer missing")
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-recording.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-recording.png")
      @sys.sp_exit(1)
    }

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
      @sys.sp_eprintln("UI smoke failed: transcribing status label missing")
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-transcribing.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-transcribing.png")
      @sys.sp_exit(1)
    }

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
    if !cs.capture_window_png("\{shot_dir}/card-voice-setup.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-voice-setup.png")
      @sys.sp_exit(1)
    }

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
      @sys.sp_eprintln(
        "UI smoke failed: Speak with nothing selected shows the capsule",
      )
      @sys.sp_exit(1)
    }

    // Dictation into another app has no passage: the voice tab floats at the
    // bottom of the screen in place of the capsule, shakes `nothing heard`
    // when the take is empty, and no card shows.
    let dictate_shot = (name : String) => {
      if !panels.capture_underline_png("\{shot_dir}/card-dictate-\{name}.png") {
        @sys.sp_eprintln("UI smoke failed: capture card-dictate-\{name}.png")
        @sys.sp_exit(1)
      }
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
      @sys.sp_eprintln("UI smoke failed: dictation shows the card, not the tab")
      @sys.sp_exit(1)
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
      @sys.sp_eprintln("UI smoke failed: paused dictation lost the tab")
      @sys.sp_exit(1)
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
      @sys.sp_eprintln("UI smoke failed: dictation transcribing lacks the tab")
      @sys.sp_exit(1)
    }
    dictate_shot("transcribing")
    panels.render(w_notice)
    if panels.card_shown() ||
      panels.underline_state() != Some(Ended("nothing heard")) {
      @sys.sp_eprintln("UI smoke failed: empty dictation shows the pill")
      @sys.sp_exit(1)
    }

    // Approximate passage geometry (e.g. Chromium basic mode): copied-quote
    // line stays visible and voice uses the waveform underline.
    let (page, page_rect, last_line) = passage_backdrop(rec_quote)
    let fail = (what : String) => {
      @sys.sp_eprintln("UI smoke failed: \{what}")
      @sys.sp_exit(1)
    }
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
    let line_shot = (name : String) => {
      if !panels.capture_underline_png("\{shot_dir}/card-line-\{name}.png") {
        fail("capture card-line-\{name}.png")
      }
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
    if !cs.capture_window_png("\{shot_dir}/card-voice-setup-note.png") {
      fail("capture card-voice-setup-note.png")
    }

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
    if !cs.capture_window_png("\{shot_dir}/card-voice-preview-note.png") {
      fail("capture card-voice-preview-note.png")
    }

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
      if !panels.ring_shown() ||
        !panels.capture_ring_png("\{shot_dir}/card-element-\{name}.png") {
        fail("capture card-element-\{name}.png")
      }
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

    // A point note, typed or spoken: the ring names the element, so the note
    // is one row with no line about it.
    let element_note_shot = (name : String, w : @core.World) => {
      // Tied as on screen (`tie_element`): an approximate passage.
      panels.stage_passage(Some(share.frame.w), last_line~, approximate=true)
      panels.render(w)
      panels.flush()
      if cs.node_by_testid("excerpt-text") is Some(_) ||
        cs.frame_by_testid("card-root").map(r => r.h) != Some(38.0) {
        fail("\{name}: a point note is not one bare row")
      }
      if !cs.capture_window_png("\{shot_dir}/card-\{name}.png") {
        fail("capture card-\{name}.png")
      }
    }
    element_note_shot("element-note", {
      ..w_draft,
      mode: @core.Drafting(
        @core.Draft::new(body="", target=Element(share)),
        queue_open=false,
        view=Capture,
      ),
    })
    element_note_shot(
      "element-preview",
      with_preview(
        w_draft,
        @core.Note::new(
          anchor=Element(share),
          body="Share should open the sheet, not a menu.",
        ),
        3,
      ),
    )

    // VoicePreview click-away: clicking outside closes the preview via
    // PreviewElapsed (keeping the note, hiding card & underline), clicking
    // inside edits it, and outside clicks in other modes change nothing.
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
    // Outside clicks in other modes (Drafting, Idle, Notice) change nothing.
    let before_draft = click_world.val
    let count_before = click_events.length()
    if panels.handle_preview_click(inside_preview=false) ||
      click_world.val != before_draft ||
      click_events.length() != count_before {
      fail("outside click in Drafting unexpectedly changed state")
    }
    click_world.val = { ..click_world.val, mode: @core.Idle, }
    panels.render(click_world.val)
    if panels.handle_preview_click(inside_preview=false) ||
      click_world.val.mode != @core.Idle ||
      click_events.length() != count_before {
      fail("outside click in Idle unexpectedly changed state")
    }
    click_world.val = {
      ..click_world.val,
      mode: @core.Notice("Nothing recorded", notice_id=9),
    }
    panels.render(click_world.val)
    if panels.handle_preview_click(inside_preview=false) ||
      !(click_world.val.mode is @core.Notice(_, notice_id=9)) ||
      click_events.length() != count_before {
      fail("outside click in Notice unexpectedly changed state")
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
        cc_sp_compose_all_screens(@utf8.encode("\{shot_dir}\u{00}"))
        println("All screens sheet: \{shot_dir}/all-screens.png")
      }
      panels.close()
      println(
        "UI smoke: passed (all 10 unified panel states, 6 beside a passage; meter ran \{live.val.meter.ticks} ticks without a card)",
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
/// `--frame-pacing`: measure the display-link cadence the card motion is
/// driven by, on a nearly invisible 8x8 click-through window in the screen
/// corner (no focus steal), and how evenly a 260ms ease-out card tween
/// samples on it. Prints one summary line and exits.
fn run_frame_pacing(app : @AppKit.NSApplication) -> Unit {
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::accessory(),
    ),
  )
  let win = @AppKit.NSWindow::alloc().init_with_content_rect(
    @CoreFoundation.CGRect::new(0.0, 0.0, 8.0, 8.0),
    style_mask=@AppKit.NSWindowStyleMask::borderless(),
    backing=@AppKit.NSBackingStoreType::buffered(),
    defer_=false,
  )
  win.set_opaque(false)
  win.set_background_color(@AppKit.NSColor::clear_color())
  win.set_ignores_mouse_events(true)
  win.set_alpha_value(0.01)
  win.set_level(3L)
  win.order_front_regardless()
  guard win.content_view() is Some(view) else {
    @sys.sp_eprintln("frame pacing: no content view")
    @sys.sp_exit(1)
    return
  }
  let stamps : Array[Double] = []
  let sub : Ref[@Objc2Runtime.Subscription?] = { val: None, }
  sub.val = Some(
    view.on_display_frame(fn(ts_ms) {
      stamps.push(ts_ms)
      if stamps.length() == 2 || stamps.length() < 240 {
        return
      }
      if sub.val is Some(s) {
        s.cancel()
        sub.val = None
      }
      let gaps = []
      for i in 1..<stamps.length() {
        gaps.push(stamps[i] - stamps[i - 1])
      }
      let mut sum = 0.0
      let mut worst = 0.0
      let mut late = 0
      let mut best = 1.0e9
      for g in gaps {
        sum += g
        worst = worst.max(g)
        best = best.min(g)
      }
      let mean = sum / gaps.length().to_double()
      for g in gaps {
        if g > mean * 1.5 {
          late += 1
        }
      }
      // A 260ms ease-out tween sampled on these stamps: biggest per-frame
      // jump in progress (smaller = smoother; ideal is the first frame).
      let tween : @core.Tween = {
        from: { x: 0.0, y: 0.0, w: 460.0, h: 148.0, },
        to: { x: 0.0, y: 0.0, w: 460.0, h: 400.0, },
        from_alpha: 1.0,
        to_alpha: 1.0,
        duration_ms: 260.0,
        curve: EaseOut,
        shake: false,
      }
      let t0 = stamps[0]
      let mut prev = 148.0
      let mut max_step = 0.0
      let mut tween_frames = 0
      for s in stamps {
        let el = s - t0
        if el > 260.0 {
          break
        }
        let h = tween.sample(el).0.h
        max_step = max_step.max(h - prev)
        prev = h
        tween_frames += 1
      }
      let r = (v : Double) => (v * 100.0).round() / 100.0
      println(
        "Frame pacing: \{gaps.length()} display-link frames, mean \{r(mean)}ms (\{r(1000.0 / mean)}Hz), min \{r(best)}ms, max \{r(worst)}ms, \{late} late (>1.5x mean); 260ms morph = \{tween_frames} frames, largest step \{r(max_step)}px",
      )
      win.order_out()
      @sys.sp_exit(0)
    }),
  )
  app.run()
}

///|
/// `--recording-query-probe`: create a normal on-screen `Panels`, render a
/// `Recording` world with a non-empty quote 90 times over ~3 seconds (like
/// 30 Hz meter ticks), print the selection query count, and exit non-zero if
/// it exceeds 2. Never activates an app, makes a window key, or moves the
/// pointer.
fn run_recording_query_probe(app : @AppKit.NSApplication) -> Unit {
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::accessory(),
    ),
  )
  @host.reset_rail_query_counts()
  let panels = @host.Panels::new(app, emit=fn(_out) { () })
  let world : Ref[@core.World] = {
    val: {
      ..@core.World::default(),
      voice: @core.Ready,
      mode: @core.Recording(
        closed=[],
        @core.Draft::new(target=Passage("the selected passage"), body=""),
        dest=@core.IntoStack,
        latched=true,
        down_ms=0L,
      ),
    },
  }
  let renders : Ref[Int32] = { val: 0, }
  let done : Ref[Bool] = { val: false, }
  let finish = fn(reason : String) {
    if done.val {
      return
    }
    done.val = true
    let (captures, refreshes) = @host.rail_query_counts()
    println(
      "Recording query probe (\{reason}): \{renders.val} renders, \{captures} capture queries, \{refreshes} follow refreshes (card_shown=\{panels.card_shown()}, underline=\{panels.underline_state() is Some(_)})",
    )
    panels.close()
    @sys.sp_exit(if captures <= 2 { 0 } else { 1 })
  }
  let timers = @host.Timers::new()
  panels.render(world.val)
  renders.val += 1
  ignore(
    timers.every(1.0 / 30.0, fn(t) {
      if done.val {
        t.invalidate()
        return
      }
      let lvl = (renders.val * 37 % 29).to_double() / 29.0
      world.val = @core.step(world.val, @core.MeterTick(lvl)).0
      panels.render(world.val)
      renders.val += 1
      if renders.val >= 90 {
        t.invalidate()
        finish("complete")
      }
    }),
  )
  timers.after(3.8, fn() { finish("timeout") })
  app.run()
}

///|
fn parse_positive_pid(s : String) -> Int32? {
  if s.is_empty() {
    return None
  }
  let mut acc : Int64 = 0L
  for ch in s {
    let code = ch.to_int()
    if code < 48 || code > 57 {
      return None
    }
    acc = acc * 10L + (code - 48).to_int64()
    if acc > 2147483647L {
      return None
    }
  }
  if acc <= 0L {
    None
  } else {
    Some(acc.to_int())
  }
}

///|
fn round_ms(s : Double) -> Double {
  (s * 1000.0 * 100.0).round() / 100.0
}

///|
fn run_selection_query_probe(pid : Int32) -> Unit {
  let uptime = () => @Foundation.NSProcessInfo::process_info().system_uptime()
  let t0 = uptime()
  let (geom, target, cap_calls) = @sys.sp_selection_capture_for_pid(pid)
  let cap_ms = round_ms(uptime() - t0)
  let switched = @sys.sp_enhanced_ui_used_for_pid(pid)
  let cap_desc = match geom {
    Some(g) => {
      let b = g.bounds
      let l = g.last_line
      let kind = if g.approximate { "approximate" } else { "exact" }
      "kind=\{kind} bounds=(\{b.x},\{b.y},\{b.w},\{b.h}) last_line=(\{l.x},\{l.y},\{l.w},\{l.h})"
    }
    None => "result=no geometry"
  }
  println(
    "selection-query-probe capture pid=\{pid} wall_ms=\{cap_ms} calls=\{cap_calls} target=\{target is Some(_)} enhanced_ui=\{switched} \{cap_desc}",
  )
  match target {
    Some(t) => {
      let n : Int32 = 5
      let times : Array[Double] = []
      let mut total_s = 0.0
      let mut last_calls : Int32 = 0
      let mut exact_hits : Int32 = 0
      let mut approx_hits : Int32 = 0
      for _ in 0..<n {
        let rt0 = uptime()
        let (rg, rc, _) = t.refresh()
        let dt = uptime() - rt0
        total_s += dt
        times.push(round_ms(dt))
        last_calls = rc
        match rg {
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
  @sys.sp_restore_enhanced_ui()
  @sys.sp_exit(0)
}

///|
fn print_element_hit(label : String, hit : @sys.ElementHit) -> Unit {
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
    "element-probe at \{x},\{y} pids under point: \{@sys.sp_window_pids_at(x, y).map(p => p.to_string()).join(",")}",
  )
  let mut last : @sys.ElementHit? = None
  for t in 0..<tries {
    if t > 0 {
      @Foundation.NSThread::sleep_for_time_interval(0.2)
    }
    let hit = @sys.sp_element_at(x, y, 0.15, pid?)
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
  @sys.sp_restore_enhanced_ui()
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
    stage_theme.val = @ui.Theme::from_name(args[i + 1])
  }
  for arg in args {
    if arg == "--appearance-probe" {
      let app = @AppKit.ns_app()
      ignore(
        app.set_activation_policy(
          @AppKit.NSApplicationActivationPolicy::accessory(),
        ),
      )
      println("effective: \{app.effective_appearance().name()}")
      println("theme: \{@host.system_theme().name()}")
      return
    }
    if arg == "--frame-pacing" {
      run_frame_pacing(@AppKit.ns_app())
      return
    }
    if arg == "--selection-query-probe" {
      let i = args.search(arg).unwrap()
      guard i + 1 < args.length() &&
        parse_positive_pid(args[i + 1]) is Some(pid) else {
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
      let i = args.search(arg).unwrap()
      guard i + 2 < args.length() &&
        parse_coord(args[i + 1]) is Some(x) &&
        parse_coord(args[i + 2]) is Some(y) else {
        @sys.sp_eprintln("--element-at needs X Y")
        @sys.sp_exit(2)
        return
      }
      let pid = match args.search("--pid") {
        Some(j) if j + 1 < args.length() => parse_positive_pid(args[j + 1])
        _ => None
      }
      let tries = match args.search("--tries") {
        Some(j) if j + 1 < args.length() =>
          parse_positive_pid(args[j + 1]).unwrap_or(6)
        _ => 6
      }
      run_element_probe(x, y, pid, tries)
      return
    }
    if arg == "--element-under-pointer" {
      // Read-only: the Accessibility element under the pointer.
      let m = @AppKit.NSEvent::mouse_location()
      let screens = @AppKit.NSScreen::screens()
      let primary : @AppKit.NSScreen? = if screens.len() > 0 {
        screens.get_as(0)
      } else {
        None
      }
      let h = match primary {
        Some(sc) => sc.frame().size.height
        None => 900.0
      }
      run_element_probe(m.x, h - m.y, None, 6)
      return
    }
    if arg == "--selection-rects" {
      // Manual probe of the margin-rail AX query: prints the frontmost app's
      // selection bounding box and last-line rect (top-left screen coords).
      match @sys.sp_selection_geometry() {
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
      @sys.sp_restore_enhanced_ui()
      @sys.sp_exit(0)
      return
    }
    if arg == "--capsule-demo" {
      // Manual probe: the on-screen recording capsule for
      // 4 seconds at the bottom centre of the screen.
      let app = @AppKit.ns_app()
      ignore(
        app.set_activation_policy(
          @AppKit.NSApplicationActivationPolicy::accessory(),
        ),
      )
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
    if arg == "--recording-query-probe" {
      run_recording_query_probe(@AppKit.ns_app())
      return
    }
    if arg == "--margin-demo" {
      // Manual probe: the typing card tied to the frontmost app's selection
      // for 6 seconds: under the passage and following it where the app
      // reports selection bounds, at the pointer where it does not.
      let app = @AppKit.ns_app()
      ignore(
        app.set_activation_policy(
          @AppKit.NSApplicationActivationPolicy::accessory(),
        ),
      )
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
      if @sys.sp_bridge_check() {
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
      // `--live SPEED` plays the file in as a running note session instead,
      // decoding each part as the audio passes its cut; `--live-late SPEED`
      // plays it the same way but decodes everything after the stop. With
      // `--spool PATH` the take spools its audio there, and `--crash-at S`
      // ends the process abruptly S seconds into the audio. `--recover-spool
      // FROM_S` reads PATH as such a spool and decodes it from FROM_S seconds,
      // split at the cuts, as a launch recovers an interrupted take.
      let i = args.search(arg).unwrap()
      guard i + 1 < args.length() else {
        @sys.sp_eprintln(
          "--transcribe-wav needs PATH [MODEL] [--cuts S1,S2,...]",
        )
        @sys.sp_exit(2)
        return
      }
      let mut model : @core.VoiceModel? = None
      let cut_frames : Array[Int32] = []
      let mut live : (Int32, Bool)? = None
      let mut spool = ""
      let mut crash_frame = 0
      let mut recover_from : Int32? = None
      let frames = fn(text : String) {
        let secs = @string.parse_double(text.trim()) catch { _ => 0.0 }
        (secs * 50.0).round().to_int()
      }
      let mut j = i + 2
      while j < args.length() {
        if args[j] == "--spool" && j + 1 < args.length() {
          spool = args[j + 1]
          j += 2
        } else if args[j] == "--crash-at" && j + 1 < args.length() {
          crash_frame = frames(args[j + 1])
          j += 2
        } else if args[j] == "--recover-spool" && j + 1 < args.length() {
          recover_from = Some(frames(args[j + 1]))
          j += 2
        } else if (args[j] == "--live" || args[j] == "--live-late") &&
          j + 1 < args.length() {
          let speed = @string.parse_int(args[j + 1]) catch { _ => 1 }
          live = Some((speed, args[j] == "--live"))
          j += 2
        } else if args[j] == "--cuts" {
          guard j + 1 < args.length() else {
            @sys.sp_eprintln("--cuts needs S1,S2,...")
            @sys.sp_exit(2)
            return
          }
          for piece in args[j + 1].split(",") {
            let secs = @string.parse_double(piece.trim()) catch { _ => 0.0 }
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
      if recover_from is Some(from) {
        let ok = @sys.sp_simulate_recovery(
          args[i + 1],
          config.voice_model.id(),
          from,
          FixedArray::from_array(cut_frames[:]),
        )
        @sys.sp_exit(if ok { 0 } else { 1 })
        return
      }
      if live is Some((speed, early)) {
        let ok = @sys.sp_simulate_session(
          args[i + 1],
          config.voice_model.id(),
          FixedArray::from_array(cut_frames[:]),
          speed~,
          early~,
          spool~,
          crash_frame~,
        )
        @sys.sp_exit(if ok { 0 } else { 1 })
        return
      }
      match
        @sys.sp_transcribe_file(
          args[i + 1],
          config.voice_model.id(),
          FixedArray::from_array(cut_frames[:]),
        ) {
        Ok((heard, parts)) => {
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
    if arg.has_prefix("--integration-smoke") {
      run_integration_smoke(args)
      return
    }
    if arg == "--state-shots" {
      let i = args.search(arg).unwrap()
      guard i + 1 < args.length() else {
        @sys.sp_eprintln("--state-shots needs an output directory")
        @sys.sp_exit(2)
        return
      }
      run_states_stage(@AppKit.ns_app(), Shots(args[i + 1]))
      return
    }
    if arg == "--compare-shots" {
      let i = args.search(arg).unwrap()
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
    if arg == "--film" || arg == "--film-states" {
      let i = args.search(arg).unwrap()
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
    if arg == "--film-demo" {
      let i = args.search("--film-demo").unwrap()
      guard i + 1 < args.length() else {
        @sys.sp_eprintln(
          "--film-demo needs an output base path (writes BASE.svg and/or BASE.mp4, see FILM_FORMATS)",
        )
        @sys.sp_exit(2)
        return
      }
      run_film_demo(@AppKit.ns_app(), args[i + 1])
      return
    }
    if arg == "--ui-smoke" {
      run_ui_smoke(@AppKit.ns_app(), args)
      return
    }
  }
  @sys.sp_eprintln(
    "Usage: smoke [--bridge-check | --integration-smoke | --ui-smoke [--screenshot DIR] | --state-shots DIR | --compare-shots BASE CURR OUT | --film OUT_BASE]",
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
    ..w.with_active_stack(fn(s) { s.push_note(note) }),
    mode: @core.VoicePreview(stack=w.active, index~, preview_id~),
  }
}
