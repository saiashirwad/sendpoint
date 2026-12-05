///|
/// Staged offscreen product demo: a dummy Agent Chat window with the real
/// Sendpoint card floating over it, driven by `@core.step`.

///|
struct StageModel {
  world : @core.World
  pulse : @UiNative.AnimValue
  highlighted : Int32
  pasted_reply : String
  key_hud : String
}

///|
enum StageMsg {
  SetState(@core.World, Int32, String, String)
  Card
}

///|
fn stage_dot(color : String) -> @Ui.ViewNode[StageMsg, @Ui.NoEnv] {
  @UiNative.vstack(width=10.0, height=10.0, class="\{color} rounded-[5px]", [])
}

///|
fn stage_text(
  s : String,
  size : Double,
  color : String,
  weight~ : @UiNative.FontWeight = Regular,
  testid? : String,
) -> @Ui.ViewNode[StageMsg, @Ui.NoEnv] {
  @UiNative.label(s, font_size=size, weight~, class=color, testid?)
}

///|
fn stage_passage(
  text : String,
  selected : Bool,
  testid : String,
) -> @Ui.ViewNode[StageMsg, @Ui.NoEnv] {
  @UiNative.vstack(
    padding=@UiNative.Insets::make(top=5.0, right=8.0, bottom=5.0, left=8.0),
    class=if selected {
      "bg-[#0A84FF45] rounded-[6px] border border-[#0A84FF66]"
    } else {
      "rounded-[6px]"
    },
    testid~,
    [
      stage_text(
        text,
        13.0,
        if selected {
          "text-[#FFFFFF]"
        } else {
          "text-[#D1D1D6]"
        },
      ),
    ],
  )
}

///|
fn stage_chat_backdrop(m : StageModel) -> @Ui.ViewNode[StageMsg, @Ui.NoEnv] {
  let active_count = m.world.active_stack().notes.length()
  let tray_label = if active_count > 0 {
    "✎ 1·\{active_count}"
  } else {
    "✎ 1"
  }
  let p1 = "1. Cache tokens in localStorage so sessions survive reloads without hitting /auth/refresh on every tab."
  let p2 = "2. Retry failed 502 responses up to 3 times with exponential backoff inside the shared fetch wrapper."
  let p3 = "3. Move rate limiting into an in-memory map per worker process so we avoid an extra Redis round-trip."

  let reply_nodes : Array[@Ui.ViewNode[StageMsg, @Ui.NoEnv]] = if m.pasted_reply.is_empty() {
    [stage_text("Reply to agent…", 13.0, "text-[#636366]")]
  } else {
    let lines : Array[@Ui.ViewNode[StageMsg, @Ui.NoEnv]] = []
    for raw in m.pasted_reply.split("\n") {
      let line = raw.to_owned()
      if line.is_empty() {
        lines.push(@UiNative.vstack(height=4.0, []))
      } else if line.has_prefix("> ") {
        lines.push(stage_text(line, 11.5, "text-[#8E8E93]"))
      } else {
        lines.push(stage_text(line, 12.5, "text-[#F2F2F0]", weight=Medium))
      }
    }
    lines
  }

  @UiNative.vstack(grow=true, class="bg-[#111113]", [
    // Window title bar + menu-bar stack counter
    @UiNative.hstack(
      height=36.0,
      spacing=8.0,
      align=Center,
      padding=@UiNative.Insets::make(left=14.0, right=14.0),
      class="bg-[#18181B] border-b border-[#FFFFFF12]",
      [
        stage_dot("bg-[#FF5F56]"),
        stage_dot("bg-[#FFBD2E]"),
        stage_dot("bg-[#27C93F]"),
        @UiNative.vstack(width=6.0, []),
        stage_text(
          "Agent — Auth middleware proposal",
          12.5,
          "text-[#A1A1AA]",
          weight=Medium,
        ),
        @UiNative.spacer(grow=true),
        @UiNative.hstack(
          height=22.0,
          align=Center,
          padding=@UiNative.Insets::make(left=8.0, right=8.0),
          class="bg-[#27272A] rounded-[5px] border border-[#FFFFFF14]",
          testid="stage-tray",
          [stage_text(tray_label, 11.5, "text-[#F2F2F0]", weight=Medium)],
        ),
      ],
    ),
    // Agent message area
    @UiNative.vstack(
      grow=true,
      spacing=8.0,
      padding=@UiNative.Insets::make(
        top=16.0,
        right=22.0,
        bottom=14.0,
        left=22.0,
      ),
      [
        stage_text("Agent", 11.5, "text-[#8E8E93]", weight=Semibold),
        @UiNative.vstack(
          spacing=6.0,
          padding=@UiNative.Insets::make(
            top=12.0,
            right=14.0,
            bottom=12.0,
            left=14.0,
          ),
          class="bg-[#1B1B1E] rounded-[10px] border border-[#FFFFFF10]",
          [
            stage_text(
              "Here is the plan for the auth middleware refactor:",
              13.0,
              "text-[#F2F2F0]",
              weight=Medium,
            ),
            stage_passage(p1, m.highlighted == 1, "passage-1"),
            stage_passage(p2, false, "passage-2"),
            stage_passage(p3, m.highlighted == 2, "passage-3"),
          ],
        ),
        @UiNative.spacer(grow=true),
        // Reply composer at bottom
        @UiNative.vstack(
          min_height=88.0,
          spacing=3.0,
          padding=@UiNative.Insets::make(
            top=10.0,
            right=14.0,
            bottom=10.0,
            left=14.0,
          ),
          class=if m.pasted_reply.is_empty() {
            "bg-[#18181B] rounded-[10px] border border-[#FFFFFF14]"
          } else {
            "bg-[#18181B] rounded-[10px] border border-[#30D15866]"
          },
          testid="chat-composer",
          reply_nodes,
        ),
      ],
    ),
  ])
}

