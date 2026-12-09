///|
/// Staged offscreen product demo (`docs/demo.webp`): a dummy Agent Chat window
/// using a real `NSTextView` for authentic character-by-character macOS text
/// selection, hosting the real Margin pieces (`@ui.card_view`, `@host.NoteEditor`,
/// `@host.BracketView`, `@host.UnderlineView`, `@host.TallyView`) driven by
/// `@core.step` and `@core` layout functions.

///|
let agent_proposal_text : String =
  #|Here is the plan for the auth middleware refactor:
  #|
  #|1. Cache tokens in localStorage so sessions survive reloads without hitting /auth/refresh.
  #|2. Retry failed 502 responses up to 3 times with exponential backoff in the fetch wrapper.
  #|3. Move rate limiting into an in-memory map per worker process to avoid a Redis round-trip.

///|
extern "C" fn cc_sp_demo_ink_attach() -> Unit = "mbt_sp_demo_ink_attach"

///|
extern "C" fn cc_sp_demo_ink_update(
  active : Int32,
  ripple_x : Double,
  ripple_y : Double,
  ripple_t : Double,
  circle_prog : Double,
  circle_alpha : Double,
  underline_prog : Double,
  underline_alpha : Double,
  arrow_prog : Double,
  arrow_alpha : Double,
) -> Unit = "mbt_sp_demo_ink_update"

///|
extern "C" fn cc_sp_demo_ink_detach() -> Unit = "mbt_sp_demo_ink_detach"

///|
#borrow(out)
extern "C" fn cc_sp_demo_selection_rects(
  start : Int32,
  len : Int32,
  out : FixedArray[Double],
) -> Int32 = "mbt_sp_demo_selection_rects"

///|
/// Query `(bounds, last_line)` of characters `start ..+ len` in the staged
/// passage `NSTextView`, in AppKit bottom-left coordinates of the stage window.
fn query_selection_rects(
  start : Int32,
  len : Int32,
) -> (@core.PanelFrame, @core.PanelFrame)? {
  guard len > 0 else { return None }
  let buf : FixedArray[Double] = FixedArray::make(8, 0.0)
  if cc_sp_demo_selection_rects(start, len, buf) == 0 {
    return None
  }
  Some(
    (
      { x: buf[0], y: buf[1], w: buf[2], h: buf[3], },
      { x: buf[4], y: buf[5], w: buf[6], h: buf[7], },
    ),
  )
}

///|
/// Offscreen borderless dark stage window parked out of sight at -30000,-30000.
fn make_stage_window(
  app : @AppKit.NSApplication,
  width~ : Double,
  height~ : Double,
) -> @AppKit.NSWindow {
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::prohibited(),
    ),
  )
  @UiAppKit.set_app_appearance(app, Some(true))
  let rect = @CoreFoundation.CGRect::new(-30000.0, -30000.0, width, height)
  let win = @AppKit.NSWindow::alloc().init_with_content_rect(
    rect,
    style_mask=@AppKit.NSWindowStyleMask::borderless(),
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
  win
}

///|
/// Attach and hide the three real Margin overlay views inside `win`.
fn attach_stage_overlays(
  win : @AppKit.NSWindow,
) -> (@host.BracketView, @host.UnderlineView, @host.TallyView) {
  let bracket_view = @host.BracketView::new()
  let underline_view = @host.UnderlineView::new()
  let tally_view = @host.TallyView::new()
  if win.content_view() is Some(cv) {
    let b = cv.bounds()
    bracket_view.view().set_frame(b)
    underline_view.view().set_frame(b)
    tally_view.view().set_frame(b)
    cv.add_subview(bracket_view.view())
    cv.add_subview(underline_view.view())
    cv.add_subview(tally_view.view())
  }
  bracket_view.hide()
  underline_view.hide()
  tally_view.hide()
  (bracket_view, underline_view, tally_view)
}

///|
/// Register a read-only `NSTextView` custom view tagged `"sp-stage-text"` for
/// native selection highlighting and `NSLayoutManager` geometry queries.
fn register_stage_text_view(
  surface : @UiAppKit.AppKitSurface,
  name~ : String,
  init_w~ : Double,
  init_h~ : Double,
  tvs : Map[Int32, (@AppKit.NSView, @AppKit.NSTextView)],
  apply_sel : (@AppKit.NSTextView, Int32, Int32) -> Unit,
) -> Unit {
  let ops = surface.host_ops()
  let cur_sel_start : Ref[Int32] = { val: 0, }
  let cur_sel_len : Ref[Int32] = { val: 0, }
  surface.define_view(
    name,
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(@UiNative.NativeKind::Custom(name))
        if surface.view_of(id) is Some(container) {
          let tv = @AppKit.NSTextView::new_with_frame(
            @CoreFoundation.CGRect::new(0.0, 0.0, init_w, init_h),
          )
          let sizable = @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
            @AppKit.NSAutoresizingMaskOptions::view_height_sizable()
          tv.as_nsview().set_autoresizing_mask(sizable)
          tv
          .as_nsview()
          .set_tool_tip(Some(@Foundation.NSString::of("sp-stage-text")))
          tv.set_editable(false)
          tv.set_selectable(false)
          tv.set_draws_background(false)
          tv.set_text_container_inset(@CoreFoundation.CGSize::new(0.0, 0.0))
          apply_sel(tv, 0, 0)
          container.add_subview(tv.as_nsview())
          tvs[id] = (container, tv)
        }
        id
      },
      set_prop=fn(id, prop) {
        guard tvs.get(id) is Some((container, tv)) else { return }
        let b = container.bounds()
        if b.size.width > 0.0 && b.size.height > 0.0 {
          tv.as_nsview().set_frame(b)
        }
        match prop {
          CustomProp("sel_start", Num(v)) => {
            cur_sel_start.val = v.to_int()
            apply_sel(tv, cur_sel_start.val, cur_sel_len.val)
          }
          CustomProp("sel_len", Num(v)) => {
            cur_sel_len.val = v.to_int()
            apply_sel(tv, cur_sel_start.val, cur_sel_len.val)
          }
          _ => ()
        }
      },
    ),
  )
}

