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
extern "C" fn cc_sp_demo_aurora_attach() -> Unit = "mbt_sp_demo_aurora_attach"

///|
extern "C" fn cc_sp_demo_aurora_detach() -> Unit = "mbt_sp_demo_aurora_detach"

///|
/// Redraw the staged aurora glow (around `glow` rect, top-left origin) and
/// the margin rail beside characters `rail_start ..+ rail_len` of the agent
/// text (see SPDemoAuroraView in stub_demo_ink.m).
extern "C" fn cc_sp_demo_aurora_update(
  gx : Double,
  gy : Double,
  gw : Double,
  gh : Double,
  radius : Double,
  glow_alpha : Double,
  glow_blur : Double,
  rail_start : Int32,
  rail_len : Int32,
  rail_alpha : Double,
  rail_halo : Double,
  phase : Double,
) -> Unit = "mbt_sp_demo_aurora_update"

///|
/// Everything one staged frame shows. `card` is the world the floating card
/// renders (kept while it animates out, after `world` has moved on), drawn
/// at `card_w` x `card_h`, `card_dy` px below its resting place, at
/// `card_alpha`.
struct StageModel {
  world : @core.World
  card : @core.World?
  card_w : Double
  card_h : Double
  card_dy : Double
  card_alpha : Double
  pulse : @UiNative.AnimValue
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
let stage_h : Double = 490.0

///|
/// Gap between the card's bottom edge and the stage's bottom edge.
let card_bottom : Double = 24.0

///|
/// Annotate HUD pill (matches SPAnnotateHudView: 436x40, fully rounded).
let hud_w : Double = 436.0

///|
let hud_h : Double = 40.0

///|
/// Card corner radius for a card `height` tall (as `panel_corner_radius`
/// in macos/host/panels.mbt): a full pill up to 44, 20 for the two- and
/// three-line transcript capsule, 14 for taller cards.
fn stage_corner_radius(height : Double) -> Double {
  if height <= 44.0 {
    height / 2.0
  } else if height <= 88.0 {
    20.0
  } else {
    14.0
  }
}

///|
/// Resting card size for `world` (None: the card is hidden).
fn stage_card_size(world : @core.World) -> (Double, Double)? {
  match world.mode {
    Recording(_, ..) | Transcribing(_, ..) | AnnotateTranscribing(..) =>
      Some((@ui.capsule_width, @ui.capsule_height))
    VoicePreview(note, ..) => Some(@ui.preview_capsule_size(note))
    PasteToast(_, ..) => Some((280.0, 44.0))
    Idle | Annotating(..) => None
    _ => Some((460.0, 148.0))
  }
}

///|
/// Capsule modes carry the aurora glow (Panels::sync_glow).
fn stage_glow_mode(mode : @core.Mode) -> Bool {
  mode
  is (Recording(_, ..)
  | Transcribing(_, ..)
  | AnnotateTranscribing(..)
  | VoicePreview(_, ..)
  | Annotating(..))
}

///|
/// Modes about the captured selection: the margin rail shows (rail_wanted).
fn stage_rail_mode(mode : @core.Mode) -> Bool {
  match mode {
    Recording(d, ..) | Transcribing(d, ..) => !d.quote.is_empty()
    VoicePreview(note, ..) => !note.quote.is_empty()
    _ => false
  }
}

///|
/// Simulated mic level (0..1 meter units) `t_s` seconds into a take:
/// phrases of syllable-rate bursts over a quiet room, with real pauses so
/// the glow breathes while speaking and calms between phrases.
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
/// The live-annotate overlay: coral frame border plus the plain graphite
/// HUD capsule (its aurora glow is drawn by the stage's aurora view).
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
fn stage_view(m : StageModel) -> @Ui.ViewNode[StageMsg, @Ui.NoEnv] {
  let layers : Array[@Ui.ViewNode[StageMsg, @Ui.NoEnv]] = [
    stage_chat_backdrop(m),
    // Aurora glow + margin rail, above the chat and below the card.
    @UiNative.custom_view("demo-aurora", grow=true, testid="demo-aurora"),
  ]
  if m.world.mode is @core.Annotating(..) {
    layers.push(stage_annotate_overlay(m))
  }
  if m.card is Some(card_world) && m.card_alpha > 0.01 {
    // Staged demo: hints stay shown, as if the pointer rests on the card.
    let card_m : @ui.CardModel = {
      ..@ui.CardModel::new(card_world),
      pulse: m.pulse,
      hints: @UiNative.AnimValue::new(1.0),
    }
    let card_node = @ui.card_view(card_m).map(fn(_msg) { StageMsg::Card })
    let radius = stage_corner_radius(m.card_h).round().to_int()
    let body = @UiNative.vstack(
      width=m.card_w,
      height=m.card_h,
      class="bg-[#1C1C1E] rounded-[\{radius}px] border border-[#FFFFFF12]",
      testid="stage-card",
      [card_node],
    )
    layers.push(
      @UiNative.vstack(
        grow=true,
        align=Center,
        justify=End,
        padding=@UiNative.Insets::make(bottom=card_bottom - m.card_dy),
        [
          if m.card_alpha < 0.999 {
            @UiNative.with_opacity(body, m.card_alpha)
          } else {
            body
          },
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
/// A card frame tween on the film clock: size, offset below rest, alpha.
struct CardTween {
  from : (Double, Double, Double, Double)
  to : (Double, Double, Double, Double)
  start_ms : Double
  dur_ms : Double
  ease_in : Bool
}

///|
fn CardTween::sample(
  self : CardTween,
  now_ms : Double,
) -> (Double, Double, Double, Double) {
  let t = if self.dur_ms <= 0.0 {
    1.0
  } else {
    @core.clamp01((now_ms - self.start_ms) / self.dur_ms)
  }
  let p = if self.ease_in { @core.ease_in(t) } else { @core.ease_out(t) }
  let (w0, h0, d0, a0) = self.from
  let (w1, h1, d1, a1) = self.to
  (
    @core.lerp(w0, w1, p),
    @core.lerp(h0, h1, p),
    @core.lerp(d0, d1, p),
    @core.lerp(a0, a1, p),
  )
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
fn film_fail(err : Error) -> Unit {
  @sys.sp_eprintln("Film demo failed: \{err}")
  @sys.sp_exit(1)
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
/// Encode the reel as `path` with img2webp like `Camera::to_webp`, but
/// lossless: lossy diff frames treat nearly unchanged blocks as unchanged,
/// which smears the soft glow into blocky streaks and leaves ghosts of a
/// card that just faded out. (The glow is redrawn in steps to keep the
/// lossless diffs small.) False when img2webp is missing or fails; the
/// caller then falls back to the camera's own encoder.
fn write_demo_webp(reel : @Film.Reel, fps : Int32, path : String) -> Bool {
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
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::prohibited(),
    ),
  )
  @UiAppKit.set_app_appearance(app, Some(true))

  let rect = @CoreFoundation.CGRect::new(-30000.0, -30000.0, stage_w, stage_h)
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
  surface.define_view(
    "demo-aurora",
    @UiNativeReconciler.CustomViewSpec::make(create=fn() {
      let id = (ops.create_node)(@UiNative.NativeKind::Custom("demo-aurora"))
      if surface.view_of(id) is Some(container) {
        // Tag for mbt_sp_demo_aurora_attach, which adds the drawing view.
        container.set_tool_tip(Some(@Foundation.NSString::of("sp-demo-aurora")))
      }
      id
    }),
  )

  let pulse = @UiNative.AnimValue::new(1.0)
  let ready : @core.World = { ..@core.World::default(), voice: @core.Ready, }
  let blank : StageModel = {
    world: ready,
    card: None,
    card_w: 0.0,
    card_h: 0.0,
    card_dy: 0.0,
    card_alpha: 0.0,
    pulse,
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
  cc_sp_demo_aurora_attach()
  cc_sp_demo_ink_attach()

  let timers = @host.Timers::new()
  timers.after(0.15, fn() {
    let options = @FilmAppKit.Options::from_env() catch {
      err => {
        @sys.sp_eprintln("Film demo failed: \{err}")
        @sys.sp_exit(2)
        @FilmAppKit.Options::default()
      }
    }
    // The WebP is encoded here (write_demo_webp), the rest by the camera.
    let cam = @FilmAppKit.Camera::new(
      surface,
      title="Sendpoint: select, speak over text, paste all at once",
      options={ ..options, webp: false, },
    )
    let fps = cam.fps().to_double()
    let frame_ms = 1000.0 / fps

    // ---- Stage state, advanced on the film's own clock ----------------
    let clock : Ref[Double] = { val: 0.0, }
    let st : Ref[StageModel] = { val: blank, }
    let tween : Ref[CardTween?] = { val: None, }
    // Glow: on/off fade (0..1) and the eased speech level driving it.
    let glow_fade : Ref[Double] = { val: 0.0, }
    let voice : Ref[Double] = { val: 0.0, }
    // Rail: fade (0..1) and the selection it hugs (kept while fading out).
    let rail_fade : Ref[Double] = { val: 0.0, }
    let rail_sel : Ref[(Int32, Int32)] = { val: (0, 0), }
    let mic_level : Ref[Double] = { val: 0.0, }

    let card_now = fn() -> (Double, Double, Double, Double) {
      match tween.val {
        Some(tw) => tw.sample(clock.val)
        None =>
          (st.val.card_w, st.val.card_h, st.val.card_dy, st.val.card_alpha)
      }
    }
    // Change the world, planning the card's motion like core's
    // classify_transition / plan_transition: summon 220ms ease-out from
    // 10px low, morph 260ms ease-out, dismiss 160ms ease-in 6px down.
    let set_world = fn(w : @core.World) {
      let (cw, ch, cdy, ca) = card_now()
      let shown = st.val.card is Some(_) && ca > 0.01
      match stage_card_size(w) {
        Some((tw, th)) => {
          tween.val = Some({
            from: if shown {
              (cw, ch, cdy, ca)
            } else {
              (tw, th, 10.0, 0.0)
            },
            to: (tw, th, 0.0, 1.0),
            start_ms: clock.val,
            dur_ms: if shown {
              260.0
            } else {
              220.0
            },
            ease_in: false,
          })
          st.val = { ..st.val, world: w, card: Some(w), }
        }
        None => {
          if shown {
            tween.val = Some({
              from: (cw, ch, cdy, ca),
              to: (cw, ch, cdy + 6.0, 0.0),
              start_ms: clock.val,
              dur_ms: 160.0,
              ease_in: true,
            })
          }
          // The card keeps showing its last world while it leaves.
          st.val = { ..st.val, world: w, }
        }
      }
    }
    // Advance the clock-driven effects by one frame and draw.
    // The glow and rail are redrawn in steps (`glow_step_ms`) rather than
    // every frame, except while something moves or fades: the WebP is
    // lossless, and a soft glow that changes every frame makes it large.
    let glow_step_ms = 1000.0 / 6.0
    let aurora_at : Ref[Double] = { val: -1.0e9, }
    let draw = fn(dt : Double) {
      clock.val += dt
      let (cw, ch, cdy, ca) = card_now()
      st.val = {
        ..st.val,
        card_w: cw,
        card_h: ch,
        card_dy: cdy,
        card_alpha: ca,
      }
      let mode = st.val.world.mode
      let recording = mode is (@core.Recording(_, ..) | @core.Annotating(..))
      let target = if recording {
        @core.speech_amp(@core.gate_level(mic_level.val))
      } else {
        0.0
      }
      voice.val = @core.ease_toward(voice.val, target, dt)
      let glow_on = stage_glow_mode(mode)
      glow_fade.val = fade_toward(
        glow_fade.val,
        if glow_on {
          1.0
        } else {
          0.0
        },
        dt,
        if glow_on {
          250.0
        } else {
          200.0
        },
      )
      let rail_on = stage_rail_mode(mode) && st.val.sel_len > 0
      if rail_on {
        rail_sel.val = (st.val.sel_start, st.val.sel_len)
      }
      rail_fade.val = fade_toward(
        rail_fade.val,
        if rail_on {
          1.0
        } else {
          0.0
        },
        dt,
        if rail_on {
          200.0
        } else {
          160.0
        },
      )
      let l = voice.val
      // The glow sits around the annotate HUD while annotating, else
      // around the card (and leaves with it).
      let (gx, gy, gw, gh, galpha) = if mode is @core.Annotating(..) {
        (
          (stage_w - hud_w) * 0.5,
          stage_h - card_bottom - hud_h,
          hud_w,
          hud_h,
          1.0,
        )
      } else {
        ((stage_w - cw) * 0.5, stage_h - card_bottom - ch + cdy, cw, ch, ca)
      }
      let halo = if mode is @core.Recording(_, ..) {
        @core.lerp(0.12, 0.5, l)
      } else {
        0.2
      }
      let phase = clock.val / 3500.0 - (clock.val / 3500.0).floor()
      let s = st.val
      root.send(Set(s))
      root.flush()
      root.relayout()
      for _, pair in agent_tvs {
        let (c, tv) = pair
        let b = c.bounds()
        if b.size.width > 0.0 && b.size.height > 0.0 {
          tv.as_nsview().set_frame(b)
        }
      }
      let tweening = match tween.val {
        Some(tw) => clock.val <= tw.start_ms + tw.dur_ms + frame_ms
        None => false
      }
      let fading = (v : Double) => v > 0.0 && v < 1.0
      let moving = tweening || fading(glow_fade.val) || fading(rail_fade.val)
      if moving || clock.val - aurora_at.val >= glow_step_ms - 0.5 {
        aurora_at.val = clock.val
        cc_sp_demo_aurora_update(
          gx,
          gy,
          gw,
          gh,
          stage_corner_radius(gh),
          glow_fade.val * galpha * @core.lerp(0.18, 0.55, l),
          @core.lerp(12.0, 26.0, l),
          rail_sel.val.0,
          rail_sel.val.1,
          rail_fade.val,
          halo,
          phase,
        )
      }
      if win.content_view() is Some(cv) {
        cv.layout_subtree_if_needed()
      }
      win.display_if_needed()
    }
    // Record `seconds` of smooth motion; `step(t)` runs before each frame
    // with t in (0, 1]; `play_at` takes a lower frame rate for calm stretches.
    // SP_FILM_DUMP=dir: also write every captured frame there as a PNG
    // (for checking the raw frames before WebP encoding).
    let dump_dir = @Foundation.NSProcessInfo::process_info()
      .environment()
      .get_str("SP_FILM_DUMP")
    let dump_last = fn() {
      if dump_dir is Some(dir) {
        let frames = cam.reel().frames
        let n = frames.length()
        if n > 0 {
          ignore(
            @Foundation.NSData::from_bytes(frames[n - 1].png).write_to_file(
              "\{dir}/\{n - 1}.png",
            ),
          )
        }
      }
    }
    // Per captured frame: in (or just after) a transition, for the encoder.
    let play_at = fn(seconds : Double, f : Double, step : (Double) -> Unit) {
      let n = (seconds * f + 0.5).floor().to_int().max(1)
      for i in 0..<n {
        step((i + 1).to_double() / n.to_double())
        draw(1000.0 / f)
        cam.tick(fps=f.to_int()) catch {
          err => film_fail(err)
        }
        dump_last()
      }
    }
    let play = fn(seconds : Double, step : (Double) -> Unit) {
      play_at(seconds, fps, step)
    }
    // Stretches where the glow is lit run at a lower frame rate: the glow
    // changes every frame and dominates the WebP's size.
    let glow_fps = 30.0
    let play_glow = fn(seconds : Double, step : (Double) -> Unit) {
      play_at(seconds, glow_fps, step)
    }
    // A held still (nothing moves): one frame shown for `seconds`.
    let hold = fn(name : String, seconds : Double) {
      draw(frame_ms)
      cam.snap(name, hold=seconds, fade=0.0) catch {
        err => film_fail(err)
      }
      dump_last()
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
    // Speak for `seconds` with the given phrase timing: meter ticks at the
    // core's 33ms rate feed both the capsule timer and the glow.
    let speak = fn(
      seconds : Double,
      phrases : Array[(Double, Double)],
      each : (Double) -> Unit,
    ) {
      let mut ticks = 0
      play_at(seconds, glow_fps, t => {
        let el = t * seconds * 1000.0
        while (ticks * @core.meter_tick_ms).to_double() < el {
          let lvl = demo_speech_level(
            (ticks * @core.meter_tick_ms).to_double() / 1000.0,
            phrases,
          )
          mic_level.val = lvl
          let (w2, _) = @core.step(st.val.world, @core.MeterTick(lvl))
          // Same card size: refresh what it shows without a new tween.
          st.val = {
            ..st.val,
            world: w2,
            card: if w2.mode is @core.Recording(_, ..) {
              Some(w2)
            } else {
              st.val.card
            },
          }
          ticks += 1
        }
        each(t)
      })
      mic_level.val = 0.0
    }

    let q1 = "1. Cache tokens in localStorage so sessions survive reloads without hitting /auth/refresh."
    let q1_start = agent_proposal_text.find(q1).unwrap_or(52)
    let q1_len = q1.length()

    // 1. Reading the agent's proposal
    cam.point_xy(42.0, 140.0)
    hold("Reading agent output", 0.8)

    // 2. Mouse-drag selection across item 1 (line 3: y ≈ 140)
    play(0.5, t => {
      let e = @core.ease_out(t)
      set_sel(q1_start, (q1_len.to_double() * e).round().to_int())
      cam.point_xy(42.0 + (578.0 - 42.0) * e, 140.0)
    })
    hold("Selected first passage", 0.35)

    // 3. ⌘E: the capsule rises, the rail lights beside the selection, and
    //    the glow breathes with the voice (pauses calm it).
    let (w_down, _) = @core.step(
      st.val.world,
      @core.SpeakDown(selection=q1, now_ms=0L),
    )
    let (w_rec, _) = @core.step(w_down, @core.SpeakUp(now_ms=80L))
    cam.hide_cursor()
    set_hud("⌘E")
    set_world(w_rec)
    speak(2.2, [(0.25, 1.0), (1.3, 1.95)], t => if t > 0.3 { set_hud("") })

    // 4. Stop: Transcribing, glow calms.
    set_world(@core.step(st.val.world, @core.SpeakStopNow).0)
    play_at(0.6, 15.0, _ => ())

    // 5. Transcript: the capsule widens to fit up to three lines.
    set_world(
      @core.step(
        st.val.world,
        @core.Final(
          take=st.val.world.take,
          "Don't put tokens in localStorage — use an HttpOnly cookie instead.",
        ),
      ).0,
    )
    play(0.3, _ => ())
    hold("Transcript 1", 1.2)

    // 6. The card leaves; rail and glow fade out with it.
    set_world(@core.step(st.val.world, @core.Cancel).0)
    play(0.25, _ => ())
    set_sel(0, 0)
    st.val = { ..st.val, card: None, }
    hold("Note saved", 0.3)

    // 7. Live screen annotation (⇧⌘S) while talking: click ripple, hold ⌥
    //    to draw a circle, an underline and an arrow, then ⇧⌘S to finish.
    set_world(@core.step(st.val.world, @core.AnnotateStart).0)
    cam.point_xy(200.0, 162.0)
    set_hud("⇧⌘S")
    st.val = { ..st.val, ann_status: "0:00 · 1 frame", }
    let ann_phrases = [(0.2, 1.3), (1.6, 2.9)]
    let ann_t0 = clock.val
    let ann_level = fn() {
      mic_level.val = demo_speech_level(
        (clock.val - ann_t0) / 1000.0,
        ann_phrases,
      )
    }
    play_glow(0.4, _ => ann_level())

    // 7a. Click on item #2: expanding click ripple (frame #2)
    set_hud("")
    st.val = { ..st.val, ann_status: "0:01 · 2 frames", }
    play_glow(0.45, t => {
      ann_level()
      cc_sp_demo_ink_update(1, 200.0, 162.0, t, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
    })

    // 7b. Hold ⌥ to draw: freehand circle around "up to 3 times"
    set_hud("⌥")
    st.val = { ..st.val, ann_status: "0:02 · 3 frames", ann_draw: true, }
    play_glow(0.9, t => {
      ann_level()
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
    play_glow(0.7, t => {
      ann_level()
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
    play_glow(0.55, t => {
      ann_level()
      cam.point_xy(418.0 + (352.0 - 418.0) * t, 228.0 + (194.0 - 228.0) * t)
      cc_sp_demo_ink_update(1, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, t, 1.0)
    })

    // 7e. Release ⌥, tap ⇧⌘S to finish.
    cam.hide_cursor()
    set_hud("⇧⌘S")
    st.val = { ..st.val, ann_draw: false, }
    play_glow(0.4, _ => ann_level())
    mic_level.val = 0.0
    cc_sp_demo_ink_update(0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
    set_hud("")
    st.val = { ..st.val, ann_status: "", ann_strokes: false, }
    set_world(
      @core.step(
        st.val.world,
        @core.AnnotateFinish(
          image_path="Contact sheet: /Users/you/Library/Caches/Sendpoint/attachments/2026-12-05-204512/contact-sheet.png\n- #1 (0:00) [start] — .../frame-01.png\n- #2 (0:01) [clicked] — .../frame-02.png\n- #3 (0:02) [marked] — .../frame-03.png\n- #4 (0:04) [marked] — .../frame-04.png",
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
    play(0.3, _ => ())
    hold("Transcript 2", 0.9)
    set_world(@core.step(st.val.world, @core.Cancel).0)
    play(0.25, _ => ())
    st.val = { ..st.val, card: None, }

    // 8. Focus the reply box and paste all stacked notes at once (⌃⌘V)
    draw(frame_ms)
    cam.point_at("chat-composer", click=true) catch {
      _ => ()
    }
    hold("Focus reply box", 0.5)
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
    hold("Paste stack (⌃⌘V)", 1.3)
    set_hud("")
    set_world(@core.step(st.val.world, @core.Cancel).0)
    play(0.2, _ => ())
    st.val = { ..st.val, card: None, }
    hold("Ready to send", 1.2)

    let written = cam.write(out_base) catch {
      err => {
        film_fail(err)
        []
      }
    }
    if options.webp {
      let path = "\{out_base}.webp"
      if write_demo_webp(cam.reel(), options.fps, path) {
        written.push(path)
      } else {
        cam.to_webp(path) catch {
          err => film_fail(err)
        }
        written.push(path)
      }
    }
    cc_sp_demo_ink_detach()
    cc_sp_demo_aurora_detach()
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
