///|
/// Standalone smoke-test and Retina screenshot runner (excluded from prod binary).

///|

///|
#borrow(dir)
extern "C" fn cc_sp_compose_all_screens(dir : Bytes) -> Unit = "mbt_sp_compose_all_screens"

///|
struct MockHost {
  mut renders : Int32
  pasted : Array[String]
  copied : Array[String]
  mut editable_focused : Bool
  opened : Array[String]
  mut bound : Bool
  started : Array[Int32]
  stopped_quotes : Array[(Int32, String)]
  mut cancelled : Bool
  mut annotate_started : Int32
  mut annotate_ended : Int32
  reloaded_models : Array[String]
}

///|
fn MockHost::new() -> MockHost {
  {
    renders: 0,
    pasted: [],
    copied: [],
    editable_focused: true,
    opened: [],
    bound: false,
    started: [],
    stopped_quotes: [],
    cancelled: false,
    annotate_started: 0,
    annotate_ended: 0,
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
impl @host.Host for MockHost with fn mic_stop(self, take, quote) {
  self.stopped_quotes.push((take, quote))
}

///|
impl @host.Host for MockHost with fn mic_cancel(self) {
  self.cancelled = true
}

///|
impl @host.Host for MockHost with fn annotate_begin(self) {
  self.annotate_started += 1
}

///|
impl @host.Host for MockHost with fn annotate_key(_self, _down) {
  ()
}

///|
impl @host.Host for MockHost with fn annotate_end(self) {
  self.annotate_ended += 1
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
impl @host.Host for MockHost with fn open_file(self, path) {
  self.opened.push(path)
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
    @core.Note::new(quote="Seed quote", body="Seed body"),
  ]
  @host.write_text_atomic(
    @host.stack_path(data_dir, sid(0)),
    @core.stack_document(name="Queue", notes=seed_notes),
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
  ctrl.on_key(0, true, fn() { selection_val.val }, fn() { () })
  ctrl.send(@core.Edit("Typed annotation"))
  ctrl.send(@core.Commit)
  smoke_require(
    @host.load_world_from_disk(data_dir).0.stack(sid(0)).notes ==
    ctrl.world.stack(sid(0)).notes,
    root,
    "typed note persisted",
  )

  // 4. Unfocused Paste keeps queue intact and copies to clipboard
  mock.editable_focused = false
  let expected_paste = @core.export_markdown(ctrl.world.stack(sid(0)).notes)
  ctrl.on_key(2, true, fn() { selection_val.val }, fn() { () })
  smoke_require(
    mock.copied == [expected_paste] &&
    ctrl.world.stack(sid(0)).notes.length() == 2,
    root,
    "unfocused paste copies without clearing queue",
  )
  mock.editable_focused = true

  // 5. Focused Paste shows PasteToast, and UndoPaste restores
  ctrl.on_key(2, true, fn() { selection_val.val }, fn() { () })
  smoke_require(
    mock.pasted == [expected_paste] &&
    @host.load_world_from_disk(data_dir).0.stack(sid(0)).notes.is_empty() &&
    ctrl.world.paste_archive is Some(_),
    root,
    "paste with archive and persisted clear",
  )
  ctrl.send(@core.UndoPaste)
  smoke_require(
    ctrl.world.stack(sid(0)).notes.length() == 2 &&
    ctrl.world.paste_archive is None,
    root,
    "undo paste restores queue",
  )
  ctrl.send(@core.Clear)
  smoke_require(
    ctrl.world.mode is @core.PasteToast(_, ..) &&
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
    1,
    true,
    fn() { selection_val.val },
    fn() { speech_fallback = true },
    ts_ms=1000L,
  )
  smoke_require(speech_fallback, root, "fallback requested for SpeakDown")
  ctrl.send(@core.Quoted("Fallback speech quote"))
  let take1 = ctrl.world.take
  smoke_require(mock.started == [take1], root, "mic start effect")
  ctrl.on_key(1, false, fn() { selection_val.val }, fn() { () }, ts_ms=1350L)
  smoke_require(
    ctrl.world.mode ==
    @core.Transcribing(
      @core.Draft::new(quote="Fallback speech quote"),
      save=true,
    ) &&
    mock.stopped_quotes == [(take1, "Fallback speech quote")],
    root,
    "mic stop receives late quote context",
  )
  ctrl.send(@core.Final(take=take1, "Spoken annotation"))
  smoke_require(
    @host.load_world_from_disk(data_dir).0.stack(sid(0)).notes ==
    [@core.Note::new(quote="Fallback speech quote", body="Spoken annotation")],
    root,
    "final speech persisted with quote",
  )
  ctrl.send(@core.EditVoicePreview)
  ctrl.send(@core.Edit("Spoken annotation fixed"))
  ctrl.send(@core.Commit)
  smoke_require(
    ctrl.world.stack(sid(0)).notes ==
    [
      @core.Note::new(
        quote="Fallback speech quote",
        body="Spoken annotation fixed",
      ),
    ],
    root,
    "EditVoicePreview updates saved note without duplicating",
  )

  // 7. Hybrid voice: tap < 250ms latches until second tap
  selection_val.val = Some("Q2")
  ctrl.on_key(1, true, fn() { selection_val.val }, fn() { () }, ts_ms=2000L)
  ctrl.on_key(1, false, fn() { selection_val.val }, fn() { () }, ts_ms=2100L)
  let take2 = ctrl.world.take
  smoke_require(
    ctrl.world.mode ==
    @core.Recording(
      @core.Draft::new(quote="Q2"),
      save=true,
      latched=true,
      down_ms=2000L,
    ),
    root,
    "short tap latches recording",
  )
  ctrl.on_key(1, true, fn() { selection_val.val }, fn() { () }, ts_ms=2800L)
  ctrl.send(@core.Cancel)
  ctrl.send(@core.Final(take=take2, "Cancelled result"))
  smoke_require(
    mock.cancelled &&
    ctrl.world.stack(sid(0)).notes.length() == 1 &&
    ctrl.world.mode == @core.Idle,
    root,
    "cancelled speech ignored",
  )

  // 7b. Screen annotation: hotkey starts overlay + mic, cancel cleans up,
  // finish transcribes and persists markdown image note.
  ctrl.on_key(3, true, fn() { selection_val.val }, fn() { () }, ts_ms=3000L)
  smoke_require(
    mock.annotate_started == 1 &&
    ctrl.world.mode == @core.Annotating(recording=true),
    root,
    "annotate hotkey starts overlay and mic",
  )
  ctrl.send(@core.Cancel)
  smoke_require(
    mock.annotate_ended == 1 && ctrl.world.mode == @core.Idle,
    root,
    "annotate cancel closes overlay",
  )
  ctrl.send(@core.AnnotateStart)
  let take3 = ctrl.world.take
  ctrl.send(@core.AnnotateFinish(image_path="/tmp/smoke-shot.png"))
  ctrl.send(@core.Final(take=take3, "Check alignment"))
  smoke_require(
    ctrl.world.stack(sid(0)).notes.length() == 2 &&
    ctrl.world.stack(sid(0)).notes[1] ==
    @core.Note::new(body="Check alignment", frames=[
      @core.Frame::new(path="/tmp/smoke-shot.png"),
    ]) &&
    ctrl.world.mode is @core.VoicePreview(_, ..),
    root,
    "annotate finish + speech persists typed frame and shows VoicePreview",
  )
  ctrl.send(@core.DeleteNote(index=1))
  ctrl.send(@core.Cancel)

  // 8. Native Settings: SetShortcut + SetVoiceModel write config.toml directly
  let expected_note_opt : @core.Shortcut? = Some(
    @core.Shortcut::parse("ctrl+cmd+n"),
  ) catch {
    _ => None
  }
  ctrl.send(@core.SetVoiceModel("qwen3-asr-0.6b-int8"))
  ctrl.send(@core.SetShortcut(@core.Note, expected_note_opt))
  let (saved_cfg, _) = @core.parse_config(
    @host.read_text_file(config_path).unwrap_or(""),
  )
  smoke_require(
    mock.reloaded_models == ["qwen3-asr-0.6b-int8"] &&
    saved_cfg.voice_model == "qwen3-asr-0.6b-int8" &&
    saved_cfg.keys[0] == expected_note_opt,
    root,
    "native settings saved to config.toml",
  )

  smoke_require(mock.renders > 10, root, "renders occurred")
  @host.rm_rf(root)
  println(
    "Integration smoke: passed (clean-slate unified panel, hybrid voice, voice preview, undo paste, native settings)",
  )
  @sys.sp_exit(0)
}

///|
/// Sample world shared by the UI smoke and the film storyboard.
fn smoke_base_world() -> @core.World {
  @core.World::default().with_stack(sid(0), fn(s) {
    {
      ..s,
      notes: [
        @core.Note::new(
          quote="if next_w.mode != Idle",
          body="Check edge case in world.mbt",
        ),
        @core.Note::new(
          quote="Selection.paste",
          body="Restore prior clipboard after Cmd+V",
        ),
      ],
    }
  })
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

  let panels = @host.Panels::new(app, emit=fn(_out) { () }, offscreen=true)
  // Shots and films show the shortcut hints, as with the pointer on the card.
  panels.send_card(@ui.CardMsg::SetHintsVisible(true))
  let timers = @host.Timers::new()

  timers.after(0.15, fn() {
    let base = smoke_base_world()

    let w_draft : @core.World = {
      ..base,
      mode: @core.Drafting(
        @core.Draft::new(
          quote="let final_w = if next_w.mode != Idle",
          body="Check edge case in world.mbt",
        ),
        queue_open=false,
        view=Capture,
      ),
      voice: @core.Ready,
    }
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
    let root_fr = cs.frame_by_testid("card-root").unwrap()
    let ed_fr = cs.frame_by_testid("note-editor").unwrap()
    if !(root_fr.w >= 400.0 && root_fr.h >= 120.0) {
      @sys.sp_eprintln("UI smoke failed: card-root frame invalid")
      @sys.sp_exit(1)
    }
    if !(ed_fr.w > 300.0 && ed_fr.h > 40.0) {
      @sys.sp_eprintln("UI smoke failed: note-editor frame invalid")
      @sys.sp_exit(1)
    }
    if cs.text_by_testid("queue-pill-label") != Some("2 notes") ||
      cs.text_by_testid("excerpt-text") !=
      Some("let final_w = if next_w.mode != Idle") {
      @sys.sp_eprintln(
        "UI smoke failed: drafting excerpt or queue pill mismatch",
      )
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-drafting.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-drafting.png")
      @sys.sp_exit(1)
    }

    let w_empty : @core.World = {
      ..w_draft,
      mode: @core.Drafting(
        @core.Draft::new(quote="let final_w = if next_w.mode != Idle", body=""),
        queue_open=false,
        view=Capture,
      ),
    }
    panels.render(w_empty)
    panels.flush()
    if !cs.capture_window_png("\{shot_dir}/card-empty.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-empty.png")
      @sys.sp_exit(1)
    }
    panels.render(w_draft)
    panels.flush()

    let w_drawer_base = w_draft.with_active_stack(fn(s) {
      s.push_note(
        @core.Note::new(
          body="Keep retries at 2 max and align the footer pill.",
          frames=[
            @core.Frame::new(
              path="\{shot_dir}/card-drafting.png",
              elapsed="0:00",
              label="start",
            ),
            @core.Frame::new(
              path="\{shot_dir}/card-drafting.png",
              elapsed="0:02",
              label="marked",
            ),
            @core.Frame::new(
              path="\{shot_dir}/card-drafting.png",
              elapsed="0:04",
              label="marked",
            ),
            @core.Frame::new(
              path="\{shot_dir}/card-drafting.png",
              elapsed="0:06",
              label="clicked",
            ),
            @core.Frame::new(
              path="\{shot_dir}/card-drafting.png",
              elapsed="0:09",
              label="marked",
            ),
          ],
          contact_sheet="\{shot_dir}/card-drafting.png",
        ),
      )
    })
    let w_drawer : @core.World = {
      ..w_drawer_base,
      mode: @core.Drafting(
        @core.Draft::new(
          quote="let final_w = if next_w.mode != Idle",
          body="Check edge case in world.mbt",
        ),
        queue_open=true,
        view=Capture,
      ),
    }
    panels.render(w_drawer)
    panels.flush()
    let drawer_root_fr = cs.frame_by_testid("card-root").unwrap()
    if !(drawer_root_fr.h > root_fr.h + 40.0) {
      @sys.sp_eprintln("UI smoke failed: drawer did not expand panel upward")
      @sys.sp_exit(1)
    }
    if cs.node_by_testid("stack-drawer") is None ||
      cs.node_by_testid("drawer-paste-btn") is None ||
      cs.node_by_testid("note-editor") is None ||
      cs.node_by_testid("stack-note-strip-2") is None ||
      cs.node_by_testid("stack-note-thumb-2-4") is None ||
      cs.text_by_testid("stack-note-quote-0") != Some("if next_w.mode != Idle") {
      @sys.sp_eprintln("UI smoke failed: unified queue drawer nodes missing")
      @sys.sp_exit(1)
    }
    if cs.frame_by_testid("stack-note-thumb-2-0") is Some(tfr) {
      if tfr.h > 64.0 || tfr.w > 112.0 {
        @sys.sp_eprintln(
          "UI smoke failed: thumb frame overflowed (\{tfr.w}x\{tfr.h})",
        )
        @sys.sp_exit(1)
      }
    }
    if !cs.capture_window_png("\{shot_dir}/card-drawer.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-drawer.png")
      @sys.sp_exit(1)
    }

    let w_preview : @core.World = {
      ..w_draft,
      mode: @core.VoicePreview(
        @core.Note::new(
          body="PasteText restores the prior clipboard and supports Cmd+Z undo.",
        ),
        preview_id=1,
      ),
    }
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

    let w_paste : @core.World = {
      ..w_draft,
      mode: @core.PasteToast(
        { stack: sid(0), notes: w_draft.stack(sid(0)).notes, cleared: false, },
        toast_id=1,
      ),
    }
    panels.render(w_paste)
    panels.flush()
    if cs.node_by_testid("paste-toast-banner") is None {
      @sys.sp_eprintln("UI smoke failed: paste-toast-banner missing")
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-paste-toast.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-paste-toast.png")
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
        @core.Draft::new(quote="", body=""),
        queue_open=false,
        view=Settings,
      ),
    }
    panels.render(w_settings)
    panels.flush()
    if cs.node_by_testid("settings-panel") is None ||
      cs.text_by_testid("shortcut-rec-note-label") != Some("⌃⌘N") {
      @sys.sp_eprintln(
        "UI smoke failed: settings-panel missing or shortcut label mismatch",
      )
      @sys.sp_exit(1)
    }
    if !cs.capture_window_png("\{shot_dir}/card-settings.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-settings.png")
      @sys.sp_exit(1)
    }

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
        @core.Draft::new(quote=rec_quote, body=""),
        save=true,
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
        @core.Draft::new(quote=rec_quote, body=""),
        save=true,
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
        @core.Draft::new(quote=rec_quote, body=""),
        save=true,
      ),
    }
    panels.render(w_setup)
    panels.flush()
    if !cs.capture_window_png("\{shot_dir}/card-voice-setup.png") {
      @sys.sp_eprintln("UI smoke failed: capture card-voice-setup.png")
      @sys.sp_exit(1)
    }

    if temporary_dir {
      @host.rm_rf(shot_dir)
    } else {
      cc_sp_compose_all_screens(@utf8.encode("\{shot_dir}\u{00}"))
      println("All screens sheet: \{shot_dir}/all-screens.png")
    }
    panels.close()
    println("UI smoke: passed (all 8 unified panel states)")
    @sys.sp_exit(0)
  })

  timers.after(8.0, fn() {
    @sys.sp_eprintln("UI smoke timed out")
    @sys.sp_exit(1)
  })

  app.run()
}