///|
fn sync_stage_subviews(
  tvs : Map[Int32, (@AppKit.NSView, @AppKit.NSTextView)],
  editors : Map[Int32, @host.NoteEditor],
) -> Unit {
  for _, pair in tvs {
    let (c, tv) = pair
    let b = c.bounds()
    if b.size.width > 0.0 && b.size.height > 0.0 {
      tv.as_nsview().set_frame(b)
    }
  }
  for _, ed in editors {
    ed.layout_fill()
  }
}

///|
fn apply_stage_card_shadow(surface : @UiAppKit.AppKitSurface) -> Unit {
  if surface.node_by_testid("stage-card") is Some(cid) &&
    surface.view_of(cid) is Some(cv_card) &&
    cv_card.layer() is Some(clayer) {
    clayer.set_shadow(
      a=1.0,
      opacity=0.35,
      offset_x=0.0,
      offset_y=-6.0,
      radius=14.0,
    )
  }
}

///|
/// Register the real `@host.NoteEditor` custom view on an offscreen stage
/// surface so `@ui.card_view` renders authentic slim notes and transcripts.
fn register_stage_note_editor(
  surface : @UiAppKit.AppKitSurface,
  win : @AppKit.NSWindow,
  editors : Map[Int32, @host.NoteEditor],
  note_text_h : Ref[Double],
) -> Unit {
  let ops = surface.host_ops()
  surface.define_view(
    "note-editor",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(@UiNative.NativeKind::Custom("note-editor"))
        if surface.view_of(id) is Some(v) {
          editors[id] = @host.NoteEditor::attach(
            v,
            win,
            emit=fn(_out) { () },
            on_edit=fn(_s) { () },
            on_height=fn(h) { note_text_h.val = h },
          )
        }
        id
      },
      set_prop=fn(id, prop) {
        guard editors.get(id) is Some(ed) else { return }
        ed.layout_fill()
        match prop {
          Value(s) | CustomProp("value", Str(s)) => ed.set_value(s)
          Placeholder(s) | CustomProp("placeholder", Str(s)) =>
            ed.set_placeholder(s)
          FontSize(sz) | CustomProp("font_size", Num(sz)) =>
            ed.set_font_size(sz)
          CustomProp("editable", Bool(b)) => ed.set_editable(b)
          _ => ()
        }
      },
      measure_leaf=fn(_id, aw, ah) { (aw.unwrap_or(428.0), ah.unwrap_or(22.0)) },
      destroy=fn(id) {
        if editors.get(id) is Some(ed) {
          editors.remove(id)
          ed.destroy()
        }
      },
    ),
  )
}

///|
/// Everything one staged frame shows. `card` is the world the floating card
/// renders (kept while it animates out, after `world` has moved on), drawn at
/// `card_frame` (AppKit bottom-left coordinates) and `card_alpha`.
struct StageModel {
  world : @core.World
  card : @core.World?
  card_beside : Bool
  card_frame : @core.PanelFrame
  card_alpha : Double
  sel_start : Int32
  sel_len : Int32
  pasted_reply : String
  key_hud : String
  ann_status : String
  /// ⌥ held: the annotate overlay is in draw mode.
  ann_draw : Bool
  ann_strokes : Bool
}

///|
enum StageMsg {
  Set(StageModel)
  Card
}

///|
let stage_w : Double = 760.0

///|
let stage_h : Double = 520.0

///|
/// Gap between a bottom-centre fallback card/HUD and the stage's bottom edge.
let card_bottom : Double = 24.0

///|
/// Annotate HUD pill (matches SPAnnotateHudView: 436x40, fully rounded).
let hud_w : Double = 436.0

///|
let hud_h : Double = 40.0

///|
/// Compute the resting card frame for `world` inside `screen`, beside
/// `passage` when present or horizontally centred at `fallback_y(h)`.
fn stage_card_frame(
  world : @core.World,
  passage~ : @core.PanelFrame?,
  screen~ : @core.PanelFrame,
  note_text_h~ : Double,
  fallback_y~ : (Double) -> Double,
) -> @core.PanelFrame {
  let tie : @core.PassageTie = if passage is Some(_) { Exact } else { Free }
  let w = @host.card_width_for_world(world, passage, tie)
  let h = @host.card_height_for_world(world, tie, note_text_h)
  match passage {
    Some(p) => {
      let pin = @core.pin_for_passage(
        p,
        reserve_h=@host.passage_reserve_h,
        screen~,
      )
      let inset = if @ui.shows_note(world, true) {
        @host.note_inset
      } else {
        @host.passage_inset
      }
      @core.card_by_passage(pin, p, w~, h~, inset~, screen~)
    }
    None => { x: (screen.w - w) * 0.5, y: fallback_y(h), w, h, }
  }
}

///|
/// Resting frame `(frame, beside_passage)` for `world` inside `screen`, or
/// `None` when the card is hidden (including when the voice underline stands in
/// for it). Uses the app's real sizing and layout functions.
fn stage_card_target(
  world : @core.World,
  passage~ : @core.PanelFrame?,
  screen~ : @core.PanelFrame,
  note_text_h~ : Double,
) -> (@core.PanelFrame, Bool)? {
  if @core.mode_hides_card(world.mode) {
    return None
  }
  let beside = passage is Some(_) && @host.rail_wanted(world.mode)
  if beside {
    match @core.underline_for(world.mode, world.voice, world.meter) {
      Some(u) if u.hides_card() => return None
      _ => ()
    }
  }
  let frame = stage_card_frame(
    world,
    passage=if beside { passage } else { None },
    screen~,
    note_text_h~,
    fallback_y=fn(_h) { card_bottom },
  )
  Some((frame, beside))
}

///|
/// Advance `world` by any due `MeterTick`s up to `elapsed_ms` using
/// `demo_speech_level`.
fn advance_speech_ticks(
  world : @core.World,
  ticks : Ref[Int32],
  elapsed_ms~ : Double,
  phrases~ : Array[(Double, Double)],
) -> @core.World {
  let mut w = world
  while (ticks.val * @core.meter_tick_ms).to_double() < elapsed_ms {
    let lvl = demo_speech_level(
      (ticks.val * @core.meter_tick_ms).to_double() / 1000.0,
      phrases,
    )
    w = @core.step(w, @core.MeterTick(lvl)).0
    ticks.val += 1
  }
  w
}

