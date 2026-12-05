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
      @core.stack_document(name="Seed", notes=seed_notes),
    ),
  )

  let initial_config =
    "[keys]\nnote = \"\"\n[stacks]\n1 = \"Smoke stack\"\n[export]\npreamble = \"\"\"\nReview context:\nPlease address each note.\n\"\"\"\n[voice]\nmodel = \"Qwen/Qwen3-ASR-1.7B\"\n"
  ignore(sp_write_text_atomic(config_path, initial_config))

  let (world, stack_files) = load_world_from_disk(data_dir)
  let ctrl : AppController = {
    world,
    data_dir,
    config_path,
    stack_files,
    config_mtime: -2L,
    key_problems: [],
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
      @core.Save | @core.ExpireReadout(_) => false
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

  // 1. Launch load
  smoke_require(ctrl.world.stacks[0] == seed_notes, root, "launch load")

  // 2. Config poll + multiline preamble + key rebind
  ctrl.poll_config()
  smoke_require(
    bound &&
    ctrl.world.config.names[0] == "Smoke stack" &&
    ctrl.world.config.preamble == "Review context:\nPlease address each note.",
    root,
    "config poll, preamble, and key binding",
  )

  // 3. Typing note persists to disk WITHOUT preamble inside stack-1.md
  ctrl.on_key(0, true, fn() { selection_val.val }, fn() { () })
  ctrl.send(@core.Edit("Typed annotation"))
  ctrl.send(@core.Commit)
  let disk_after_commit = sp_read_text_file(stack_path(data_dir, 0)).unwrap_or("")
  smoke_require(
    !disk_after_commit.contains("Review context:"),
    root,
    "stack file must exclude export preamble",
  )
  smoke_require(
    load_world_from_disk(data_dir).0.stacks == ctrl.world.stacks,
    root,
    "typed note persisted",
  )

  // 4. Open writes stack heading before opening
  ctrl.on_key(3, true, fn() { selection_val.val }, fn() { () })
  smoke_require(
    opened == [stack_path(data_dir, 0)] && disk_after_commit.has_prefix("# "),
    root,
    "open effect",
  )
  let after_open = sp_read_text_file(stack_path(data_dir, 0)).unwrap_or("")
  smoke_require(after_open.has_prefix("# Smoke stack"), root, "stack heading updated")

  // 5. Paste prepends preamble ONLY at export time and clears disk stack
  let expected_paste = @core.export_markdown(ctrl.world.config.preamble, ctrl.world.stacks[0])
  smoke_require(
    expected_paste.has_prefix("Review context:\nPlease address each note.\n\n"),
    root,
    "export_markdown preamble",
  )
  ctrl.on_key(2, true, fn() { selection_val.val }, fn() { () })
  smoke_require(
    pasted == [expected_paste] && load_world_from_disk(data_dir).0.stacks[0].is_empty(),
    root,
    "paste and persisted clear",
  )

  // 6. Late selection fallback on Note
  selection_val.val = None
  let mut fallback_requested = false
  ctrl.on_key(0, true, fn() { selection_val.val }, fn() { fallback_requested = true })
  smoke_require(fallback_requested, root, "fallback triggered for Note")
  ctrl.send(@core.Quoted("Fallback passage"))
  smoke_require(
    ctrl.world.mode == @core.Drafting(@core.Draft::new(quote="Fallback passage")),
    root,
    "selection fallback Quoted",
  )
  ctrl.send(@core.Cancel)

  // 7. Batch Qwen3-ASR flow with late fallback quote forwarded into MicStop
  ctrl.send(@core.VoiceChanged(@core.Ready))
  let mut speech_fallback = false
  ctrl.on_key(1, true, fn() { selection_val.val }, fn() { speech_fallback = true })
  smoke_require(speech_fallback, root, "fallback requested for SpeakDown")
  ctrl.send(@core.Quoted("Fallback speech quote"))
  let take1 = ctrl.world.take
  smoke_require(started == [take1], root, "mic start effect")
  ctrl.on_key(1, false, fn() { selection_val.val }, fn() { () })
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

  // 8. Cancel during Transcribing emits MicCancel and ignores stale Final
  selection_val.val = Some("Q2")
  ctrl.on_key(1, true, fn() { selection_val.val }, fn() { () })
  let take2 = ctrl.world.take
  ctrl.on_key(1, false, fn() { selection_val.val }, fn() { () })
  ctrl.send(@core.Cancel)
  ctrl.send(@core.Final(take=take2, "Cancelled result"))
  smoke_require(
    cancelled && ctrl.world.stacks[0].length() == 1 && ctrl.world.mode == @core.Idle,
    root,
    "cancelled speech ignored",
  )

  // 9. Config voice model reload effect
  let updated_cfg = "[voice]\nmodel = \"Qwen/Qwen3-ASR-0.6B\"\n"
  ignore(sp_write_text_atomic(config_path, updated_cfg))
  ctrl.config_mtime = -3L
  ctrl.poll_config()
  smoke_require(
    reloaded_models == ["Qwen/Qwen3-ASR-0.6B"],
    root,
    "ReloadVoiceModel emitted on voice.model change",
  )

  // 10. External Markdown poll
  let external : Array[@core.Note] = [{ quote: "Editor quote", body: "Editor body" }]
  ignore(
    sp_write_text_atomic(
      stack_path(data_dir, 0),
      @core.stack_document(name="External", notes=external),
    ),
  )
  ctrl.poll_stacks()
  smoke_require(ctrl.world.stacks[0] == external, root, "external Markdown poll")

  // 11. Real 0.7s ExpireReadout NSTimer on NSRunLoop
  ctrl.on_key(6, true, fn() { selection_val.val }, fn() { () })
  smoke_require(
    ctrl.world.active == 1 && ctrl.world.readout is Some(_),
    root,
    "stack shortcut readout shown",
  )

  let app = @AppKit.ns_app()
  let verify_timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
    0.85,
    false,
    block=fn(_t) {
      smoke_require(ctrl.world.readout is None, root, "real readout timer expiry")
      smoke_require(renders > 10, root, "renders occurred")
      smoke_require(
        load_world_from_disk(data_dir).0.stacks == ctrl.world.stacks,
        root,
        "final disk state matches",
      )
      sp_rm_rf(root)
      println(
        "Integration smoke: passed (isolated storage, config, preamble, selection, qwen3-asr, effects, polling, timer)",
      )
      sp_exit(0)
    },
  )
  @Foundation.NSRunLoop::main_run_loop().add_timer(
    verify_timer,
    for_mode="kCFRunLoopCommonModes",
  )
  ctrl.timers.push(verify_timer)

  let watchdog = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
    8.0,
    false,
    block=fn(_t) { smoke_require(false, root, "integration smoke timed out") },
  )
  ctrl.timers.push(watchdog)

  app.run()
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

      // 1. Drafting state with selection tether
      let w_draft : @core.World = {
        ..base,
        config: cfg0,
        stacks: [
          [{ quote: "N1", body: "B1" }, { quote: "N2", body: "B2" }],
          [],
          [],
          [],
        ],
        active: 0,
        mode: @core.Drafting(
          @core.Draft::new(
            quote="Four words selected here",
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
      if !(root_fr.w >= 400.0 && root_fr.h >= 100.0) {
        sp_eprintln("UI smoke failed: card-root frame invalid")
        sp_exit(1)
      }
      if !(ed_fr.w > 300.0 && ed_fr.h > 40.0) {
        sp_eprintln("UI smoke failed: note-editor frame invalid")
        sp_exit(1)
      }
      if cs.text_by_testid("stack-name") != Some("Inbox") ||
        cs.text_by_testid("stack-count") != Some("2") ||
        cs.text_by_testid("quote-tether") != Some("4 words selected") {
        sp_eprintln("UI smoke failed: drafting footer labels mismatch")
        sp_exit(1)
      }
      if !cs.capture_window_png(shot_dir + "/card-drafting.png") {
        sp_eprintln("UI smoke failed: capture card-drafting.png")
        sp_exit(1)
      }

      // 2. Transcribing state with voice-status label
      let w_trans : @core.World = {
        ..w_draft,
        mode: @core.Transcribing(
          @core.Draft::new(quote="Four words selected here", body=""),
          save=true,
        ),
      }
      panels.render(w_trans)
      panels.flush()
      if cs.text_by_testid("voice-status") != Some("Transcribing…") {
        sp_eprintln("UI smoke failed: transcribing status label missing")
        sp_exit(1)
      }
      if !cs.capture_window_png(shot_dir + "/card-transcribing.png") {
        sp_eprintln("UI smoke failed: capture card-transcribing.png")
        sp_exit(1)
      }

      // 3. Readout state
      let w_readout : @core.World = {
        ..base,
        config: cfg0,
        stacks: [
          [],
          [
            { quote: "Q1", body: "B1" },
            { quote: "Q2", body: "B2" },
            { quote: "Q3", body: "B3" },
          ],
          [],
          [],
        ],
        active: 1,
        mode: @core.Idle,
        readout: Some(1),
      }
      panels.render(w_readout)
      panels.flush()

      let rs = panels.readout_surface()
      let rf = rs.frame_by_testid("readout-root").unwrap()
      if !(rf.w > 150.0 && rf.h >= 48.0) {
        sp_eprintln("UI smoke failed: readout-root frame invalid")
        sp_exit(1)
      }
      if rs.text_by_testid("readout-number") != Some("2") ||
        rs.text_by_testid("readout-name") != Some("Next") ||
        rs.text_by_testid("readout-count") != Some("3 notes") {
        sp_eprintln("UI smoke failed: readout labels mismatch")
        sp_exit(1)
      }
      if !rs.capture_window_png(shot_dir + "/readout.png") {
        sp_eprintln("UI smoke failed: capture readout.png")
        sp_exit(1)
      }

      if temporary_dir {
        sp_rm_rf(shot_dir)
      }
      panels.close()
      println("UI smoke: passed")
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
