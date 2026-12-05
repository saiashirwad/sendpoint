///|
fn smoke_require(cond : Bool, root : String, message : String) -> Unit {
  if !cond {
    sp_rm_rf(root)
    sp_eprintln("Smoke failed: " + message)
    sp_exit(1)
  }
}

///|
pub fn run_integration_smoke(args : Array[String]) -> Unit {
  if args.length() != 2 || args[1] != "--integration-smoke" {
    sp_eprintln("Invalid integration smoke arguments")
    sp_exit(2)
    return
  }

  let root = match sp_mkdtemp("sendpoint-smoke") {
    Some(r) => r
    None => {
      sp_eprintln("Cannot create smoke directory")
      sp_exit(1)
      ""
    }
  }
  let data_dir = root + "/notes"
  let config_path = root + "/config.toml"
  ignore(sp_mkdir_p(data_dir))

  let seed_notes : Array[@core.Note] = [{ quote: "Seed quote", body: "Seed body" }]
  ignore(
    sp_write_text_atomic(
      stack_path(data_dir, 0),
      @core.stack_document(name="Seed", notes=seed_notes, prompt="Review context:"),
    ),
  )

  let initial_config =
    "[keys]\nnote = \"\"\n[stacks]\n1 = \"Smoke stack\"\n[voice]\nmodel = \"Qwen/Qwen3-ASR-1.7B\"\n"
  ignore(sp_write_text_atomic(config_path, initial_config))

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

  let mut renders = 0
  let pasted : Array[String] = []
  let opened : Array[String] = []
  let mut bound = false
  let started : Array[Int] = []
  let stopped_quotes : Array[(Int, String)] = []
  let mut cancelled = false
  let reloaded_models : Array[String] = []
  let selection_val : Ref[String?] = { val: Some("Selected passage") }

  ctrl.custom_effect_handler = Some(fn(c, effect) {
    match effect {
      @core.Save | @core.SaveConfig => false
      @core.ExpirePreview(_) | @core.ExpireToast(_) => true
      @core.OpenStack(idx) => {
        c.save_stacks()
        opened.push(c.stack_path_in(idx))
        true
      }
      @core.PasteText(text) => {
        pasted.push(text)
        true
      }
      @core.BindKeys => {
        bound = true
        true
      }
      @core.MicStart(take~) => {
        started.push(take)
        true
      }
      @core.MicStop(take~, quote~) => {
        stopped_quotes.push((take, quote))
        true
      }
      @core.MicCancel => {
        cancelled = true
        true
      }
      @core.ReloadVoiceModel(m) => {
        reloaded_models.push(m)
        true
      }
    }
  })

  ctrl.custom_render_handler = Some(fn(_c) { renders += 1 })

  // 1. Launch load (notes + per-stack prompt)
  smoke_require(
    ctrl.world.stacks[0] == seed_notes && ctrl.world.prompts[0] == "Review context:",
    root,
    "launch load notes and prompt",
  )

  // 2. Startup config load
  ctrl.load_config_once()
  smoke_require(
    bound && ctrl.world.config.names[0] == "Smoke stack",
    root,
    "startup config load and key binding",
  )

  // 3. Typing note persists to disk
  ctrl.on_key(0, true, fn() { selection_val.val }, fn() { () })
  ctrl.send(@core.Edit("Typed annotation"))
  ctrl.send(@core.Commit)
  smoke_require(
    load_world_from_disk(data_dir).0.stacks == ctrl.world.stacks,
    root,
    "typed note persisted",
  )

  // 4. Open escape hatch writes heading before opening
  ctrl.send(@core.Open)
  smoke_require(opened == [stack_path(data_dir, 0)], root, "open effect")
  let after_open = sp_read_text_file(stack_path(data_dir, 0)).unwrap_or("")
  smoke_require(after_open.has_prefix("# Smoke stack"), root, "stack heading updated")

  // 5. Paste prepends per-stack prompt, shows PasteToast, and UndoPaste restores
  let expected_paste = @core.export_markdown("Review context:", ctrl.world.stacks[0])
  ctrl.on_key(2, true, fn() { selection_val.val }, fn() { () })
  smoke_require(
    pasted == [expected_paste] &&
    load_world_from_disk(data_dir).0.stacks[0].is_empty() &&
    ctrl.world.paste_archive is Some(_),
    root,
    "paste with prompt, archive, and persisted clear",
  )
  ctrl.send(@core.UndoPaste)
  smoke_require(
    ctrl.world.stacks[0].length() == 2 && ctrl.world.paste_archive is None,
    root,
    "undo paste restores stack",
  )
  ctrl.send(@core.Clear)

  // 6. Hybrid voice: hold >= 250ms stops on release and enters 1.2s VoicePreview
  selection_val.val = None
  ctrl.send(@core.VoiceChanged(@core.Ready))
  let mut speech_fallback = false
  ctrl.on_key(1, true, fn() { selection_val.val }, fn() { speech_fallback = true }, ts_ms=1000L)
  smoke_require(speech_fallback, root, "fallback requested for SpeakDown")
  ctrl.send(@core.Quoted("Fallback speech quote"))
  let take1 = ctrl.world.take
  smoke_require(started == [take1], root, "mic start effect")
  ctrl.on_key(1, false, fn() { selection_val.val }, fn() { () }, ts_ms=1350L)
  smoke_require(
    ctrl.world.mode ==
    @core.Transcribing(@core.Draft::new(quote="Fallback speech quote"), save=true) &&
    stopped_quotes == [(take1, "Fallback speech quote")],
    root,
    "mic stop receives late quote context",
  )
  ctrl.send(@core.Final(take=take1, "Spoken annotation"))
  smoke_require(
    load_world_from_disk(data_dir).0.stacks[0] ==
    [{ quote: "Fallback speech quote", body: "Spoken annotation" }],
    root,
    "final speech persisted with quote",
  )
  // Space edits inline without duplicating
  ctrl.send(@core.EditVoicePreview)
  ctrl.send(@core.Edit("Spoken annotation fixed"))
  ctrl.send(@core.Commit)
  smoke_require(
    ctrl.world.stacks[0] == [{ quote: "Fallback speech quote", body: "Spoken annotation fixed" }],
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
    @core.Recording(@core.Draft::new(quote="Q2"), save=true, latched=true, down_ms=2000L),
    root,
    "short tap latches recording",
  )
  ctrl.on_key(1, true, fn() { selection_val.val }, fn() { () }, ts_ms=2800L)
  ctrl.send(@core.Cancel)
  ctrl.send(@core.Final(take=take2, "Cancelled result"))
  smoke_require(
    cancelled && ctrl.world.stacks[0].length() == 1 && ctrl.world.mode == @core.Idle,
    root,
    "cancelled speech ignored",
  )

  // 8. Native Settings: SetShortcut + SetVoiceModel write config.toml directly
  ctrl.send(@core.SetVoiceModel("Qwen/Qwen3-ASR-0.6B"))
  ctrl.send(@core.SetShortcut(@core.Note, @core.parse_shortcut("ctrl+cmd+n")))
  let saved_cfg = @core.parse_config(sp_read_text_file(config_path).unwrap_or(""))
  smoke_require(
    reloaded_models == ["Qwen/Qwen3-ASR-0.6B"] &&
    saved_cfg.voice_model == "Qwen/Qwen3-ASR-0.6B" &&
    saved_cfg.keys[0] == @core.parse_shortcut("ctrl+cmd+n"),
    root,
    "native settings saved to config.toml",
  )

  // 9. Inline drawer mutations + external Markdown poll
  let external : Array[@core.Note] = [{ quote: "Editor quote", body: "Editor body" }]
  ignore(
    sp_write_text_atomic(
      stack_path(data_dir, 0),
      @core.stack_document(name="External", notes=external, prompt="Disk prompt"),
    ),
  )
  ctrl.poll_stacks()
  smoke_require(
    ctrl.world.stacks[0] == external && ctrl.world.prompts[0] == "Disk prompt",
    root,
    "external Markdown poll loads notes and prompt",
  )

  smoke_require(renders > 10, root, "renders occurred")
  sp_rm_rf(root)
  println(
    "Integration smoke: passed (v2 unified panel, hybrid voice, voice preview, undo paste, native settings, drawer)",
  )
  sp_exit(0)
}