///|
fn run_film(app : @AppKit.NSApplication, out_base : String) -> Unit {
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::accessory(),
    ),
  )
  let panels = @host.Panels::new(app, emit=fn(_out) { () }, offscreen=true)
  // Shots and films show the shortcut hints, as with the pointer on the card.
  panels.send_card(@ui.CardMsg::SetHintsVisible(true))
  let timers = @host.Timers::new()
  timers.after(0.15, fn() {
    let base = smoke_base_world()
    let quote = "pub fn Selection::paste(self, text : String) -> Unit"
    let drafting = fn(body : String) -> @core.World {
      {
        ..base,
        mode: @core.Drafting(
          @core.Draft::new(quote~, body~),
          queue_open=false,
          view=Capture,
        ),
        voice: @core.Ready,
      }
    }
    // Defaults, overlaid with FILM_FPS, FILM_SCALE, FILM_SVG_BURST,
    // FILM_FORMATS, FILM_MP4_BG, FILM_MP4_CRF (see the mbt-film README).
    let options = @FilmAppKit.Options::from_env() catch {
      err => {
        @sys.sp_eprintln("Film failed: \{err}")
        @sys.sp_exit(2)
        @FilmAppKit.Options::default()
      }
    }
    let cam = @FilmAppKit.Camera::new(
      panels.card_surface(),
      title="Sendpoint: note, dictate, paste",
      options~,
    )
    // Render `w` and take one frame (hard cut, fade=0.0, no crossfade ghosting).
    let shoot = fn(name : String, w : @core.World, hold : Double) {
      panels.render(w)
      panels.flush()
      cam.snap(name, hold~, fade=0.0) catch {
        err => {
          @sys.sp_eprintln("Film failed: \{err}")
          @sys.sp_exit(1)
        }
      }
    }
    let point = fn(testid : String, click : Bool) {
      cam.point_at(testid, click~) catch {
        err => {
          @sys.sp_eprintln("Film failed: \{err}")
          @sys.sp_exit(1)
        }
      }
    }

    // The pill and editor only exist once the world is rendered.
    panels.render(drafting(""))
    panels.flush()
    point("queue-pill", false)
    shoot("Empty card", drafting(""), 1.4)
    panels.render(drafting("Restore the clipboard after Cmd+V"))
    panels.flush()
    point("note-editor", true)
    shoot("Typing a note", drafting("Restore the clipboard after Cmd+V"), 1.6)
    cam.hide_cursor()
    shoot(
      "Voice setup downloading",
      {
        ..base,
        voice: @core.Downloading(42),
        mode: @core.VoiceSetup(@core.Draft::new(quote~, body=""), save=true),
      },
      1.4,
    )
    shoot(
      "Voice setup error",
      {
        ..base,
        voice: @core.Unavailable("Microphone access denied"),
        mode: @core.VoiceSetup(@core.Draft::new(quote="", body=""), save=true),
      },
      1.4,
    )
    let mut w_rec : @core.World = {
      ..drafting(""),
      mode: @core.Recording(
        @core.Draft::new(quote~, body=""),
        save=true,
        latched=true,
        down_ms=0L,
      ),
    }
    // 2.6 s of simulated time. The app's meter steps at 30 Hz whatever the
    // video fps; the SVG keeps a few samples of it, the MP4 every frame.
    cam.burst(
      2.6,
      30.0,
      i => {
        let lvl = ((i * 37 + i / 3 * 11) % 29).to_double() / 29.0
        w_rec = @core.step(w_rec, @core.MeterTick(lvl)).0
      },
      () => {
        panels.render(w_rec)
        panels.flush()
      },
    ) catch {
      err => {
        @sys.sp_eprintln("Film failed: \{err}")
        @sys.sp_exit(1)
      }
    }
    shoot(
      "Transcribing",
      {
        ..w_rec,
        mode: @core.Transcribing(@core.Draft::new(quote~, body=""), save=true),
      },
      1.2,
    )
    shoot(
      "Voice preview",
      {
        ..drafting(""),
        mode: @core.VoicePreview(
          @core.Note::new(
            body="PasteText restores the prior clipboard and supports Cmd+Z undo.",
          ),
          preview_id=1,
        ),
      },
      1.4,
    )
    shoot(
      "Stack drawer",
      {
        ..base,
        voice: @core.Ready,
        mode: @core.Drafting(
          @core.Draft::new(quote="", body=""),
          queue_open=true,
          view=Capture,
        ),
      },
      1.6,
    )
    shoot(
      "Pasted",
      {
        ..drafting(""),
        mode: @core.PasteToast(
          { stack: sid(0), notes: base.stack(sid(0)).notes, cleared: false, },
          toast_id=1,
        ),
      },
      1.4,
    )
    shoot(
      "Settings",
      {
        ..base,
        voice: @core.Ready,
        mode: @core.Drafting(
          @core.Draft::new(quote="", body=""),
          queue_open=false,
          view=Settings,
        ),
      },
      1.6,
    )

    let written = cam.write(out_base) catch {
      err => {
        @sys.sp_eprintln("Film failed: \{err}")
        @sys.sp_exit(1)
        []
      }
    }
    panels.close()
    println(
      "Film: wrote \{written.join(", ")} (\{cam.reel().frames.length()} frames, \{options.fps} fps, \{options.scale}x)",
    )
    @sys.sp_exit(0)
  })
  timers.after(180.0, fn() {
    @sys.sp_eprintln("Film timed out")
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
fn main {
  let args = @env.args()
  for arg in args {
    if arg == "--frame-pacing" {
      run_frame_pacing(@AppKit.ns_app())
      return
    }
    if arg == "--selection-rects" {
      // Manual probe of the margin-rail AX query: prints the frontmost app's
      // selection rects (top-left screen coords), one per line.
      let rects = @sys.sp_selection_line_rects()
      println("selection rects: \{rects.length()}")
      for r in rects {
        println("\{r.0} \{r.1} \{r.2} \{r.3}")
      }
      @sys.sp_exit(0)
      return
    }
    if arg == "--rail-demo" {
      // Manual probe: show the margin rail beside the frontmost app's
      // selection for 4 seconds.
      let app = @AppKit.ns_app()
      ignore(
        app.set_activation_policy(
          @AppKit.NSApplicationActivationPolicy::accessory(),
        ),
      )
      let timers = @host.Timers::new()
      let rail = @host.SelectionRail::new(timers)
      rail.capture()
      println("rail rects: \{rail.has_rects()}")
      rail.set_visible(true, false)
      rail.set_halo(0.5)
      timers.after(4.0, fn() { @sys.sp_exit(0) })
      app.run()
      return
    }
    if arg == "--capsule-demo" {
      // Manual probe: the on-screen recording capsule (glow included) for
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
          @core.Draft::new(quote="two\nlines", body=""),
          save=true,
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
    if arg.has_prefix("--integration-smoke") {
      run_integration_smoke(args)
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
      run_film(@AppKit.ns_app(), args[i + 1])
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
    "Usage: smoke [--bridge-check | --integration-smoke | --ui-smoke [--screenshot DIR] | --film OUT_BASE]",
  )
  @sys.sp_exit(2)
}