///|
/// Simulated mic level (0..1 meter units) `t_s` seconds into a take:
/// phrases of syllable-rate bursts over a quiet room, with real pauses so
/// the waveform breathes while speaking and flattens between phrases.
fn demo_speech_level(t_s : Double, phrases : Array[(Double, Double)]) -> Double {
  let room = 0.1 + 0.03 * @math.sin(t_s * 7.3)
  let mut env = 0.0
  for p in phrases {
    let (a, b) = p
    if t_s > a && t_s < b {
      let rise = @core.clamp01((t_s - a) / 0.08)
      let fall = @core.clamp01((b - t_s) / 0.14)
      env = rise.min(fall)
    }
  }
  if env <= 0.0 {
    return room
  }
  let two_pi = 2.0 * 3.141592653589793
  let syl = @math.sin(t_s * two_pi * 4.1).abs()
  let stress = 0.7 + 0.3 * @math.sin(t_s * two_pi * 1.3 + 0.8)
  @core.clamp01(room + env * (0.3 + 0.55 * syl * stress))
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
fn make_stage_text_attrs(
  font~ : @AppKit.NSFont,
  line_h~ : Double,
  fg~ : @AppKit.NSColor,
  bg? : @AppKit.NSColor,
) -> @Foundation.NSDictionary {
  let para = @AppKit.NSMutableParagraphStyle::new()
  para.set_minimum_line_height(line_h)
  para.set_maximum_line_height(line_h)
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
fn apply_stage_selection(
  tv : @AppKit.NSTextView,
  text~ : String,
  font~ : @AppKit.NSFont,
  line_h~ : Double,
  fg~ : @AppKit.NSColor,
  sel_start~ : Int32,
  sel_len~ : Int32,
  decorate~ : (@Foundation.NSMutableAttributedString) -> Unit,
) -> Unit {
  guard tv.text_storage() is Some(storage) else { return }
  let sel_bg = @AppKit.NSColor::color_with_srgb_red(
    44.0 / 255.0,
    green=98.0 / 255.0,
    blue=168.0 / 255.0,
    alpha=1.0,
  )
  let base_attrs = make_stage_text_attrs(font~, line_h~, fg~)
  let sel_attrs = make_stage_text_attrs(
    font~,
    line_h~,
    fg=@AppKit.NSColor::white_color(),
    bg=sel_bg,
  )
  let ns_str = @Foundation.NSString::of(text)
  let full_len = text.length().to_uint64()
  let attr_str = @Foundation.NSMutableAttributedString::alloc()
    .as_nsattributedstring()
    .init_with_string_attributes(ns_str, attrs=base_attrs)
  let mut_attr = @Foundation.NSMutableAttributedString::from_object(
    attr_str.as_object(),
  )
  decorate(mut_attr)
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
fn apply_agent_selection(
  tv : @AppKit.NSTextView,
  sel_start : Int32,
  sel_len : Int32,
) -> Unit {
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
  let heading_attrs = make_stage_text_attrs(
    font=@AppKit.NSFont::bold_system_font_of_size(13.0),
    line_h=22.0,
    fg=heading_fg,
  )
  apply_stage_selection(
    tv,
    text=agent_proposal_text,
    font=@AppKit.NSFont::system_font_of_size(13.0),
    line_h=22.0,
    fg=body_fg,
    sel_start~,
    sel_len~,
    decorate=fn(mut_attr) {
      mut_attr.add_attributes(
        heading_attrs,
        range=@Foundation.NSRange::new(0UL, 50UL),
      )
    },
  )
}

///|
fn stage_chat_backdrop(m : StageModel) -> @Ui.ViewNode[StageMsg, @Ui.NoEnv] {
  let reply_nodes : Array[@Ui.ViewNode[StageMsg, @Ui.NoEnv]] = if m.pasted_reply.is_empty() {
    [stage_text("Reply to agent…", 13.0, "text-[#636366]")]
  } else {
    let lines : Array[@Ui.ViewNode[StageMsg, @Ui.NoEnv]] = []
    for raw in m.pasted_reply.split("\n") {
      let line = raw.to_owned()
      if line.is_empty() {
        lines.push(@UiNative.vstack(height=2.0, []))
      } else if line == "---" {
        lines.push(@UiNative.vstack(height=1.0, class="bg-[#FFFFFF14]", []))
      } else if line.has_prefix("> ") {
        lines.push(stage_text(line, 11.0, "text-[#8E8E93]"))
      } else if line.has_prefix("Contact sheet:") || line.has_prefix("- #") {
        lines.push(stage_text(line, 10.5, "text-[#8E8E93]"))
      } else {
        lines.push(stage_text(line, 12.0, "text-[#F2F2F0]", weight=Medium))
      }
    }
    lines
  }

  @UiNative.vstack(grow=true, class="bg-[#111113]", [
    // Window title bar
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
      ],
    ),
    // Agent message area (real NSTextView for native text selection)
    @UiNative.vstack(
      grow=true,
      spacing=8.0,
      padding=@UiNative.Insets::make(
        top=16.0,
        right=34.0,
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
          spacing=2.0,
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
/// One quiet annotate-HUD text button (SPAnnotateHudView::drawPillButton):
/// no chrome, a soft white fill only while active.
fn stage_hud_button(
  label : String,
  width : Double,
  active : Bool,
) -> @Ui.ViewNode[StageMsg, @Ui.NoEnv] {
  @UiNative.hstack(
    width~,
    height=22.0,
    align=Center,
    justify=Center,
    class=if active { "bg-[#FFFFFF1A] rounded-[11px]" } else { "" },
    [
      stage_text(
        label,
        12.0,
        if active {
          "text-[#F2F2F0]"
        } else {
          "text-[#BEBEBA]"
        },
        weight=Medium,
      ),
    ],
  )
}

///|
/// The live-annotate overlay: coral frame border plus the plain graphite HUD
/// capsule.
fn stage_annotate_overlay(m : StageModel) -> @Ui.ViewNode[StageMsg, @Ui.NoEnv] {
  let border_cls = if m.ann_draw {
    "border-2 border-[#FF453AC7]"
  } else {
    "border-2 border-[#FF453A6B]"
  }
  let buttons : Array[@Ui.ViewNode[StageMsg, @Ui.NoEnv]] = [
    stage_text(m.ann_status, 12.0, "text-[#F2F2F0F2]", weight=Medium),
    @UiNative.spacer(grow=true),
  ]
  if m.ann_strokes {
    buttons.push(stage_hud_button("Clear", 50.0, false))
    buttons.push(@UiNative.vstack(width=2.0, []))
  }
  buttons.push(stage_hud_button("⌥ Draw", 64.0, m.ann_draw))
  buttons.push(@UiNative.vstack(width=2.0, []))
  buttons.push(stage_hud_button("Freeze", 60.0, false))
  buttons.push(@UiNative.vstack(width=14.0, []))
  buttons.push(
    @UiNative.hstack(width=74.0, height=22.0, spacing=6.0, align=Center, [
      @UiNative.hstack(width=36.0, align=Center, justify=Center, [
        stage_text("⇧⌘S", 11.0, "text-[#8E8E8A]", weight=Medium),
      ]),
      stage_text("Done", 12.0, "text-[#F2F2F0F2]", weight=Medium),
    ]),
  )
  buttons.push(@UiNative.vstack(width=8.0, []))
  buttons.push(
    @UiNative.hstack(width=18.0, height=22.0, align=Center, justify=Center, [
      stage_text("×", 14.0, "text-[#8E8E93]"),
    ]),
  )
  @UiNative.zstack(align=Stretch, grow=true, class=border_cls, [
    @UiNative.vstack(
      grow=true,
      align=Center,
      justify=End,
      padding=@UiNative.Insets::make(bottom=card_bottom),
      [
        @UiNative.hstack(
          width=hud_w,
          height=hud_h,
          align=Center,
          padding=@UiNative.Insets::make(left=20.0, right=14.0),
          class="bg-[#1C1C1EF5] rounded-[20px] border border-[#FFFFFF1A]",
          testid="annotate-hud",
          buttons,
        ),
      ],
    ),
  ])
}

///|
/// Host the real `@ui.card_view` inside a `#1C1C1E` surface with exact Margin
/// corner radius and 1 pt 10% white hairline, positioned at `frame` (AppKit
/// bottom-left coordinates inside a canvas `canvas_h` tall).
fn[M] stage_card_layer(
  world : @core.World,
  beside_passage~ : Bool,
  frame~ : @core.PanelFrame,
  canvas_h~ : Double,
  alpha~ : Double,
  map_msg : (@ui.CardMsg) -> M,
) -> @Ui.ViewNode[M, @Ui.NoEnv] {
  let tie : @core.PassageTie = if beside_passage { Exact } else { Free }
  let card_m : @ui.CardModel = {
    ..@ui.CardModel::new(world),
    hints: @UiNative.AnimValue::new(1.0),
    passage_tie: tie,
  }
  let card_node = @ui.card_view(card_m).map(map_msg)
  let radius = if @ui.shows_note(world, tie.uses_underline()) {
    @ui.note_radius
  } else {
    @host.panel_corner_radius(frame.h)
  }
  let radius_px = radius.round().to_int()
  let body = @UiNative.vstack(
    width=frame.w,
    height=frame.h,
    class="bg-[#1C1C1E] rounded-[\{radius_px}px] border border-[#FFFFFF1A]",
    testid="stage-card",
    [card_node],
  )
  let top = (canvas_h - frame.y - frame.h).max(0.0)
  let left = frame.x.max(0.0)
  @UiNative.vstack(
    grow=true,
    align=Start,
    justify=Start,
    padding=@UiNative.Insets::make(top~, left~),
    [if alpha < 0.999 { @UiNative.with_opacity(body, alpha) } else { body }],
  )
}

///|
fn stage_view(m : StageModel) -> @Ui.ViewNode[StageMsg, @Ui.NoEnv] {
  let layers : Array[@Ui.ViewNode[StageMsg, @Ui.NoEnv]] = [
    stage_chat_backdrop(m),
  ]
  if m.world.mode is @core.Annotating(..) {
    layers.push(stage_annotate_overlay(m))
  }
  if m.card is Some(card_world) && m.card_alpha > 0.01 {
    layers.push(
      stage_card_layer(
        card_world,
        beside_passage=m.card_beside,
        frame=m.card_frame,
        canvas_h=stage_h,
        alpha=m.card_alpha,
        fn(_msg) { StageMsg::Card },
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
/// Move `cur` toward `target` by at most `dt_ms / dur_ms` (linear fade).
fn fade_toward(
  cur : Double,
  target : Double,
  dt_ms : Double,
  dur_ms : Double,
) -> Double {
  let step = dt_ms / dur_ms
  if cur < target {
    (cur + step).min(target)
  } else {
    (cur - step).max(target)
  }
}

///|
fn film_fail(label : String, err : Error) -> Unit {
  @sys.sp_eprintln("Film \{label} failed: \{err}")
  @sys.sp_exit(1)
}

///|
fn open_stage_camera(
  surface : @UiAppKit.AppKitSurface,
  title~ : String,
  label~ : String,
) -> (@FilmAppKit.Options, @FilmAppKit.Camera) {
  let options = @FilmAppKit.Options::from_env() catch {
    err => {
      @sys.sp_eprintln("Film \{label} failed: \{err}")
      @sys.sp_exit(2)
      @FilmAppKit.Options::default()
    }
  }
  let cam = @FilmAppKit.Camera::new(surface, title~, options={
    ..options,
    webp: false,
  })
  (options, cam)
}

///|
fn finish_stage_film(
  cam : @FilmAppKit.Camera,
  options~ : @FilmAppKit.Options,
  out_base~ : String,
  label~ : String,
  editors~ : Map[Int32, @host.NoteEditor],
  win~ : @AppKit.NSWindow,
) -> Unit {
  let written = cam.write(out_base) catch {
    err => {
      film_fail(label, err)
      []
    }
  }
  if options.webp {
    let path = "\{out_base}.webp"
    if write_lossless_webp(cam.reel(), options.fps, path) {
      written.push(path)
    } else {
      cam.to_webp(path) catch {
        err => film_fail(label, err)
      }
      written.push(path)
    }
  }
  for _, ed in editors {
    ed.destroy()
  }
  win.close()
  println(
    "Film \{label}: wrote \{written.join(", ")} (\{cam.reel().frames.length()} frames, \{options.fps} fps, \{options.scale}x)",
  )
  @sys.sp_exit(0)
}

///|
fn find_img2webp() -> String? {
  let fm = @Foundation.NSFileManager::default_manager()
  let env = @Foundation.NSProcessInfo::process_info().environment()
  let candidates : Array[String] = []
  if env.get_str("IMG2WEBP") is Some(p) && !p.is_empty() {
    candidates.push(p.to_string())
  }
  candidates.push("/opt/homebrew/bin/img2webp")
  candidates.push("/usr/local/bin/img2webp")
  if env.get_str("PATH") is Some(path) {
    for dir in path.to_string().split(":") {
      if !dir.is_empty() {
        candidates.push("\{dir}/img2webp")
      }
    }
  }
  candidates.iter().find_first(c => fm.is_executable_file_at_path(c))
}

///|
/// Encode the reel as lossless animated WebP with `img2webp` so crisp 1 pt
/// hairlines, ember waveforms, and small mono labels stay sharp without lossy
/// diff ghosts. Returns false when `img2webp` is unavailable or fails.
fn write_lossless_webp(reel : @Film.Reel, fps : Int32, path : String) -> Bool {
  guard find_img2webp() is Some(exe) else { return false }
  let dir = "\{path}.frames"
  let fm = @Foundation.NSFileManager::default_manager()
  if fm.file_exists_at_path(dir) {
    fm.remove_item_at_path(dir) catch {
      _ => return false
    }
  }
  fm.create_directory_at_path_with_intermediate_directories(dir, true) catch {
    _ => return false
  }
  let args : Array[String] = ["-loop", "0"]
  for entry in reel.video_frames(fps) {
    let (idx, repeat) = entry
    let src = "\{dir}/src\{idx}.png"
    if !@Foundation.NSData::from_bytes(reel.frames[idx].png).write_to_file(src) {
      return false
    }
    let ms = (repeat.to_double() * 1000.0 / fps.to_double() + 0.5)
      .floor()
      .to_int()
      .max(10)
    args.append(["-d", ms.to_string(), "-lossless", "-q", "75", src])
  }
  args.append(["-o", path])
  let task = @Foundation.NSTask::new()
  task.set_executable_url(Some(@Foundation.NSURL::file_path(exe)))
  task.set_arguments(
    Some(
      @Foundation.NSArrayOf::from_array(
        args.map(a => @Foundation.NSString::from_view(a)),
      ),
    ),
  )
  let launched = try {
    task.launch_and_return_error()
    true
  } catch {
    _ => false
  }
  if launched {
    task.wait_until_exit()
  }
  fm.remove_item_at_path(dir) catch {
    _ => ()
  }
  launched && task.termination_status() == 0
}

///|
fn run_film_demo(app : @AppKit.NSApplication, out_base : String) -> Unit {
  let win = make_stage_window(app, width=stage_w, height=stage_h)
  let surface = @UiAppKit.AppKitSurface::new(win)
  let agent_tvs : Map[Int32, (@AppKit.NSView, @AppKit.NSTextView)] = Map([])
  let editors : Map[Int32, @host.NoteEditor] = Map([])
  let note_text_h : Ref[Double] = { val: 0.0, }

  register_stage_text_view(
    surface,
    name="agent-text",
    init_w=676.0,
    init_h=114.0,
    agent_tvs,
    apply_agent_selection,
  )
  register_stage_note_editor(surface, win, editors, note_text_h)

  let zero_frame : @core.PanelFrame = { x: 0.0, y: 0.0, w: 0.0, h: 0.0, }
  let stage_screen : @core.PanelFrame = {
    x: 0.0,
    y: 0.0,
    w: stage_w,
    h: stage_h,
  }
  let ready : @core.World = { ..@core.World::default(), voice: @core.Ready, }
  let blank : StageModel = {
    world: ready,
    card: None,
    card_beside: false,
    card_frame: zero_frame,
    card_alpha: 0.0,
    sel_start: 0,
    sel_len: 0,
    pasted_reply: "",
    key_hud: "",
    ann_status: "",
    ann_draw: false,
    ann_strokes: false,
  }
  let comp : @Ui.UiComp[Unit, StageModel, StageMsg, @Ui.NoEnv] = @UiNative.component(
    "DemoStage",
    init=fn(ctx) { ctx.set(blank) },
    update=fn(ctx, msg) {
      match msg {
        Set(m) => ctx.set(m)
        Card => ctx.set(ctx.model())
      }
    },
    view=fn(_ctx, m) { stage_view(m) },
  )
  let root = @UiNativeReconciler.mount_root(surface.host_ops(), comp, ())
  root.flush()
  root.relayout()

  let (bracket_view, underline_view, tally_view) = attach_stage_overlays(win)
  cc_sp_demo_ink_attach()

  let timers = @host.Timers::new()
  timers.after(0.15, fn() {
    let (options, cam) = open_stage_camera(
      surface,
      title="Sendpoint: select, speak or type beside text, paste all at once",
      label="demo",
    )
    let fps = cam.fps().to_double()
    let frame_ms = 1000.0 / fps

    // ---- Stage state, advanced on the film's own clock ----------------
    let clock : Ref[Double] = { val: 0.0, }
    let st : Ref[StageModel] = { val: blank, }
    let tween : Ref[(@core.Tween, Double)?] = { val: None, }
    // Snapshot of the active note's passage bounds and last line.
    let active_passage : Ref[(@core.PanelFrame, @core.PanelFrame)?] = {
      val: None,
    }
    // Bracket fade and last bounds (kept while fading out).
    let bracket_fade : Ref[Double] = { val: 0.0, }
    let bracket_bounds : Ref[@core.PanelFrame?] = { val: None, }
    // Voice underline fade, last state + line, and transcribing dash clock.
    let under_fade : Ref[Double] = { val: 0.0, }
    let under_last : Ref[(@core.Underline, @core.PanelFrame)?] = { val: None, }
    let dash_start_ms : Ref[Double] = { val: 0.0, }
    let was_flat : Ref[Bool] = { val: false, }
    // Edge tally fade, last state, and pop-in clock for the newest tick.
    let tally_fade : Ref[Double] = { val: 0.0, }
    let tally_last : Ref[@core.Tally?] = { val: None, }
    let tally_pop_start : Ref[Double] = { val: -1.0e9, }

    let card_now = fn() -> (@core.PanelFrame, Double) {
      match tween.val {
        Some((tw, start_ms)) => tw.sample((clock.val - start_ms).max(0.0))
        None => (st.val.card_frame, st.val.card_alpha)
      }
    }

    let flush_stage = fn() {
      root.send(Set(st.val))
      root.flush()
      root.relayout()
      sync_stage_subviews(agent_tvs, editors)
    }

    let set_world = fn(w : @core.World) {
      let prev_w = st.val.world
      let prev_count = prev_w.active_stack().notes.length()
      let next_count = w.active_stack().notes.length()
      if @core.mode_ends_note(w.mode) {
        active_passage.val = None
      } else if @core.note_starts(prev=prev_w.mode, next=w.mode) ||
        active_passage.val is None {
        if @host.rail_wanted(w.mode) && st.val.sel_len > 0 {
          active_passage.val = query_selection_rects(
            st.val.sel_start,
            st.val.sel_len,
          )
        }
      }
      // Track tally pop-in on newly kept notes.
      if @core.tally_should_pop(
          prev=@core.tally_for(prev_w),
          next=@core.tally_for(w),
          same_stack=true,
        ) {
        tally_pop_start.val = clock.val
      }

      let (cf, ca) = card_now()
      let shown = st.val.card is Some(_) && ca > 0.01
      let passage_bounds = active_passage.val.map(fn(p) { p.0 })
      // Reset note text height when entering a fresh note or changing body.
      if @ui.shows_note(w, passage_bounds is Some(_)) {
        note_text_h.val = 0.0
      }
      match
        stage_card_target(
          w,
          passage=passage_bounds,
          screen=stage_screen,
          note_text_h=note_text_h.val,
        ) {
        Some((target, beside)) => {
          let trans : @core.PanelTransition = if shown { Morph } else { Summon }
          // Measure real NoteEditor height once populated (temporarily forcing
          // card_alpha=1 so stage_view mounts the NoteEditor) so 2-line notes
          // size immediately (matching Panels::render).
          let mut final_target = target
          if @ui.shows_note(w, beside) {
            st.val = {
              ..st.val,
              world: w,
              card: Some(w),
              card_beside: beside,
              card_frame: target,
              card_alpha: 1.0,
            }
            flush_stage()
            if stage_card_target(
                w,
                passage=passage_bounds,
                screen=stage_screen,
                note_text_h=note_text_h.val,
              )
              is Some((measured, _)) {
              final_target = measured
            }
          }
          let plan = @core.plan_transition(
            trans,
            current=cf,
            current_alpha=ca,
            target=final_target,
          )
          if !plan.is_empty() {
            tween.val = Some((plan[0], clock.val))
          }
          let (init_f, init_a) = match tween.val {
            Some((tw, start_ms)) => tw.sample((clock.val - start_ms).max(0.0))
            None => (final_target, 1.0)
          }
          st.val = {
            ..st.val,
            world: w,
            card: Some(w),
            card_beside: beside,
            card_frame: init_f,
            card_alpha: init_a,
          }
        }
        None => {
          if shown {
            let trans : @core.PanelTransition = if next_count > prev_count {
              CollapseToDeck
            } else {
              Dismiss
            }
            let plan = @core.plan_transition(
              trans,
              current=cf,
              current_alpha=ca,
              target=cf,
            )
            if !plan.is_empty() {
              tween.val = Some((plan[0], clock.val))
            }
          }
          st.val = { ..st.val, world: w, }
        }
      }
    }

    let draw = fn(dt : Double) {
      clock.val += dt
      let (cf, ca) = card_now()
      st.val = { ..st.val, card_frame: cf, card_alpha: ca, }
      if ca <= 0.005 && @core.mode_hides_card(st.val.world.mode) {
        st.val = { ..st.val, card: None, card_alpha: 0.0, }
      }

      flush_stage()
      // If a live note wrapped onto an extra line (e.g. while typing), grow
      // its height immediately while keeping TopLeft pinned.
      if st.val.card is Some(cw) &&
        st.val.card_alpha > 0.01 &&
        @ui.shows_note(cw, st.val.card_beside) {
        let passage_bounds = active_passage.val.map(fn(p) { p.0 })
        if stage_card_target(
            cw,
            passage=passage_bounds,
            screen=stage_screen,
            note_text_h=note_text_h.val,
          )
          is Some((want, _)) &&
          (want.h - st.val.card_frame.h).abs() > 0.5 {
          let updated : @core.PanelFrame = {
            ..st.val.card_frame,
            y: st.val.card_frame.y + st.val.card_frame.h - want.h,
            h: want.h,
          }
          st.val = { ..st.val, card_frame: updated, }
          if tween.val is Some((tw, start_ms)) {
            tween.val = Some(({ ..tw, to: want, }, start_ms))
          }
          flush_stage()
        }
      }
      apply_stage_card_shadow(surface)

      let w = st.val.world
      // 1. Voice underline beside the passage's last line.
      let under_now = match (active_passage.val, @host.rail_wanted(w.mode)) {
        (Some((_, last_line)), true) =>
          @core.underline_for(w.mode, w.voice, w.meter).map(fn(u) {
            (u, last_line)
          })
        _ => None
      }
      let under_on = under_now is Some(_)
      if under_now is Some((u, line)) {
        if u is Flat && !was_flat.val {
          dash_start_ms.val = clock.val
        }
        was_flat.val = u is Flat
        under_last.val = Some((u, line))
      } else {
        was_flat.val = false
      }
      under_fade.val = fade_toward(
        under_fade.val,
        if under_on {
          1.0
        } else {
          0.0
        },
        dt,
        160.0,
      )
      match under_last.val {
        Some((u, line)) if under_fade.val > 0.005 => {
          let dash_phase = (clock.val - dash_start_ms.val) /
            @core.underline_dash_ms
          underline_view.update(u, line, dash_phase~, alpha=under_fade.val)
        }
        _ => underline_view.hide()
      }

      // 2. Ember bracket beside the passage, running down to the note's bottom
      //    edge whenever a note hangs below the passage.
      let bracket_on = @host.rail_wanted(w.mode) &&
        active_passage.val is Some(_)
      if bracket_on && active_passage.val is Some((pb, _)) {
        bracket_bounds.val = Some(pb)
      }
      bracket_fade.val = fade_toward(
        bracket_fade.val,
        if bracket_on {
          1.0
        } else {
          0.0
        },
        dt,
        if bracket_on {
          @host.rail_fade_in_s * 1000.0
        } else {
          @host.rail_fade_out_s * 1000.0
        },
      )
      match bracket_bounds.val {
        Some(pb) if bracket_fade.val > 0.005 => {
          let tail = if st.val.card_beside && ca > 0.01 {
            (pb.y - cf.y).max(0.0) * ca
          } else {
            0.0
          }
          bracket_view.update(pb, tail~, alpha=bracket_fade.val)
        }
        _ => bracket_view.hide()
      }

      // 3. Edge tally on the right edge of the staged window.
      let tally_now = @core.tally_for(w)
      if tally_now is Some(t) {
        tally_last.val = Some(t)
      }
      let tally_on = tally_now is Some(_)
      tally_fade.val = fade_toward(
        tally_fade.val,
        if tally_on {
          1.0
        } else {
          0.0
        },
        dt,
        160.0,
      )
      match tally_last.val {
        Some(t) if tally_fade.val > 0.005 => {
          let pop_t = @core.clamp01(
            (clock.val - tally_pop_start.val) / @core.tally_pop_ms,
          )
          ignore(
            tally_view.update(
              t,
              screen=stage_screen,
              pop_t~,
              alpha=tally_fade.val,
            ),
          )
        }
        _ => tally_view.hide()
      }

      if win.content_view() is Some(cv) {
        cv.layout_subtree_if_needed()
      }
      win.display_if_needed()
    }

    let play_at = fn(seconds : Double, f : Double, step : (Double) -> Unit) {
      let n = (seconds * f + 0.5).floor().to_int().max(1)
      for i in 0..<n {
        step((i + 1).to_double() / n.to_double())
        draw(1000.0 / f)
        cam.tick(fps=f.to_int()) catch {
          err => film_fail("demo", err)
        }
      }
    }
    let play = fn(seconds : Double, step : (Double) -> Unit) {
      play_at(seconds, fps, step)
    }
    let hold = fn(name : String, seconds : Double) {
      draw(frame_ms)
      cam.snap(name, hold=seconds, fade=0.0) catch {
        err => film_fail("demo", err)
      }
      clock.val += seconds * 1000.0 - frame_ms
    }
    let set_sel = fn(start : Int32, len : Int32) {
      st.val = { ..st.val, sel_start: start, sel_len: len, }
    }
    let set_hud = fn(hud : String) {
      if st.val.key_hud != hud {
        st.val = { ..st.val, key_hud: hud, }
      }
    }
    let speak = fn(
      seconds : Double,
      phrases : Array[(Double, Double)],
      each : (Double) -> Unit,
    ) {
      let ticks : Ref[Int32] = { val: 0, }
      play_at(seconds, 30.0, t => {
        let w2 = advance_speech_ticks(
          st.val.world,
          ticks,
          elapsed_ms=t * seconds * 1000.0,
          phrases~,
        )
        st.val = { ..st.val, world: w2, }
        each(t)
      })
    }

    // Initial layout so `query_selection_rects` knows exact glyph positions.
    draw(frame_ms)

    let q1 = "1. Cache tokens in localStorage so sessions survive reloads without hitting /auth/refresh."
    let q1_start = agent_proposal_text.find(q1).unwrap_or(52)
    let q1_len = q1.length()
    let q2 = "2. Retry failed 502 responses up to 3 times with exponential backoff in the fetch wrapper."
    let q2_start = agent_proposal_text.find(q2).unwrap_or(143)
    let q2_len = q2.length()

    // Exact top-left coordinates for cursor drags from NSLayoutManager.
    let line_cursor_span = fn(
      start : Int32,
      len : Int32,
    ) -> (Double, Double, Double) {
      match query_selection_rects(start, len) {
        Some((b, _)) => (b.x, b.x + b.w, stage_h - b.y - b.h * 0.5)
        None => (42.0, 580.0, 140.0)
      }
    }
    let (q1_x0, q1_x1, q1_y) = line_cursor_span(q1_start, q1_len)
    let (q2_x0, q2_x1, q2_y) = line_cursor_span(q2_start, q2_len)

    // 1. Reading the agent's proposal
    cam.point_xy(q1_x0, q1_y)
    hold("Reading agent output", 0.7)

    // 2. Select item 1
    play(0.45, t => {
      let e = @core.ease_out(t)
      set_sel(q1_start, (q1_len.to_double() * e).round().to_int())
      cam.point_xy(@core.lerp(q1_x0, q1_x1, e), q1_y)
    })
    hold("Selected first passage", 0.3)

    // 3. Speak a note (⌘E): ember bracket + live waveform underline under item 1
    let (w_down, _) = @core.step(
      st.val.world,
      @core.SpeakDown(selection=q1, now_ms=0L),
    )
    let (w_rec, _) = @core.step(w_down, @core.SpeakUp(now_ms=80L))
    cam.hide_cursor()
    set_hud("⌘E")
    set_world(w_rec)
    speak(2.1, [(0.2, 0.95), (1.2, 1.9)], t => if t > 0.3 { set_hud("") })

    // 4. Transcribing: flat dim line with travelling ember dash
    set_world(@core.step(st.val.world, @core.SpeakStopNow).0)
    play_at(0.75, 30.0, _ => ())

    // 5. Transcript beside passage: slim read-only note under item 1, bracket
    //    extending down to it, tick #1 pops into the right-edge tally.
    set_world(
      @core.step(
        st.val.world,
        @core.Final(
          take=st.val.world.take,
          "Don't put tokens in localStorage — use an HttpOnly cookie instead.",
        ),
      ).0,
    )
    play(0.32, _ => ())
    hold("Spoken transcript beside passage", 1.1)

    // Dismiss transcript note; tick #1 stays on the right edge.
    set_world(@core.step(st.val.world, @core.Cancel).0)
    play(0.22, _ => ())
    set_sel(0, 0)
    hold("First tick kept", 0.25)

    // 6. Select item 2 and type a note (⌃⌘N) directly under the passage
    cam.point_xy(q2_x0, q2_y)
    play(0.45, t => {
      let e = @core.ease_out(t)
      set_sel(q2_start, (q2_len.to_double() * e).round().to_int())
      cam.point_xy(@core.lerp(q2_x0, q2_x1, e), q2_y)
    })
    hold("Selected second passage", 0.25)

    cam.hide_cursor()
    set_hud("⌃⌘N")
    set_world(@core.step(st.val.world, @core.Capture(selection=q2)).0)
    play(0.3, _ => ())
    set_hud("")

    let typed_body = "Add jitter so retries don't stampede on recovery."
    let typed_chars : Array[Char] = typed_body.iter().collect()
    let mut prev_n = 0
    play_at(1.0, 24.0, t => {
      let n = (typed_chars.length().to_double() * t).round().to_int()
      if n != prev_n {
        prev_n = n
        let (w_ed, _) = @core.step(
          st.val.world,
          @core.Edit(String::from_array(typed_chars[:n])),
        )
        st.val = { ..st.val, world: w_ed, card: Some(w_ed), }
      }
    })
    hold("Typed note beside passage", 0.65)

    // Commit typed note (↩): collapses out, tick #2 pops into the tally.
    set_hud("↩")
    set_world(@core.step(st.val.world, @core.Commit).0)
    play(0.32, t => if t > 0.6 { set_hud("") })
    set_hud("")
    set_sel(0, 0)
    hold("Second tick kept", 0.3)

    // 7. Live screen annotation (⇧⌘S) while talking: click ripple, hold ⌥
    //    to draw a circle, an underline and an arrow, then ⇧⌘S to finish.
    set_world(@core.step(st.val.world, @core.AnnotateStart).0)
    cam.point_xy(200.0, 162.0)
    set_hud("⇧⌘S")
    st.val = { ..st.val, ann_status: "0:00 · 1 frame", }
    play_at(0.35, 24.0, _ => ())

    // 7a. Click on item #2: expanding click ripple (frame #2)
    set_hud("")
    st.val = { ..st.val, ann_status: "0:01 · 2 frames", }
    play_at(0.4, 24.0, t => {
      cc_sp_demo_ink_update(1, 200.0, 162.0, t, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
    })

    // 7b. Hold ⌥ to draw: freehand circle around "up to 3 times"
    set_hud("⌥")
    st.val = { ..st.val, ann_status: "0:02 · 3 frames", ann_draw: true, }
    play_at(0.85, 24.0, t => {
      let angle = -3.14159265 * 0.85 + t * (2.0 * 3.14159265 * 1.06)
      let rx = 58.0 + 3.0 * @math.sin(angle * 2.0)
      let ry = 14.5 + 1.5 * @math.cos(angle * 3.0)
      cam.point_xy(288.0 + rx * @math.cos(angle), 162.0 + ry * @math.sin(angle))
      cc_sp_demo_ink_update(1, 0.0, 0.0, 0.0, t, 1.0, 0.0, 0.0, 0.0, 0.0)
      if t > 0.5 && !st.val.ann_strokes {
        st.val = { ..st.val, ann_strokes: true, }
      }
    })

    // 7c. Circle fades while the underline goes under "in-memory map"
    set_hud("")
    st.val = { ..st.val, ann_status: "0:03 · 3 frames", }
    play_at(0.65, 24.0, t => {
      cam.point_xy(216.0 + 130.0 * t, 195.0 - 2.5 * @math.sin(t * 3.14159265))
      cc_sp_demo_ink_update(
        1,
        0.0,
        0.0,
        0.0,
        1.0,
        (1.0 - t) * (1.0 - t),
        t,
        1.0,
        0.0,
        0.0,
      )
    })

    // 7d. Arrow pointing at "in-memory map" (frame #4)
    st.val = { ..st.val, ann_status: "0:04 · 4 frames", }
    play_at(0.5, 24.0, t => {
      cam.point_xy(418.0 + (352.0 - 418.0) * t, 228.0 + (194.0 - 228.0) * t)
      cc_sp_demo_ink_update(1, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, t, 1.0)
    })

    // 7e. Tap ⇧⌘S to finish: fallback transcribing + preview capsules (no glow),
    //     tick #3 pops into the right-edge tally.
    cam.hide_cursor()
    set_hud("⇧⌘S")
    st.val = { ..st.val, ann_draw: false, }
    play_at(0.3, 24.0, _ => ())
    cc_sp_demo_ink_update(0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
    set_hud("")
    st.val = { ..st.val, ann_status: "", ann_strokes: false, }
    set_world(
      @core.step(
        st.val.world,
        @core.AnnotateFinish(
          image_path="Contact sheet: ~/Library/Caches/Sendpoint/attachments/contact-sheet.png\n- #1 (0:00) [start] — .../frame-01.png\n- #2 (0:01) [clicked] — .../frame-02.png\n- #3 (0:02) [marked] — .../frame-03.png\n- #4 (0:04) [marked] — .../frame-04.png",
        ),
      ).0,
    )
    play_at(0.5, 15.0, _ => ())
    set_world(
      @core.step(
        st.val.world,
        @core.Final(
          take=st.val.world.take,
          "Cap retries at 2 and keep Redis for rate limiting.",
        ),
      ).0,
    )
    play(0.32, _ => ())
    hold("Annotated voice transcript", 0.9)
    set_world(@core.step(st.val.world, @core.Cancel).0)
    play(0.22, _ => ())

    // 8. Click the reply box and paste all 3 stacked notes at once (⌃⌘V):
    //    Markdown fills the composer; right-edge ticks turn hollow with `⌘Z`.
    draw(frame_ms)
    cam.point_at("chat-composer", click=true) catch {
      _ => ()
    }
    hold("Focus reply box", 0.45)
    let (w_pasted, effects) = @core.step(
      st.val.world,
      @core.Paste(target_editable=true),
    )
    let mut exported = ""
    for eff in effects {
      if eff is @core.PasteText(md) {
        exported = md
      }
    }
    cam.hide_cursor()
    st.val = { ..st.val, pasted_reply: exported, }
    set_hud("⌃⌘V")
    set_world(w_pasted)
    play(0.3, _ => ())
    hold("Pasted stack with hollow ticks and ⌘Z undo", 0.7)
    set_hud("")
    hold("Undo window active", 1.3)

    cc_sp_demo_ink_detach()
    finish_stage_film(cam, options~, out_base~, label="demo", editors~, win~)
  })
  timers.after(180.0, fn() {
    @sys.sp_eprintln("Film demo timed out")
    @sys.sp_exit(1)
  })
  app.run()
}