///|
fn stage_view(m : StageModel) -> @Ui.ViewNode[StageMsg, @Ui.NoEnv] {
  let layers : Array[@Ui.ViewNode[StageMsg, @Ui.NoEnv]] = [
    stage_chat_backdrop(m),
  ]

  if m.world.mode != @core.Idle {
    let card_m : @ui.CardModel = {
      world: m.world,
      focus_seq: 0,
      pulse_phase: 0.0,
      loudness: @UiNative.AnimValue::new(0.0),
      pulse: m.pulse,
      recording_action: None,
    }
    let card_node = @ui.card_view(card_m).map(fn(_msg) { StageMsg::Card })
    let radius = match m.world.mode {
      PasteToast(_, ..) => "rounded-[12px]"
      _ => "rounded-[14px]"
    }
    layers.push(
      @UiNative.vstack(
        grow=true,
        align=Center,
        justify=End,
        padding=@UiNative.Insets::make(bottom=24.0),
        [
          @UiNative.vstack(
            width=460.0,
            class="bg-[#1C1C1E] \{radius} border border-[#FFFFFF1F]",
            [card_node],
          ),
        ],
      ),
    )
  }

  if !m.key_hud.is_empty() {
    layers.push(
      @UiNative.vstack(
        grow=true,
        align=End,
        justify=Start,
        padding=@UiNative.Insets::make(top=48.0, right=22.0),
        [
          @UiNative.hstack(
            height=28.0,
            align=Center,
            padding=@UiNative.Insets::make(left=10.0, right=10.0),
            class="bg-[#2C2C2E] rounded-[7px] border border-[#FFFFFF29]",
            testid="key-hud",
            [stage_text(m.key_hud, 13.0, "text-[#F2F2F0]", weight=Semibold)],
          ),
        ],
      ),
    )
  }

  @UiNative.zstack(align=Stretch, grow=true, layers)
}

