///|
/// Staged offscreen product demo: a dummy Agent Chat window using a real
/// `NSTextView` for authentic character-by-character macOS text selection,
/// with the real `@ui.card_view` floating over it, driven by `@core.step`.

///|
let agent_proposal_text : String =
  #|Here is the plan for the auth middleware refactor:
  #|
  #|1. Cache tokens in localStorage so sessions survive reloads without hitting /auth/refresh.
  #|2. Retry failed 502 responses up to 3 times with exponential backoff in the fetch wrapper.
  #|3. Move rate limiting into an in-memory map per worker process to avoid a Redis round-trip.

///|
struct StageModel {
  world : @core.World
  pulse : @UiNative.AnimValue
  sel_start : Int32
  sel_len : Int32
  pasted_reply : String
  key_hud : String
  annotate_progress : Double
}

///|
enum StageMsg {
  SetState(@core.World, Int32, Int32, String, String, Double)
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
fn make_agent_text_attrs(
  bold~ : Bool,
  fg : @AppKit.NSColor,
  bg : @AppKit.NSColor?,
) -> @Foundation.NSDictionary {
  let font = if bold {
    @AppKit.NSFont::bold_system_font_of_size(13.0)
  } else {
    @AppKit.NSFont::system_font_of_size(13.0)
  }
  let para = @AppKit.NSMutableParagraphStyle::new()
  para.set_minimum_line_height(22.0)
  para.set_maximum_line_height(22.0)
  let dict = @Foundation.NSMutableDictionary::new()
  dict.set_object_for_key(
    font.as_nsobject(),
    @Foundation.NSString::of(
      @AppKit.ns_font_attribute_name().unwrap_or("NSFont"),
    ).as_nsobject(),
  )
  dict.set_object_for_key(
    fg.as_nsobject(),
    @Foundation.NSString::of(
      @AppKit.ns_foreground_color_attribute_name().unwrap_or("NSColor"),
    ).as_nsobject(),
  )
  dict.set_object_for_key(
    para.as_nsobject(),
    @Foundation.NSString::of(
      @AppKit.ns_paragraph_style_attribute_name().unwrap_or("NSParagraphStyle"),
    ).as_nsobject(),
  )
  if bg is Some(bg_col) {
    dict.set_object_for_key(
      bg_col.as_nsobject(),
      @Foundation.NSString::of(
        @AppKit.ns_background_color_attribute_name().unwrap_or(
          "NSBackgroundColor",
        ),
      ).as_nsobject(),
    )
  }
  dict.as_nsdictionary()
}

///|
fn apply_agent_selection(
  tv : @AppKit.NSTextView,
  sel_start : Int32,
  sel_len : Int32,
) -> Unit {
  guard tv.text_storage() is Some(storage) else { return }
  let body_fg = @AppKit.NSColor::color_with_srgb_red(
    209.0 / 255.0,
    green=209.0 / 255.0,
    blue=214.0 / 255.0,
    alpha=1.0,
  )
  let heading_fg = @AppKit.NSColor::color_with_srgb_red(
    242.0 / 255.0,
    green=242.0 / 255.0,
    blue=240.0 / 255.0,
    alpha=1.0,
  )
  let sel_bg = @AppKit.NSColor::color_with_srgb_red(
    44.0 / 255.0,
    green=98.0 / 255.0,
    blue=168.0 / 255.0,
    alpha=1.0,
  )
  let sel_fg = @AppKit.NSColor::white_color()

  let body_attrs = make_agent_text_attrs(bold=false, body_fg, None)
  let heading_attrs = make_agent_text_attrs(bold=true, heading_fg, None)
  let sel_attrs = make_agent_text_attrs(bold=false, sel_fg, Some(sel_bg))

  let ns_str = @Foundation.NSString::of(agent_proposal_text)
  let full_len = agent_proposal_text.length().to_uint64()
  let attr_str = @Foundation.NSMutableAttributedString::alloc()
    .as_nsattributedstring()
    .init_with_string_attributes(ns_str, attrs=body_attrs)
  let mut_attr = @Foundation.NSMutableAttributedString::from_object(
    attr_str.as_object(),
  )
  // Bold first heading line
  mut_attr.add_attributes(
    heading_attrs,
    range=@Foundation.NSRange::new(0UL, 50UL),
  )
  // Native glyph-hugging macOS text selection range
  if sel_len > 0 && sel_start >= 0 {
    let start_u = sel_start.to_uint64()
    let max_len = if start_u < full_len { full_len - start_u } else { 0UL }
    let len_u = sel_len.to_uint64().min(max_len)
    if len_u > 0UL {
      mut_attr.add_attributes(
        sel_attrs,
        range=@Foundation.NSRange::new(start_u, len_u),
      )
    }
  }
  storage
  .as_nsmutableattributedstring()
  .set_attributed_string(mut_attr.as_nsattributedstring())
}

///|
fn stage_chat_backdrop(m : StageModel) -> @Ui.ViewNode[StageMsg, @Ui.NoEnv] {
  let active_count = m.world.active_stack().notes.length()
  let tray_label = if active_count > 0 {
    "✎ 1·\{active_count}"
  } else {
    "✎ 1"
  }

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
    // Agent message area (real NSTextView for native text selection)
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
          height=138.0,
          padding=@UiNative.Insets::make(
            top=12.0,
            right=14.0,
            bottom=12.0,
            left=14.0,
          ),
          class="bg-[#1B1B1E] rounded-[10px] border border-[#FFFFFF10]",
          [
            @UiNative.custom_view(
              "agent-text",
              grow=true,
              min_height=114.0,
              testid="agent-text",
              props=[
                ("sel_start", @Ui.PropValue::Num(m.sel_start.to_double())),
                ("sel_len", @Ui.PropValue::Num(m.sel_len.to_double())),
              ],
            ),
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

  if m.world.mode is @core.Annotating(..) {
    // Frozen-screen annotation overlay: coral frame border, animated ink loop
    // around item #2, and bottom-center HUD pill.
    let loop_w = (470.0 * m.annotate_progress).max(28.0)
    let loop_layer : Array[@Ui.ViewNode[StageMsg, @Ui.NoEnv]] = []
    if m.annotate_progress > 0.02 {
      loop_layer.push(
        @UiNative.vstack(
          grow=true,
          align=Start,
          justify=Start,
          padding=@UiNative.Insets::make(top=150.0, left=42.0),
          [
            @UiNative.vstack(
              width=loop_w,
              height=28.0,
              class="rounded-[14px] border-2 border-[#FF453AF5] bg-[#FF453A14]",
              [],
            ),
          ],
        ),
      )
    }
    loop_layer.push(
      @UiNative.vstack(
        grow=true,
        align=Center,
        justify=End,
        padding=@UiNative.Insets::make(bottom=26.0),
        [
          @UiNative.hstack(
            height=32.0,
            spacing=8.0,
            align=Center,
            padding=@UiNative.Insets::make(left=14.0, right=14.0),
            class="bg-[#1C1C1EE6] rounded-[16px] border border-[#FFFFFF24]",
            [
              @UiNative.vstack(
                width=8.0,
                height=8.0,
                class="bg-[#FF453A] rounded-[4px]",
                [],
              ),
              stage_text(
                "0:03  ·  2 frames   |   Pen   Freeze   Done   ×",
                12.0,
                "text-[#F2F2F0F5]",
                weight=Medium,
              ),
            ],
          ),
        ],
      ),
    )
    layers.push(
      @UiNative.zstack(
        align=Stretch,
        grow=true,
        class="border-2 border-[#FF453AA6]",
        loop_layer,
      ),
    )
  } else if m.world.mode != @core.Idle {
    let card_m : @ui.CardModel = {
      world: m.world,
      focus_seq: 0,
      pulse_phase: 0.0,
      loudness: @UiNative.AnimValue::new(0.0),
      pulse: m.pulse,
      recording_action: None,
      drawer_options_open: false,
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
  let ops = surface.host_ops()
  let agent_tvs : Map[Int32, (@AppKit.NSView, @AppKit.NSTextView)] = Map([])
  let cur_sel_start : Ref[Int32] = { val: 0, }
  let cur_sel_len : Ref[Int32] = { val: 0, }

  surface.define_view(
    "agent-text",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(@UiNative.NativeKind::Custom("agent-text"))
        if surface.view_of(id) is Some(container) {
          let tv = @AppKit.NSTextView::new_with_frame(
            @CoreFoundation.CGRect::new(0.0, 0.0, 688.0, 114.0),
          )
          let sizable = @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
            @AppKit.NSAutoresizingMaskOptions::view_height_sizable()
          tv.as_nsview().set_autoresizing_mask(sizable)
          tv.set_editable(false)
          tv.set_selectable(false)
          tv.set_draws_background(false)
          tv.set_text_container_inset(@CoreFoundation.CGSize::new(0.0, 0.0))
          apply_agent_selection(tv, 0, 0)
          container.add_subview(tv.as_nsview())
          agent_tvs[id] = (container, tv)
        }
        id
      },
      set_prop=fn(id, prop) {
        guard agent_tvs.get(id) is Some((container, tv)) else { return }
        let b = container.bounds()
        if b.size.width > 0.0 && b.size.height > 0.0 {
          tv.as_nsview().set_frame(b)
        }
        match prop {
          CustomProp("sel_start", Num(v)) => {
            cur_sel_start.val = v.to_int()
            apply_agent_selection(tv, cur_sel_start.val, cur_sel_len.val)
          }
          CustomProp("sel_len", Num(v)) => {
            cur_sel_len.val = v.to_int()
            apply_agent_selection(tv, cur_sel_start.val, cur_sel_len.val)
          }
          _ => ()
        }
      },
    ),
  )

  let comp : @Ui.UiComp[Unit, StageModel, StageMsg, @Ui.NoEnv] = @UiNative.component(
    "DemoStage",
    init=fn(ctx) {
      let initial : StageModel = {
        world: { ..@core.World::default(), voice: @core.Ready, },
        pulse: @UiNative.AnimValue::new(1.0),
        sel_start: 0,
        sel_len: 0,
        pasted_reply: "",
        key_hud: "",
        annotate_progress: 0.0,
      }
      ctx.set(initial)
    },
    update=fn(ctx, msg) {
      let cur = ctx.model()
      match msg {
        SetState(
          world,
          sel_start,
          sel_len,
          pasted_reply,
          key_hud,
          annotate_progress,
        ) =>
          ctx.set({
            ..cur,
            world,
            sel_start,
            sel_len,
            pasted_reply,
            key_hud,
            annotate_progress,
          })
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

    let render_ann = fn(
      world : @core.World,
      sel_start : Int32,
      sel_len : Int32,
      pasted : String,
      hud : String,
      annotate_progress : Double,
    ) {
      root.send(
        SetState(world, sel_start, sel_len, pasted, hud, annotate_progress),
      )
      root.flush()
      root.relayout()
      for _, pair in agent_tvs {
        let (c, tv) = pair
        let b = c.bounds()
        if b.size.width > 0.0 && b.size.height > 0.0 {
          tv.as_nsview().set_frame(b)
        }
      }
      if win.content_view() is Some(cv) {
        cv.layout_subtree_if_needed()
      }
      win.display_if_needed()
    }
    let render = fn(
      world : @core.World,
      sel_start : Int32,
      sel_len : Int32,
      pasted : String,
      hud : String,
    ) {
      render_ann(world, sel_start, sel_len, pasted, hud, 0.0)
    }
    // Hard cut (fade=0.0): zero crossfade flashing/ghosting in SVG or WebP.
    let shoot = fn(
      name : String,
      world : @core.World,
      sel_start : Int32,
      sel_len : Int32,
      pasted : String,
      hud : String,
      hold : Double,
    ) {
      render(world, sel_start, sel_len, pasted, hud)
      cam.snap(name, hold~, fade=0.0) catch {
        err => {
          @sys.sp_eprintln("Film demo failed: \{err}")
          @sys.sp_exit(1)
        }
      }
    }
    let sweep_select = fn(
      world : @core.World,
      start_idx : Int32,
      target_len : Int32,
      x0 : Double,
      x1 : Double,
      y : Double,
    ) {
      let steps = 15
      let cur_len : Ref[Int32] = { val: 0, }
      cam.burst(
        0.5,
        30.0,
        i => {
          let t = (i + 1).to_double() / steps.to_double()
          let eased = if t > 1.0 { 1.0 } else { t }
          cur_len.val = (target_len.to_double() * eased).round().to_int()
          let cx = x0 + (x1 - x0) * eased
          cam.point_xy(cx, y)
        },
        () => render(world, start_idx, cur_len.val, "", ""),
      ) catch {
        err => {
          @sys.sp_eprintln("Film demo failed: \{err}")
          @sys.sp_exit(1)
        }
      }
    }

    let q1 = "Cache tokens in localStorage so sessions survive reloads"
    let q1_start = agent_proposal_text.find(q1).unwrap_or(55)
    let mut world : @core.World = {
      ..@core.World::default(),
      voice: @core.Ready,
    }

    // 1. Reading the agent's proposal
    cam.point_xy(56.0, 140.0)
    shoot("Reading agent output", world, 0, 0, "", "", 0.8)

    // 2. Real mouse-drag selection sweep across passage #1 (line 3: y ≈ 140)
    sweep_select(world, q1_start, q1.length(), 56.0, 412.0, 140.0)
    shoot("Selected first passage", world, q1_start, q1.length(), "", "", 0.45)

    // Press ⌘E and speak over passage #1
    let (w_rec1, _) = @core.step(
      world,
      @core.SpeakDown(selection=q1, now_ms=0L),
    )
    let (w_rec1_l, _) = @core.step(w_rec1, @core.SpeakUp(now_ms=80L))
    world = w_rec1_l
    cam.hide_cursor()
    cam.burst(
      1.6,
      30.0,
      i => {
        let lvl = ((i * 37 + i / 3 * 13) % 29).to_double() / 29.0
        world = @core.step(world, @core.MeterTick(lvl)).0
      },
      () => render(world, q1_start, q1.length(), "", "⌘E"),
    ) catch {
      err => {
        @sys.sp_eprintln("Film demo failed: \{err}")
        @sys.sp_exit(1)
      }
    }
    world = @core.step(world, @core.SpeakStopNow).0
    shoot("Transcribing note 1", world, q1_start, q1.length(), "", "", 0.65)
    world = @core.step(
        world,
        @core.Final(
          take=world.take,
          "Don't put tokens in localStorage — use an HttpOnly cookie instead.",
        ),
      ).0
    shoot("Saved note 1", world, q1_start, q1.length(), "", "", 1.0)
    world = @core.step(world, @core.Cancel).0

    // 3. Frozen-screen annotation (⇧⌘S): circle item #2 while speaking
    world = @core.step(world, @core.AnnotateStart).0
    let ann_steps = 20
    let ann_prog : Ref[Double] = { val: 0.0, }
    cam.burst(
      1.2,
      30.0,
      i => {
        let t = (i + 1).to_double() / ann_steps.to_double()
        let eased = if t > 1.0 { 1.0 } else { t }
        ann_prog.val = eased
        let cx = 50.0 + 454.0 * eased
        cam.point_xy(cx, 164.0)
      },
      () => render_ann(world, 0, 0, "", "⇧⌘S", ann_prog.val),
    ) catch {
      err => {
        @sys.sp_eprintln("Film demo failed: \{err}")
        @sys.sp_exit(1)
      }
    }
    cam.hide_cursor()
    render_ann(world, 0, 0, "", "↩", 1.0)
    cam.snap("Annotated item #2", hold=0.45, fade=0.0) catch {
      err => {
        @sys.sp_eprintln("Film demo failed: \{err}")
        @sys.sp_exit(1)
      }
    }
    world = @core.step(
        world,
        @core.AnnotateFinish(
          image_path="Contact sheet: /Users/you/Library/Caches/Sendpoint/attachments/2026-12-05-204512/contact-sheet.png\n- #1 (0:01) [clicked] — .../frame-01.png\n- #2 (0:03) [marked] — .../frame-02.png",
        ),
      ).0
    shoot("Transcribing annotation", world, 0, 0, "", "", 0.65)
    world = @core.step(
        world,
        @core.Final(
          take=world.take,
          "Keep retries at 2 max so failed requests don't stall.",
        ),
      ).0
    shoot("Saved annotation", world, 0, 0, "", "", 1.0)
    world = @core.step(world, @core.Cancel).0

    // 4. Focus the reply box and paste all stacked comments at once (⌃⌘V)
    render(world, 0, 0, "", "")
    cam.point_at("chat-composer", click=true) catch {
      _ => ()
    }
    shoot("Focus reply box", world, 0, 0, "", "", 0.6)

    let (w_pasted, effects) = @core.step(world, @core.Paste)
    let mut exported = ""
    for eff in effects {
      if eff is @core.PasteText(md) {
        exported = md
      }
    }
    world = w_pasted
    cam.hide_cursor()
    shoot("Paste stack (⌃⌘V)", world, 0, 0, exported, "⌃⌘V", 1.8)

    world = @core.step(world, @core.Cancel).0
    shoot("Ready to send", world, 0, 0, exported, "", 1.5)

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