///|
pub fn run_ui_smoke(app : @AppKit.NSApplication, args : Array[String]) -> Unit {
  let mut shot_dir = ""
  let mut temporary_dir = false
  for i = 0; i < args.length(); i = i + 1 {
    if args[i] == "--screenshot" && i + 1 < args.length() {
      shot_dir = args[i + 1]
      break
    }
  }
  if shot_dir.is_empty() {
    shot_dir = sp_mkdtemp("sendpoint-ui-shots").unwrap_or("/tmp")
    temporary_dir = shot_dir != "/tmp"
  } else {
    ignore(sp_mkdir_p(shot_dir))
  }

  ignore(app.set_activation_policy(@AppKit.NSApplicationActivationPolicy::accessory()))

  let panels = Panels::new(
    app,
    on_edit=fn(_s) { () },
    on_commit=fn() { () },
    on_cancel=fn() { () },
  )
  let timers : Array[@Foundation.NSTimer] = []

  let one_shot = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
    0.15,
    false,
    block=fn(_t) {
      let base = @core.World::new()
      let cfg0 = base.config.with_name(0, "Inbox").with_name(1, "Next")

      // 1. Capture + visible detachable excerpt chip & footer stack pills
      let w_draft : @core.World = {
        ..base,
        config: cfg0,
        stacks: [
          [
            { quote: "if next_w.mode != Idle", body: "Check edge case in world.mbt" },
            { quote: "Selection.paste", body: "Restore prior clipboard after Cmd+V" },
          ],
          [],
          [{ quote: "", body: "Benchmark Qwen3-ASR-0.6B warmup" }],
          [],
        ],
        prompts: ["Review context: Please address each note.", "", "", ""],
        active: 0,
        mode: @core.Drafting(
          @core.Draft::new(
            quote="let final_w = if next_w.mode != Idle",
            body="Check edge case in world.mbt",
          ),
        ),
        voice: @core.Ready,
      }
      panels.render(w_draft)
      panels.flush()

      let cs = panels.card_surface()
      let root_fr = cs.frame_by_testid("card-root").unwrap()
      let ed_fr = cs.frame_by_testid("note-editor").unwrap()
      if !(root_fr.w >= 400.0 && root_fr.h >= 120.0) {
        sp_eprintln("UI smoke failed: card-root frame invalid")
        sp_exit(1)
      }
      if !(ed_fr.w > 300.0 && ed_fr.h > 40.0) {
        sp_eprintln("UI smoke failed: note-editor frame invalid")
        sp_exit(1)
      }
      if cs.text_by_testid("stack-pill-name-1") != Some("Inbox") ||
        cs.text_by_testid("stack-pill-count-1") != Some("2") ||
        cs.text_by_testid("excerpt-text") != Some("let final_w = if next_w.mode != Idle") {
        sp_eprintln("UI smoke failed: drafting excerpt or footer pills mismatch")
        sp_exit(1)
      }
      if !cs.capture_window_png(shot_dir + "/card-drafting.png") {
        sp_eprintln("UI smoke failed: capture card-drafting.png")
        sp_exit(1)
      }

      // 1b. Empty draft: ghost text sits on the caret line
      let w_empty : @core.World = {
        ..w_draft,
        mode: @core.Drafting(
          @core.Draft::new(quote="let final_w = if next_w.mode != Idle", body=""),
        ),
      }
      panels.render(w_empty)
      panels.flush()
      if !cs.capture_window_png(shot_dir + "/card-empty.png") {
        sp_eprintln("UI smoke failed: capture card-empty.png")
        sp_exit(1)
      }
      panels.render(w_draft)
      panels.flush()

      // 2. Inline stack drawer unfolded above editor
      let w_drawer : @core.World = { ..w_draft, panel_view: @core.StackDrawer }
      panels.render(w_drawer)
      panels.flush()
      let drawer_root_fr = cs.frame_by_testid("card-root").unwrap()
      if !(drawer_root_fr.h > root_fr.h + 80.0) {
        sp_eprintln("UI smoke failed: drawer did not expand panel upward")
        sp_exit(1)
      }
      if cs.node_by_testid("stack-drawer") is None ||
        cs.text_by_testid("stack-note-quote-0") != Some("if next_w.mode != Idle") {
        sp_eprintln("UI smoke failed: inline stack drawer nodes missing")
        sp_exit(1)
      }
      if !cs.capture_window_png(shot_dir + "/card-drawer.png") {
        sp_eprintln("UI smoke failed: capture card-drawer.png")
        sp_exit(1)
      }

      // 3. Hybrid Voice 1.2s Inline Preview
      let w_preview : @core.World = {
        ..w_draft,
        panel_view: @core.Capture,
        mode: @core.VoicePreview(
          @core.Draft::new(
            quote="",
            body="PasteText restores the prior clipboard and supports Cmd+Z undo.",
          ),
          preview_id=1,
        ),
      }
      panels.render(w_preview)
      panels.flush()
      if cs.node_by_testid("voice-preview-banner") is None {
        sp_eprintln("UI smoke failed: voice-preview-banner missing")
        sp_exit(1)
      }
      if !cs.capture_window_png(shot_dir + "/card-voice-preview.png") {
        sp_eprintln("UI smoke failed: capture card-voice-preview.png")
        sp_exit(1)
      }

      // 4. Safe Paste + ⌘Z Undo Toast
      let w_paste : @core.World = {
        ..w_draft,
        panel_view: @core.Capture,
        mode: @core.PasteToast(
          { stack: 0, notes: w_draft.stacks[0] },
          toast_id=1,
        ),
      }
      panels.render(w_paste)
      panels.flush()
      if cs.node_by_testid("paste-toast-banner") is None {
        sp_eprintln("UI smoke failed: paste-toast-banner missing")
        sp_exit(1)
      }
      if !cs.capture_window_png(shot_dir + "/card-paste-toast.png") {
        sp_eprintln("UI smoke failed: capture card-paste-toast.png")
        sp_exit(1)
      }

      // 4b. Voice take that heard nothing
      let w_notice : @core.World = {
        ..w_draft,
        panel_view: @core.Capture,
        mode: @core.Notice("Nothing recorded", notice_id=1),
      }
      panels.render(w_notice)
      panels.flush()
      if cs.text_by_testid("notice-text") != Some("Nothing recorded") {
        sp_eprintln("UI smoke failed: notice-text missing")
        sp_exit(1)
      }
      if !cs.capture_window_png(shot_dir + "/card-notice.png") {
        sp_eprintln("UI smoke failed: capture card-notice.png")
        sp_exit(1)
      }

      // 5. 4-Control Native Settings
      let w_settings : @core.World = {
        ..w_draft,
        panel_view: @core.Settings,
      }
      panels.render(w_settings)
      panels.flush()
      if cs.node_by_testid("settings-panel") is None ||
        cs.text_by_testid("shortcut-rec-note-label") != Some("⌃⌘N") {
        sp_eprintln("UI smoke failed: settings-panel missing or shortcut label mismatch")
        sp_exit(1)
      }
      if !cs.capture_window_png(shot_dir + "/card-settings.png") {
        sp_eprintln("UI smoke failed: capture card-settings.png")
        sp_exit(1)
      }

      // 5b. Settings while a shortcut is being recorded
      panels.send_card(@ui.CardMsg::ToggleRecordShortcut(@core.Paste))
      panels.flush()
      if cs.text_by_testid("shortcut-rec-paste-label") != Some("Type shortcut…") {
        sp_eprintln("UI smoke failed: shortcut recorder label mismatch")
        sp_exit(1)
      }
      if !cs.capture_window_png(shot_dir + "/card-settings-recording.png") {
        sp_eprintln("UI smoke failed: capture card-settings-recording.png")
        sp_exit(1)
      }
      panels.send_card(@ui.CardMsg::ClearRecordShortcut)
      panels.flush()

      // 5c. Recording: live waveform + red dot + elapsed timer
      let rec_quote = "pub fn Selection::paste(self, text : String) -> Unit"
      let w_rec : @core.World = {
        ..w_draft,
        panel_view: @core.Capture,
        mode: @core.Recording(
          @core.Draft::new(quote=rec_quote, body=""),
          save=true,
          latched=true,
          down_ms=0L,
        ),
      }
      panels.render(w_rec)
      for i = 0; i < 132; i = i + 1 {
        let lvl = ((i * 37 + i / 3 * 11) % 29).to_double() / 29.0
        panels.send_card(@ui.CardMsg::SetLoudness(lvl))
      }
      panels.flush()
      if cs.node_by_testid("voice-wave") is None ||
        cs.text_by_testid("voice-status") != Some("0:04") {
        sp_eprintln("UI smoke failed: recording waveform or timer missing")
        sp_exit(1)
      }
      if !cs.capture_window_png(shot_dir + "/card-recording.png") {
        sp_eprintln("UI smoke failed: capture card-recording.png")
        sp_exit(1)
      }

      // 6. Transcribing state
      let w_trans : @core.World = {
        ..w_draft,
        panel_view: @core.Capture,
        mode: @core.Transcribing(
          @core.Draft::new(quote=rec_quote, body=""),
          save=true,
        ),
      }
      panels.render(w_trans)
      panels.flush()
      if cs.text_by_testid("voice-status") != Some("Transcribing") {
        sp_eprintln("UI smoke failed: transcribing status label missing")
        sp_exit(1)
      }
      if !cs.capture_window_png(shot_dir + "/card-transcribing.png") {
        sp_eprintln("UI smoke failed: capture card-transcribing.png")
        sp_exit(1)
      }

      if temporary_dir {
        sp_rm_rf(shot_dir)
      }
      panels.close()
      println("UI smoke: passed (all 8 unified panel states)")
      sp_exit(0)
    },
  )
  @Foundation.NSRunLoop::main_run_loop().add_timer(
    one_shot,
    for_mode="kCFRunLoopCommonModes",
  )
  timers.push(one_shot)

  let watchdog = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
    8.0,
    false,
    block=fn(_t) {
      sp_eprintln("UI smoke timed out")
      sp_exit(1)
    },
  )
  timers.push(watchdog)

  app.run()
}