///|
fn run_film_demo(app : @AppKit.NSApplication, out_base : String) -> Unit {
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::prohibited(),
    ),
  )
  @UiAppKit.set_app_appearance(app, Some(true))

  let w = 760.0
  let h = 490.0
  let rect = @CoreFoundation.CGRect::new(-30000.0, -30000.0, w, h)
  let style = @AppKit.NSWindowStyleMask::borderless()
  let win = @AppKit.NSWindow::alloc().init_with_content_rect(
    rect,
    style_mask=style,
    backing=@AppKit.NSBackingStoreType::buffered(),
    defer_=false,
  )
  win.set_opaque(true)
  win.set_background_color(@AppKit.NSColor::black_color())
  win.set_released_when_closed(false)
  win
  .as_nsappearancecustomization()
  .set_appearance(
    @AppKit.NSAppearance::appearance_named("NSAppearanceNameDarkAqua"),
  )
  win.set_frame(rect, display=true)
  win.set_alpha_value(1.0)
  win.order_front_regardless()

  let surface = @UiAppKit.AppKitSurface::new(win)
  let comp : @Ui.UiComp[Unit, StageModel, StageMsg, @Ui.NoEnv] = @UiNative.component(
    "DemoStage",
    init=fn(ctx) {
      let initial : StageModel = {
        world: { ..@core.World::default(), voice: @core.Ready, },
        pulse: @UiNative.AnimValue::new(1.0),
        highlighted: 0,
        pasted_reply: "",
        key_hud: "",
      }
      ctx.set(initial)
    },
    update=fn(ctx, msg) {
      let cur = ctx.model()
      match msg {
        SetState(world, highlighted, pasted_reply, key_hud) =>
          ctx.set({ ..cur, world, highlighted, pasted_reply, key_hud, })
        Card => ctx.set(cur)
      }
    },
    view=fn(_ctx, m) { stage_view(m) },
  )
  let root = @UiNativeReconciler.mount_root(surface.host_ops(), comp, ())
  root.flush()
  root.relayout()

  let timers = @host.Timers::new()
  timers.after(0.15, fn() {
    let options = @FilmAppKit.Options::from_env() catch {
      err => {
        @sys.sp_eprintln("Film demo failed: \{err}")
        @sys.sp_exit(2)
        @FilmAppKit.Options::default()
      }
    }
    let cam = @FilmAppKit.Camera::new(
      surface,
      title="Sendpoint: select, speak over text, paste all at once",
      options~,
    )

    let render = fn(
      world : @core.World,
      highlighted : Int32,
      pasted : String,
      hud : String,
    ) {
      root.send(SetState(world, highlighted, pasted, hud))
      root.flush()
      root.relayout()
      if win.content_view() is Some(cv) {
        cv.layout_subtree_if_needed()
      }
      win.display_if_needed()
    }
    let shoot = fn(
      name : String,
      world : @core.World,
      highlighted : Int32,
      pasted : String,
      hud : String,
      hold : Double,
    ) {
      render(world, highlighted, pasted, hud)
      cam.snap(name, hold~) catch {
        err => {
          @sys.sp_eprintln("Film demo failed: \{err}")
          @sys.sp_exit(1)
        }
      }
    }
    let point = fn(testid : String, click : Bool) {
      cam.point_at(testid, click~) catch {
        err => {
          @sys.sp_eprintln("Film demo failed: \{err}")
          @sys.sp_exit(1)
        }
      }
    }

    let q1 = "Cache tokens in localStorage so sessions survive reloads"
    let q2 = "Move rate limiting into an in-memory map per worker process"
    let mut world : @core.World = {
      ..@core.World::default(),
      voice: @core.Ready,
    }

    // 1. Reading the agent's proposal
    render(world, 0, "", "")
    point("passage-1", false)
    shoot("Reading agent output", world, 0, "", "", 1.2)

    // 2. Select passage #1 and speak over it (⌘E)
    point("passage-1", true)
    shoot("Select first passage", world, 1, "", "", 0.9)

    let (w_rec1, _) = @core.step(
      world,
      @core.SpeakDown(selection=q1, now_ms=0L),
    )
    let (w_rec1_l, _) = @core.step(w_rec1, @core.SpeakUp(now_ms=80L))
    world = w_rec1_l
    cam.hide_cursor()
    cam.burst(
      2.0,
      30.0,
      i => {
        let lvl = ((i * 37 + i / 3 * 13) % 29).to_double() / 29.0
        world = @core.step(world, @core.MeterTick(lvl)).0
      },
      () => render(world, 1, "", "⌘E"),
    ) catch {
      err => {
        @sys.sp_eprintln("Film demo failed: \{err}")
        @sys.sp_exit(1)
      }
    }
    world = @core.step(world, @core.SpeakStopNow).0
    shoot("Transcribing note 1", world, 1, "", "", 0.8)
    world = @core.step(
        world,
        @core.Final(
          take=world.take,
          "Don't put tokens in localStorage — use an HttpOnly cookie instead.",
        ),
      ).0
    shoot("Saved note 1", world, 1, "", "", 1.2)
    world = @core.step(world, @core.Cancel).0

    // 3. Select passage #2 and speak over it (⌘E)
    render(world, 2, "", "")
    point("passage-3", true)
    shoot("Select second passage", world, 2, "", "", 0.9)

    let (w_rec2, _) = @core.step(
      world,
      @core.SpeakDown(selection=q2, now_ms=0L),
    )
    let (w_rec2_l, _) = @core.step(w_rec2, @core.SpeakUp(now_ms=80L))
    world = w_rec2_l
    cam.hide_cursor()
    cam.burst(
      2.0,
      30.0,
      i => {
        let lvl = ((i * 41 + i / 2 * 9) % 27).to_double() / 27.0
        world = @core.step(world, @core.MeterTick(lvl)).0
      },
      () => render(world, 2, "", "⌘E"),
    ) catch {
      err => {
        @sys.sp_eprintln("Film demo failed: \{err}")
        @sys.sp_exit(1)
      }
    }
    world = @core.step(world, @core.SpeakStopNow).0
    shoot("Transcribing note 2", world, 2, "", "", 0.8)
    world = @core.step(
        world,
        @core.Final(
          take=world.take,
          "Keep Redis for rate limiting — we run multiple pods.",
        ),
      ).0
    shoot("Saved note 2", world, 2, "", "", 1.2)
    world = @core.step(world, @core.Cancel).0

    // 4. Focus the reply box and paste all stacked comments at once (⌃⌘V)
    render(world, 0, "", "")
    point("chat-composer", true)
    shoot("Focus reply box", world, 0, "", "", 0.8)

    let (w_pasted, effects) = @core.step(world, @core.Paste)
    let mut exported = ""
    for eff in effects {
      if eff is @core.PasteText(md) {
        exported = md
      }
    }
    world = w_pasted
    cam.hide_cursor()
    shoot("Paste stack (⌃⌘V)", world, 0, exported, "⌃⌘V", 2.4)

    world = @core.step(world, @core.Cancel).0
    shoot("Ready to send", world, 0, exported, "", 1.8)

    let written = cam.write(out_base) catch {
      err => {
        @sys.sp_eprintln("Film demo failed: \{err}")
        @sys.sp_exit(1)
        []
      }
    }
    win.close()
    println(
      "Film demo: wrote \{written.join(", ")} (\{cam.reel().frames.length()} frames, \{options.fps} fps, \{options.scale}x)",
    )
    @sys.sp_exit(0)
  })
  timers.after(180.0, fn() {
    @sys.sp_eprintln("Film demo timed out")
    @sys.sp_exit(1)
  })
  app.run()
}
