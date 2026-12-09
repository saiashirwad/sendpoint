///|
/// The edge tally: a small dark tab flush with the right edge of the screen
/// showing one tick per kept note in the active stack, or hollow ticks plus a
/// clickable `⌘Z` chip while a paste/clear undo window is open. Hovering the
/// tab (or opening the queue via `↑` / status menu) unfurls a sibling panel of
/// note slips to the left of the tab. Neither panel activates the app; the
/// slips panel only takes keyboard focus when the user clicks into a slip body
/// to edit it in place.

///|
/// Clear space kept left of the tab inside the overlay window so the 2.6×
/// pop-in scale animation is never clipped.
let tally_pop_pad_left : Double = 24.0

///|
/// Clear vertical margin above and below the tally inside the overlay window.
let tally_win_pad_y : Double = 8.0

///|
/// Clear margin left of the `⌘Z` undo chip inside the overlay window.
let tally_undo_pad_left : Double = 8.0

///|
let tally_undo_font_size : Double = 10.0

///|
let tally_fade_in_s : Double = 0.16

///|
let tally_fade_out_s : Double = 0.16

///|
/// Poll cadence (seconds) for pointer hover over the click-through tally tab.
let tally_hover_poll_s : Double = 0.05

///|
let tally_panel_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
let slips_panel_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
let tally_passthrough_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
let tally_undo_chip_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
let tally_undo_handlers : Map[@Objc2Runtime.Object, () -> Unit] = Map([])

///|
fn tally_surface_ns_color() -> @AppKit.NSColor {
  @AppKit.NSColor::color_with_srgb_red(
    28.0 / 255.0,
    green=28.0 / 255.0,
    blue=30.0 / 255.0,
    alpha=1.0,
  )
}

///|
fn tally_hairline_cg_color() -> @CoreGraphics.CGColor {
  @AppKit.NSColor::color_with_srgb_red(1.0, green=1.0, blue=1.0, alpha=0.10).cg_color()
}

///|
fn tally_ink_color(alpha : Double) -> @AppKit.NSColor {
  @AppKit.NSColor::color_with_srgb_red(
    242.0 / 255.0,
    green=242.0 / 255.0,
    blue=240.0 / 255.0,
    alpha~,
  )
}

///|
fn point_in_panel(pt : @CoreFoundation.CGPoint, f : @core.PanelFrame) -> Bool {
  f.w > 0.0 &&
  f.h > 0.0 &&
  pt.x >= f.x &&
  pt.x <= f.x + f.w &&
  pt.y >= f.y &&
  pt.y <= f.y + f.h
}

///|
fn make_nonactivating_panel(
  decl_slot : Ref[@Objc2Runtime.ClassDecl?],
  class_name : String,
  rect : @CoreFoundation.CGRect,
  can_become_key~ : Bool,
  has_shadow~ : Bool,
) -> @AppKit.NSWindow {
  let decl = match decl_slot.val {
    Some(d) => d
    None => {
      let d = @Objc2Runtime.ClassDecl::deriving(
          "\{class_name}_\{@Objc2Runtime.image_id()}",
          @AppKit.NSPanel::static_class(),
        )
        |> @AppKit.NSWindow::on_can_become_key_window(fn(_w) { can_become_key })
        |> @AppKit.NSWindow::on_can_become_main_window(fn(_w) { false })
      decl_slot.val = Some(d)
      d
    }
  }
  let style = @AppKit.NSWindowStyleMask::borderless() |
    @AppKit.NSWindowStyleMask::nonactivating_panel()
  let panel = match
    decl.instance_with(fn(obj) {
      Some(
        @AppKit.NSPanel::from_object(obj)
        .init_with_content_rect(
          rect,
          style_mask=style,
          backing=@AppKit.NSBackingStoreType::buffered(),
          defer_=false,
        )
        .as_object(),
      )
    }) {
    Some(obj) => @AppKit.NSPanel::from_object(obj)
    None =>
      @AppKit.NSPanel::alloc().init_with_content_rect(
        rect,
        style_mask=style,
        backing=@AppKit.NSBackingStoreType::buffered(),
        defer_=false,
      )
  }
  panel.set_becomes_key_only_if_needed(true)
  let win = panel.as_nswindow()
  configure_floating_window(win, has_shadow~)
  win
}

///|
fn make_tally_panel(rect : @CoreFoundation.CGRect) -> @AppKit.NSWindow {
  make_nonactivating_panel(
    tally_panel_decl,
    "SendpointTallyPanel",
    rect,
    can_become_key=false,
    has_shadow=false,
  )
}

///|
/// Non-activating sibling panel for the slips column: only becomes key when
/// the user clicks an editable slip body (`becomes_key_only_if_needed = true`),
/// never becomes main, and never activates the app.
fn make_slips_panel(
  rect : @CoreFoundation.CGRect,
  offscreen~ : Bool,
) -> @AppKit.NSWindow {
  let win = make_nonactivating_panel(
    slips_panel_decl,
    "SendpointSlipsPanel",
    rect,
    can_become_key=true,
    has_shadow=!offscreen,
  )
  win.set_autorecalculates_key_view_loop(false)
  win.set_initial_first_responder(None)
  win
  .as_nsappearancecustomization()
  .set_appearance(
    @AppKit.NSAppearance::appearance_named("NSAppearanceNameDarkAqua"),
  )
  win
}

///|
fn make_passthrough_view(rect : @CoreFoundation.CGRect) -> @AppKit.NSView {
  let decl = match tally_passthrough_decl.val {
    Some(d) => d
    None => {
      let d = @Objc2Runtime.ClassDecl::deriving(
          "SendpointTallyPassthrough_\{@Objc2Runtime.image_id()}",
          @AppKit.NSView::static_class(),
        )
        |> @AppKit.NSView::on_hit_test(fn(_me, _pt) { None })
      tally_passthrough_decl.val = Some(d)
      d
    }
  }
  let view = match decl.instance() {
    Some(obj) => @AppKit.NSView::from_object(obj)
    None => @AppKit.NSView::with_frame(rect)
  }
  view.set_frame(rect)
  view.set_wants_layer(true)
  view
}

///|
fn make_undo_chip_view(
  rect : @CoreFoundation.CGRect,
  on_undo : (() -> Unit)?,
) -> @AppKit.NSView {
  let decl = match tally_undo_chip_decl.val {
    Some(d) => d
    None => {
      let d = @Objc2Runtime.ClassDecl::deriving(
          "SendpointTallyUndoChip_\{@Objc2Runtime.image_id()}",
          @AppKit.NSView::static_class(),
        )
        |> @AppKit.NSView::on_accepts_first_mouse(fn(_me, _ev) { true })
        |> @AppKit.NSView::on_mouse_down_can_move_window(fn(_me) { false })
        |> @AppKit.NSView::on_hit_test(fn(me, pt) {
          if !me.is_hidden() && point_in_rect(pt, me.frame()) {
            Some(me)
          } else {
            None
          }
        })
        |> @AppKit.NSResponder::on_mouse_down(fn(me, _ev) {
          if tally_undo_handlers.get(me.as_object()) is Some(handler) {
            handler()
          }
        })
      tally_undo_chip_decl.val = Some(d)
      d
    }
  }
  let view = match decl.instance() {
    Some(obj) => @AppKit.NSView::from_object(obj)
    None => @AppKit.NSView::with_frame(rect)
  }
  view.set_frame(rect)
  view.set_wants_layer(true)
  if on_undo is Some(handler) {
    tally_undo_handlers[view.as_object()] = handler
  }
  view
}

///|
fn pop_tick(layer : @QuartzCore.CALayer) -> Unit {
  let timing = @QuartzCore.CAMediaTimingFunction::function_with_control_points(
    0.2, 0.8, 0.2, 1.0,
  )
  let dur = @core.tally_pop_ms / 1000.0
  let scale = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("transform.scale")),
  )
  scale.set_from_value(
    Some(
      @Foundation.NSNumber::number_with_double(@core.tally_pop_scale).as_nsobject(),
    ),
  )
  scale.set_to_value(
    Some(@Foundation.NSNumber::number_with_double(1.0).as_nsobject()),
  )
  scale.as_camediatiming().set_duration(dur)
  scale.as_caanimation().set_timing_function(Some(timing))
  layer.add_animation(scale.as_caanimation(), for_key=ns_str("tallyPopScale"))
  let alpha = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("opacity")),
  )
  alpha.set_from_value(
    Some(@Foundation.NSNumber::number_with_double(0.1).as_nsobject()),
  )
  alpha.set_to_value(
    Some(@Foundation.NSNumber::number_with_double(1.0).as_nsobject()),
  )
  alpha.as_camediatiming().set_duration(dur)
  alpha.as_caanimation().set_timing_function(Some(timing))
  layer.add_animation(alpha.as_caanimation(), for_key=ns_str("tallyPopOpacity"))
}

///|
fn animate_slips_in(layer : @QuartzCore.CALayer) -> Unit {
  let timing = @QuartzCore.CAMediaTimingFunction::function_with_control_points(
    0.2, 0.8, 0.2, 1.0,
  )
  layer.remove_all_animations()
  @QuartzCore.CATransaction::without_actions(fn() { layer.set_opacity(1.0) })
  let alpha = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("opacity")),
  )
  alpha.set_from_value(
    Some(@Foundation.NSNumber::number_with_double(0.0).as_nsobject()),
  )
  alpha.set_to_value(
    Some(@Foundation.NSNumber::number_with_double(1.0).as_nsobject()),
  )
  alpha.as_camediatiming().set_duration(@core.slips_fade_ms / 1000.0)
  alpha.as_caanimation().set_timing_function(Some(timing))
  layer.add_animation(alpha.as_caanimation(), for_key=ns_str("slipsFadeIn"))

  let slide = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("transform.translation.x")),
  )
  slide.set_from_value(
    Some(
      @Foundation.NSNumber::number_with_double(@core.slips_slide_dx).as_nsobject(),
    ),
  )
  slide.set_to_value(
    Some(@Foundation.NSNumber::number_with_double(0.0).as_nsobject()),
  )
  slide.as_camediatiming().set_duration(@core.slips_slide_ms / 1000.0)
  slide.as_caanimation().set_timing_function(Some(timing))
  layer.add_animation(slide.as_caanimation(), for_key=ns_str("slipsSlideIn"))
}

///|
fn animate_slips_out(layer : @QuartzCore.CALayer) -> Unit {
  let timing = @QuartzCore.CAMediaTimingFunction::function_with_control_points(
    0.2, 0.8, 0.2, 1.0,
  )
  let from_op = layer.opacity()
  layer.remove_all_animations()
  @QuartzCore.CATransaction::without_actions(fn() { layer.set_opacity(0.0) })
  let alpha = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("opacity")),
  )
  alpha.set_from_value(
    Some(@Foundation.NSNumber::number_with_double(from_op).as_nsobject()),
  )
  alpha.set_to_value(
    Some(@Foundation.NSNumber::number_with_double(0.0).as_nsobject()),
  )
  alpha.as_camediatiming().set_duration(@core.slips_fade_ms / 1000.0)
  alpha.as_caanimation().set_timing_function(Some(timing))
  layer.add_animation(alpha.as_caanimation(), for_key=ns_str("slipsFadeOut"))

  let slide = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("transform.translation.x")),
  )
  slide.set_from_value(
    Some(@Foundation.NSNumber::number_with_double(0.0).as_nsobject()),
  )
  slide.set_to_value(
    Some(
      @Foundation.NSNumber::number_with_double(@core.slips_slide_dx).as_nsobject(),
    ),
  )
  slide.as_camediatiming().set_duration(@core.slips_fade_ms / 1000.0)
  slide.as_caanimation().set_timing_function(Some(timing))
  layer.add_animation(slide.as_caanimation(), for_key=ns_str("slipsSlideOut"))
}

///|
pub fn unbezel_slip_fields(cs : @UiAppKit.AppKitSurface) -> Unit {
  let font = @AppKit.NSFont::system_font_of_size(12.5)
  let bg = tally_surface_ns_color()
  let mut i : Int32 = 0
  while cs.node_by_testid("slip-body-\{i}") is Some(id) {
    if cs.view_of(id) is Some(v) {
      let tf = @AppKit.NSTextField::from_object(v.as_object())
      if tf.as_nscontrol().current_editor() is None {
        tf.set_bezeled(false)
        tf.set_bordered(false)
        tf.set_draws_background(true)
        tf.set_background_color(Some(bg))
        tf.set_maximum_number_of_lines(0L)
        tf.as_nscontrol().set_font(Some(font))
        tf.as_nscontrol().set_uses_single_line_mode(false)
        tf
        .as_nscontrol()
        .set_line_break_mode(@AppKit.NSLineBreakMode::by_word_wrapping())
        if tf.as_nscontrol().cell() is Some(cell) {
          cell.set_wraps(true)
          cell.set_scrollable(false)
        }
        tf.set_preferred_max_layout_width(@core.slip_text_width)
        v.set_focus_ring_type(@AppKit.NSFocusRingType::none())
      }
    }
    i += 1
  }
}

///|
fn find_slip_index_for_object(
  cs : @UiAppKit.AppKitSurface,
  obj : @Objc2Runtime.Object,
) -> Int32? {
  let mut i : Int32 = 0
  while cs.node_by_testid("slip-body-\{i}") is Some(id) {
    if cs.view_of(id) is Some(v) && v.as_object() == obj {
      return Some(i)
    }
    i += 1
  }
  None
}

///|
/// Embeddable edge-tally view (flush right-edge tab, right-aligned solid or
/// hollow ticks, and post-paste `⌘Z` undo chip) shared between the floating
/// `EdgeTally` window and offscreen film stages.
pub struct TallyView {
  priv root : @AppKit.NSView
  /// Clipped container for `tab_bg` so its right-edge hairline is cut flush.
  priv tab_clip : @AppKit.NSView
  priv tab_bg : @QuartzCore.CALayer
  /// Unmasked view holding tick `CALayer`s above `tab_clip` so pop-in scale
  /// can overshoot past the tab's left edge.
  priv ticks_view : @AppKit.NSView
  priv ticks : Array[@QuartzCore.CALayer]
  priv undo_chip : @AppKit.NSView
  priv undo_label : @AppKit.NSTextField
}

///|
pub fn TallyView::new(on_undo? : () -> Unit) -> TallyView {
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, 64.0, 40.0)
  let root = make_passthrough_view(rect)
  root.set_autoresizing_mask(
    @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
    @AppKit.NSAutoresizingMaskOptions::view_height_sizable(),
  )
  let tab_clip = make_passthrough_view(rect)
  if tab_clip.layer() is Some(layer) {
    layer.set_masks_to_bounds(true)
  }
  let tab_bg = @QuartzCore.CALayer::new()
  tab_bg.set_background_color(Some(tally_surface_ns_color().cg_color()))
  tab_bg.set_corner_radius(@core.tally_corner_radius)
  tab_bg.set_corner_curve(
    @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
  )
  tab_bg.set_masked_corners(
    @QuartzCore.CACornerMask::layer_min_x_min_y_corner() |
    @QuartzCore.CACornerMask::layer_min_x_max_y_corner(),
  )
  tab_bg.set_border_width(1.0)
  tab_bg.set_border_color(Some(tally_hairline_cg_color()))
  tab_bg.set_contents_scale(2.0)
  if tab_clip.layer() is Some(host) {
    host.add_sublayer(tab_bg)
  }
  root.add_subview(tab_clip)

  let ticks_view = make_passthrough_view(rect)
  if ticks_view.layer() is Some(layer) {
    layer.set_masks_to_bounds(false)
  }
  root.add_subview(ticks_view)

  let undo_chip = make_undo_chip_view(rect, on_undo)
  if undo_chip.layer() is Some(layer) {
    layer.set_background_color(Some(tally_surface_ns_color().cg_color()))
    layer.set_corner_radius(@core.tally_undo_radius)
    layer.set_corner_curve(
      @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
    )
    layer.set_border_width(1.0)
    layer.set_border_color(Some(tally_hairline_cg_color()))
    layer.set_contents_scale(2.0)
  }
  let undo_label = @AppKit.NSTextField::label("⌘Z")
  undo_label
  .as_nscontrol()
  .set_font(
    Some(
      @AppKit.NSFont::monospaced_system_font_of_size(
        tally_undo_font_size,
        weight=0.0,
      ),
    ),
  )
  undo_label.set_text_color(Some(tally_ink_color(1.0)))
  undo_label.as_nscontrol().size_to_fit()
  undo_chip.add_subview(undo_label.as_nsview())
  undo_chip.set_hidden(true)
  root.add_subview(undo_chip)
  { root, tab_clip, tab_bg, ticks_view, ticks: [], undo_chip, undo_label, }
}

///|
pub fn TallyView::view(self : TallyView) -> @AppKit.NSView {
  self.root
}

///|
fn TallyView::undo_chip_size(self : TallyView) -> (Double, Double) {
  let sz = self.undo_label.as_nsview().frame().size
  // NSTextField::label adds ~2 pt horizontal cell padding per side and
  // ~1.5 pt vertical line-height lead; subtract them so the visible ink
  // sits at the spec's 5 × 6 pt padding.
  let w = ((sz.width - 4.0).max(0.0) + 2.0 * @core.tally_undo_pad_x).round()
  let h = ((sz.height - 3.0).max(tally_undo_font_size) +
  2.0 * @core.tally_undo_pad_y).round()
  (w, h)
}

///|
/// Position the tab, ticks, and optional `⌘Z` chip relative to `(origin_x,
/// origin_y)` for `tally` anchored flush with `screen`'s right edge.
fn TallyView::layout_in(
  self : TallyView,
  tally : @core.Tally,
  screen~ : @core.PanelFrame,
  origin_x~ : Double,
  origin_y~ : Double,
) -> @core.PanelFrame {
  let widths = tally.widths()
  let is_undo = tally.is_undo()
  let tab = @core.tally_frame(screen, widths.length())
  let (chip_w, chip_h) = self.undo_chip_size()
  let mid_y = tab.y + tab.h * 0.5
  let tab_local = @CoreFoundation.CGRect::new(
    tab.x - origin_x,
    tab.y - origin_y,
    tab.w,
    tab.h,
  )
  self.tab_clip.set_frame(tab_local)
  self.ticks_view.set_frame(tab_local)

  let chip_x = tab.x - @core.tally_undo_gap - chip_w - origin_x
  let chip_y = mid_y - chip_h * 0.5 - origin_y
  self.undo_chip.set_frame(
    @CoreFoundation.CGRect::new(chip_x, chip_y, chip_w, chip_h),
  )
  let lsz = self.undo_label.as_nsview().frame().size
  self.undo_label
  .as_nsview()
  .set_frame(
    @CoreFoundation.CGRect::new(
      ((chip_w - lsz.width) * 0.5).round(),
      ((chip_h - lsz.height) * 0.5).round(),
      lsz.width,
      lsz.height,
    ),
  )
  self.undo_chip.set_hidden(!is_undo)

  let fill_cg = tally_ink_color(0.9).cg_color()
  let outline_cg = dim_ink_color().cg_color()
  @QuartzCore.CATransaction::without_actions(fn() {
    // Extend past the right clip edge by the corner radius + hairline width so
    // the right corners and border are always cut flush (both on screen and in
    // `cacheDisplayInRect:`, which ignores `CALayer.maskedCorners`).
    self.tab_bg.set_frame(
      @CoreFoundation.CGRect::new(
        0.0,
        0.0,
        tab.w + @core.tally_corner_radius + 1.0,
        tab.h,
      ),
    )
    while self.ticks.length() > widths.length() {
      if self.ticks.pop() is Some(old) {
        old.remove_from_superlayer()
      }
    }
    if self.ticks_view.layer() is Some(host) {
      while self.ticks.length() < widths.length() {
        let l = @QuartzCore.CALayer::new()
        l.set_anchor_point(@CoreFoundation.CGPoint::new(1.0, 0.5))
        l.set_corner_radius(@core.tally_tick_radius)
        l.set_contents_scale(2.0)
        host.add_sublayer(l)
        self.ticks.push(l)
      }
    }
    for i in 0..<widths.length() {
      let layer = self.ticks[i]
      let tf = @core.tally_tick_frame(i, widths[i], tab_h=tab.h)
      layer.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, tf.w, tf.h))
      layer.set_position(
        @CoreFoundation.CGPoint::new(tf.x + tf.w, tf.y + tf.h * 0.5),
      )
      if is_undo {
        layer.set_background_color(None)
        layer.set_border_width(1.0)
        layer.set_border_color(Some(outline_cg))
      } else {
        layer.set_background_color(Some(fill_cg))
        layer.set_border_width(0.0)
        layer.set_border_color(None)
      }
    }
  })
  tab
}

///|
/// Draw `tally` flush with `screen`'s right edge inside a parent view
/// (AppKit bottom-left coordinates) with deterministic film-clock `pop_t`
/// (`0..=1`) on the newest tick and `alpha`.
pub fn TallyView::update(
  self : TallyView,
  tally : @core.Tally,
  screen~ : @core.PanelFrame,
  pop_t~ : Double = 1.0,
  alpha~ : Double = 1.0,
) -> @core.PanelFrame {
  let tab = self.layout_in(tally, screen~, origin_x=0.0, origin_y=0.0)
  let last_idx = self.ticks.length() - 1
  let is_undo = tally.is_undo()
  @QuartzCore.CATransaction::without_actions(fn() {
    for i in 0..<self.ticks.length() {
      let layer = self.ticks[i]
      if i == last_idx && !is_undo && pop_t < 1.0 {
        let e = @core.ease_out(pop_t)
        let scale = @core.lerp(@core.tally_pop_scale, 1.0, e)
        let b = layer.bounds()
        layer.set_bounds(
          @CoreFoundation.CGRect::new(
            0.0,
            0.0,
            b.size.width * scale,
            b.size.height * scale,
          ),
        )
        layer.set_corner_radius(@core.tally_tick_radius * scale)
        layer.set_opacity(@core.lerp(0.1, 1.0, e))
      } else {
        layer.set_corner_radius(@core.tally_tick_radius)
        layer.set_opacity(1.0)
      }
    }
    if self.root.layer() is Some(layer) {
      layer.set_opacity(alpha)
    }
  })
  self.root.set_hidden(alpha <= 0.001)
  tab
}

///|
pub fn TallyView::hide(self : TallyView) -> Unit {
  self.undo_chip.set_hidden(true)
  @QuartzCore.CATransaction::without_actions(fn() {
    if self.root.layer() is Some(layer) {
      layer.set_opacity(0.0)
    }
  })
  self.root.set_hidden(true)
}

///|
fn TallyView::close(self : TallyView) -> Unit {
  tally_undo_handlers.remove(self.undo_chip.as_object())
}

///|
pub struct EdgeTally {
  priv timers : Timers
  priv emit : (@ui.Out) -> Unit
  priv on_end_edit : () -> Unit
  priv offscreen : Bool
  priv mut win : @AppKit.NSWindow?
  priv mut view : TallyView?
  /// Sibling panel hosting `@ui.slips_app` when slips are unfurled.
  priv mut slips_win : @AppKit.NSWindow?
  priv mut slips_surface : @UiAppKit.AppKitSurface?
  priv mut slips_root : @UiNativeReconciler.MountedNativeRoot[
    Int32,
    @ui.CardModel,
    @ui.CardMsg,
  ]?
  priv mut slips_root_view : @AppKit.NSView?
  priv slips_layout_size : Ref[(Double, Double)]
  priv slips_thumbs : Map[
    Int32,
    (@AppKit.NSView, @AppKit.NSImageView, Ref[String]),
  ]
  priv slips_subs : Array[@Objc2Runtime.Subscription]
  priv mut slips_key_monitor : @Foundation.NSObject?
  priv mut slips_shown : Bool
  priv mut slips_gen : Int32
  priv mut editing_slip : Bool
  priv mut hover_state : @core.SlipsHoverState
  priv mut hover_timer : @Foundation.NSTimer?
  priv mut tab_screen_frame : @core.PanelFrame
  priv mut slips_screen_frame : @core.PanelFrame
  priv mut last_world : @core.World
  priv mut last_reduce_motion : Bool
  /// Offscreen shots only: stand-in page/desktop edge and its screen rect.
  priv mut backdrop : (@AppKit.NSView, @core.PanelFrame)?
  /// Offscreen shots only: explicit screen frame for positioning.
  priv mut staged_screen : @core.PanelFrame?
  priv mut state : @core.Tally?
  priv mut last_stack : @core.StackId?
  priv mut last_screen : @core.PanelFrame?
  priv mut shown : Bool
  /// Bumped on every show/hide so a stale fade-out never orders out.
  priv mut gen : Int32
}

///|
pub fn EdgeTally::new(
  timers : Timers,
  emit~ : (@ui.Out) -> Unit,
  on_end_edit~ : () -> Unit = fn() { () },
  offscreen~ : Bool = false,
) -> EdgeTally {
  let zero : @core.PanelFrame = { x: 0.0, y: 0.0, w: 0.0, h: 0.0, }
  {
    timers,
    emit,
    on_end_edit,
    offscreen,
    win: None,
    view: None,
    slips_win: None,
    slips_surface: None,
    slips_root: None,
    slips_root_view: None,
    slips_layout_size: { val: (@core.slips_width, 64.0), },
    slips_thumbs: Map([]),
    slips_subs: [],
    slips_key_monitor: None,
    slips_shown: false,
    slips_gen: 0,
    editing_slip: false,
    hover_state: @core.SlipsHoverState::closed(),
    hover_timer: None,
    tab_screen_frame: zero,
    slips_screen_frame: zero,
    last_world: @core.World::default(),
    last_reduce_motion: false,
    backdrop: None,
    staged_screen: None,
    state: None,
    last_stack: None,
    last_screen: None,
    shown: false,
    gen: 0,
  }
}

///|
pub fn EdgeTally::is_shown(self : EdgeTally) -> Bool {
  self.shown
}

///|
pub fn EdgeTally::state(self : EdgeTally) -> @core.Tally? {
  self.state
}

///|
pub fn EdgeTally::slips_shown(self : EdgeTally) -> Bool {
  self.slips_shown
}

///|
pub fn EdgeTally::slips_surface(self : EdgeTally) -> @UiAppKit.AppKitSurface? {
  self.slips_surface
}

///|
pub fn EdgeTally::tab_frame(self : EdgeTally) -> @core.PanelFrame {
  self.tab_screen_frame
}

///|
pub fn EdgeTally::slips_frame(self : EdgeTally) -> @core.PanelFrame {
  self.slips_screen_frame
}

///|
/// Exercise the undo chip's click callback (used by offscreen smoke checks).
pub fn EdgeTally::trigger_undo(self : EdgeTally) -> Unit {
  if self.state is Some(Undo(_)) {
    (self.emit)(@ui.Core(@core.UndoPaste))
  }
}

///|
/// Deliver a `CardMsg` directly to the slips UI (used by offscreen smoke/shots).
pub fn EdgeTally::send_slips(self : EdgeTally, msg : @ui.CardMsg) -> Unit {
  if self.slips_root is Some(root) {
    root.send(msg)
  }
}

///|
/// Flush and relayout the slips UI (used by offscreen smoke/shots).
pub fn EdgeTally::flush_slips(self : EdgeTally) -> Unit {
  guard self.slips_root is Some(root) && self.slips_surface is Some(surface) else {
    return
  }
  root.flush()
  unbezel_slip_fields(surface)
  root.relayout()
  for _, pair in self.slips_thumbs {
    let (c, iv, _) = pair
    let b = c.bounds()
    if b.size.width > 0.0 && b.size.height > 0.0 {
      iv.as_nsview().set_frame(b)
    }
  }
}

///|
fn EdgeTally::ensure_window(self : EdgeTally) -> Unit {
  guard self.win is None else { return }
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, 64.0, 40.0)
  let win = make_tally_panel(rect)
  let content = @AppKit.NSView::with_frame(rect)
  content.set_wants_layer(true)
  win.set_view(view=content)

  let emit = self.emit
  let view = TallyView::new(on_undo=fn() { emit(@ui.Core(@core.UndoPaste)) })
  view.root.set_frame(rect)
  content.add_subview(view.root)

  self.win = Some(win)
  self.view = Some(view)
}

///|
fn EdgeTally::end_slip_edit(self : EdgeTally) -> Unit {
  if self.slips_win is Some(win) {
    ignore(win.make_first_responder(None))
  }
  if self.editing_slip {
    self.editing_slip = false
    if self.slips_root is Some(root) {
      root.send(@ui.CardMsg::SetEditingSlip(None))
      self.flush_slips()
    }
  }
  (self.on_end_edit)()
}

///|
fn EdgeTally::ensure_slips(self : EdgeTally) -> Unit {
  guard self.slips_win is None else { return }
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, @core.slips_width, 64.0)
  let win = make_slips_panel(rect, offscreen=self.offscreen)
  let content = @AppKit.NSView::with_frame(rect)
  content.set_wants_layer(true)
  win.set_view(view=content)

  let surface = @UiAppKit.AppKitSurface::new(win)
  let root_view = surface.view_of(0)
  if root_view is Some(rv) {
    rv.set_wants_layer(true)
    rv.set_autoresizing_mask(
      @AppKit.NSAutoresizingMaskOptions::view_not_sizable(),
    )
  }
  let ops = surface.host_ops()
  let thumbs = self.slips_thumbs
  surface.define_view(
    "attachment-thumb",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(
          @UiNative.NativeKind::Custom("attachment-thumb"),
        )
        if surface.view_of(id) is Some(container) {
          let iv = @AppKit.NSImageView::alloc().init_with_frame(
            @CoreFoundation.CGRect::new(0.0, 0.0, 100.0, 62.0),
          )
          let sizable = @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
            @AppKit.NSAutoresizingMaskOptions::view_height_sizable()
          iv.as_nsview().set_autoresizing_mask(sizable)
          iv.set_image_scaling(
            @AppKit.NSImageScaling::scale_proportionally_up_or_down(),
          )
          iv.as_nsview().set_corner_radius(6.0)
          iv
          .as_nsview()
          .set_background_rgba(20.0 / 255.0, 20.0 / 255.0, 22.0 / 255.0, 1.0)
          if iv.as_nsview().layer() is Some(layer) {
            layer.set_masks_to_bounds(true)
            layer.set_border_width(1.0)
            layer.set_border_color(
              Some(
                @AppKit.NSColor::color_with_srgb_red(
                  1.0,
                  green=1.0,
                  blue=1.0,
                  alpha=0.12,
                ).cg_color(),
              ),
            )
          }
          container.add_subview(iv.as_nsview())
          thumbs[id] = (container, iv, { val: "", })
        }
        id
      },
      set_prop=fn(id, prop) {
        guard thumbs.get(id) is Some((container, iv, last_path)) else { return }
        let b = container.bounds()
        if b.size.width > 0.0 && b.size.height > 0.0 {
          iv.as_nsview().set_frame(b)
        }
        match prop {
          CustomProp("path", Str(path)) =>
            if path != last_path.val {
              last_path.val = path
              let img = @AppKit.NSImage::init_with_contents_of_file(
                @AppKit.NSImage::alloc(),
                path,
              )
              iv.set_image(img)
            }
          _ => ()
        }
      },
      measure_leaf=fn(_id, aw, ah) { (aw.unwrap_or(100.0), ah.unwrap_or(62.0)) },
      destroy=fn(id) {
        if thumbs.get(id) is Some((_, iv, _)) {
          thumbs.remove(id)
          iv.as_nsview().remove_from_superview()
        }
      },
    ),
  )

  let base = surface.host_ops()
  let layout_size = self.slips_layout_size
  let root_ops = @UiNativeReconciler.HostOps::make(
    root_node=base.root_node,
    create_node=base.create_node,
    insert_before=base.insert_before,
    detach_node=base.detach_node,
    destroy_node=base.destroy_node,
    set_prop=base.set_prop,
    set_listener=base.set_listener,
    run_host_effect=base.run_host_effect,
    set_window_title=base.set_window_title,
    schedule_flush?=base.schedule_flush,
    commit=base.commit,
    engine_layout=base.engine_layout,
    viewport_size=fn() {
      let (w, h) = layout_size.val
      let scale = win.backing_scale_factor()
      (w, h, if scale > 0.0 { scale } else { 2.0 })
    },
    titlebar_safe_insets=base.titlebar_safe_insets,
    measure_leaf=base.measure_leaf,
    set_frame=base.set_frame,
    set_scroll_content_size=base.set_scroll_content_size,
    set_scroll_offset=base.set_scroll_offset,
    bring_to_front=base.bring_to_front,
    set_popover_frame=base.set_popover_frame,
    apply_visuals=base.apply_visuals,
    set_tracked_states=base.set_tracked_states,
    custom_views=base.custom_views,
  )
  let root = @UiNativeReconciler.mount_root(
    root_ops,
    @ui.slips_app(emit=self.emit),
    (),
  )
  root.set_dark_mode(true)

  // Track when any slip text field begins or ends editing so hover-leave never
  // closes the slips while the user is typing in place.
  if @AppKit.ns_control_text_did_begin_editing_notification() is Some(name) {
    self.slips_subs.push(
      @Foundation.NSNotificationCenter::default_center().on_notification(name, fn(
        notif,
      ) {
        guard notif.object() is Some(obj) else { return }
        guard @AppKit.NSView::cast(obj) is Some(view) else { return }
        guard view.window() is Some(w) && w.as_object() == win.as_object() else {
          return
        }
        self.editing_slip = true
        let idx = find_slip_index_for_object(surface, view.as_object())
        root.send(@ui.CardMsg::SetEditingSlip(idx))
        self.flush_slips()
      }),
    )
  }
  if @AppKit.ns_control_text_did_end_editing_notification() is Some(name) {
    self.slips_subs.push(
      @Foundation.NSNotificationCenter::default_center().on_notification(name, fn(
        notif,
      ) {
        guard notif.object() is Some(obj) else { return }
        guard @AppKit.NSView::cast(obj) is Some(view) else { return }
        guard view.window() is Some(w) && w.as_object() == win.as_object() else {
          return
        }
        self.editing_slip = false
        root.send(@ui.CardMsg::SetEditingSlip(None))
        self.flush_slips()
      }),
    )
  }
  self.slips_subs.push(
    win.on_did_resign_key(fn(_) {
      if self.editing_slip {
        self.editing_slip = false
        root.send(@ui.CardMsg::SetEditingSlip(None))
        self.flush_slips()
      }
    }),
  )

  let key_monitor = @AppKit.NSEvent::add_local_monitor_for_events_matching_mask(
    @AppKit.NSEventMask::key_down(),
    handler=fn(ev) {
      let from_slips = match ev.window() {
        Some(w) => w.as_object() == win.as_object()
        None => false
      }
      guard from_slips || win.is_key_window() else { return Some(ev) }
      let code : Int32 = ev.key_code().to_int()
      let flags = ev.modifier_flags() &
        @AppKit.NSEventModifierFlags::device_independent_flags_mask()
      let shift = @AppKit.NSEventModifierFlags::shift()
      let opt = @AppKit.NSEventModifierFlags::option()
      if code == @sys.key_escape {
        self.end_slip_edit()
        None
      } else if (code == @sys.key_return || code == @sys.key_kp_enter) &&
        (flags & (shift | opt)).is_empty() {
        self.end_slip_edit()
        None
      } else {
        Some(ev)
      }
    },
  )

  self.slips_win = Some(win)
  self.slips_surface = Some(surface)
  self.slips_root = Some(root)
  self.slips_root_view = root_view
  self.slips_key_monitor = key_monitor
}

///|
fn EdgeTally::screen_frame(self : EdgeTally) -> @core.PanelFrame {
  match self.staged_screen {
    Some(s) => s
    None =>
      if self.offscreen {
        { x: -30000.0, y: -30000.0, w: 1440.0, h: 900.0, }
      } else {
        visible_frame_at(@AppKit.NSEvent::mouse_location())
      }
  }
}

///|
fn EdgeTally::layout(
  self : EdgeTally,
  tally : @core.Tally,
  screen~ : @core.PanelFrame,
  pop_last~ : Bool,
) -> Unit {
  guard self.win is Some(win) && self.view is Some(view) else { return }
  let widths = tally.widths()
  let is_undo = tally.is_undo()
  self.last_screen = Some(screen)
  let tab = @core.tally_frame(screen, widths.length())
  self.tab_screen_frame = tab
  let (chip_w, chip_h) = view.undo_chip_size()
  let extra_left = if is_undo {
    chip_w + @core.tally_undo_gap + tally_undo_pad_left
  } else {
    tally_pop_pad_left
  }
  let content_h = tab.h.max(if is_undo { chip_h } else { 0.0 })
  let mid_y = tab.y + tab.h * 0.5
  let mut x0 = tab.x - extra_left
  let mut x1 = tab.x + tab.w
  let mut y0 = mid_y - content_h * 0.5 - tally_win_pad_y
  let mut y1 = mid_y + content_h * 0.5 + tally_win_pad_y
  if self.backdrop is Some((_, b)) {
    x0 = x0.min(b.x)
    y0 = y0.min(b.y)
    x1 = x1.max(b.x + b.w)
    y1 = y1.max(b.y + b.h)
  }
  win.set_frame(
    @CoreFoundation.CGRect::new(x0, y0, x1 - x0, y1 - y0),
    display=false,
  )
  win.set_ignores_mouse_events(!is_undo)
  if self.backdrop is Some((bv, b)) {
    bv.set_frame(@CoreFoundation.CGRect::new(b.x - x0, b.y - y0, b.w, b.h))
  }
  ignore(view.layout_in(tally, screen~, origin_x=x0, origin_y=y0))
  if pop_last && !view.ticks.is_empty() {
    pop_tick(view.ticks[view.ticks.length() - 1])
  }
}

///|
fn EdgeTally::layout_slips(self : EdgeTally) -> Unit {
  guard self.slips_win is Some(win) && self.slips_root is Some(root) else {
    return
  }
  let notes = self.last_world.active_stack().notes
  guard !notes.is_empty() else { return }
  let screen = self.screen_frame()
  let tab = @core.tally_frame(screen, notes.length())
  let lay = @core.slips_layout(notes, screen, tab)
  self.slips_screen_frame = lay.frame
  self.slips_layout_size.val = (lay.frame.w, lay.frame.h)
  let slide_pad = if self.offscreen { 0.0 } else { @core.slips_slide_dx }
  win.set_frame(
    @CoreFoundation.CGRect::new(
      lay.frame.x,
      lay.frame.y,
      lay.frame.w + slide_pad,
      lay.frame.h,
    ),
    display=false,
  )
  if self.slips_root_view is Some(rv) {
    rv.set_frame(
      @CoreFoundation.CGRect::new(0.0, 0.0, lay.frame.w, lay.frame.h),
    )
  }
  root.send(@ui.CardMsg::SetSlipsLayout(lay.scroll_h, lay.scrolls))
  root.send(@ui.CardMsg::SyncWorld(self.last_world))
  if !self.editing_slip {
    ignore(win.make_first_responder(None))
  }
  self.flush_slips()
}

///|
/// Offscreen shots only: stage slip `idx` as actively being edited in place
/// (or clear with `None`) without activating the app or making the panel key.
pub fn EdgeTally::stage_editing_slip(self : EdgeTally, idx : Int32?) -> Unit {
  guard self.offscreen &&
    self.slips_win is Some(win) &&
    self.slips_root is Some(root) &&
    self.slips_surface is Some(surface) else {
    return
  }
  match idx {
    Some(i) => {
      self.editing_slip = true
      root.send(@ui.CardMsg::SetEditingSlip(Some(i)))
      self.flush_slips()
      if surface.node_by_testid("slip-body-\{i}") is Some(id) &&
        surface.view_of(id) is Some(v) {
        ignore(win.make_first_responder(Some(v.as_nsresponder())))
      }
    }
    None => {
      self.editing_slip = false
      ignore(win.make_first_responder(None))
      root.send(@ui.CardMsg::SetEditingSlip(None))
      self.flush_slips()
    }
  }
}

///|
fn EdgeTally::show_slips(self : EdgeTally, reduce_motion~ : Bool) -> Unit {
  guard self.state is Some(Ticks(_)) &&
    !self.last_world.active_stack().notes.is_empty() else {
    return
  }
  self.ensure_slips()
  self.layout_slips()
  guard self.slips_win is Some(win) else { return }
  self.slips_shown = true
  self.slips_gen += 1
  win.set_ignores_mouse_events(false)
  win.order_front_regardless()
  if !self.editing_slip {
    ignore(win.make_first_responder(None))
  }
  if self.slips_root_view is Some(rv) && rv.layer() is Some(layer) {
    if self.offscreen || reduce_motion {
      layer.remove_all_animations()
      @QuartzCore.CATransaction::without_actions(fn() { layer.set_opacity(1.0) })
    } else {
      animate_slips_in(layer)
    }
  }
}

///|
fn EdgeTally::hide_slips(self : EdgeTally, reduce_motion~ : Bool) -> Unit {
  guard self.slips_shown && self.slips_win is Some(win) else { return }
  if self.editing_slip {
    self.end_slip_edit()
  }
  self.slips_shown = false
  self.slips_gen += 1
  win.set_ignores_mouse_events(true)
  if self.slips_root is Some(root) {
    root.send(@ui.CardMsg::HoverSlip(-1, false))
    root.send(@ui.CardMsg::SetEditingSlip(None))
    self.flush_slips()
  }
  if self.offscreen || reduce_motion {
    if self.slips_root_view is Some(rv) && rv.layer() is Some(layer) {
      layer.remove_all_animations()
      @QuartzCore.CATransaction::without_actions(fn() { layer.set_opacity(0.0) })
    }
    win.order_out()
    return
  }
  let gen = self.slips_gen
  if self.slips_root_view is Some(rv) && rv.layer() is Some(layer) {
    animate_slips_out(layer)
  }
  self.timers.after(@core.slips_fade_ms / 1000.0 + 0.02, fn() {
    if self.slips_gen == gen && !self.slips_shown {
      win.order_out()
    }
  })
}

///|
fn EdgeTally::pointer_hits(self : EdgeTally) -> (Bool, Bool) {
  if self.offscreen {
    return (false, false)
  }
  let pt = @AppKit.NSEvent::mouse_location()
  let over_tab = point_in_panel(pt, self.tab_screen_frame)
  let over_slips = self.slips_shown &&
    (
      point_in_panel(pt, self.slips_screen_frame) ||
      point_in_panel(
        pt,
        @core.slips_bridge_frame(self.slips_screen_frame, self.tab_screen_frame),
      )
    )
  (over_tab, over_slips)
}

///|
fn EdgeTally::poll_hover(self : EdgeTally) -> Unit {
  let (over_tab, over_slips) = self.pointer_hits()
  let (next_hover, want_open) = self.hover_state.step(
    dt_ms=tally_hover_poll_s * 1000.0,
    can_show=self.state is Some(Ticks(_)),
    queue_open=self.last_world.mode.is_queue_open(),
    over_tab~,
    over_slips~,
    editing=self.editing_slip,
  )
  self.hover_state = next_hover
  if want_open && !self.slips_shown {
    self.show_slips(reduce_motion=self.last_reduce_motion)
  } else if !want_open && self.slips_shown {
    self.hide_slips(reduce_motion=self.last_reduce_motion)
  }
}

///|
fn EdgeTally::sync_hover_timer(self : EdgeTally) -> Unit {
  let want = !self.offscreen && self.shown && self.state is Some(Ticks(_))
  if want && self.hover_timer is None {
    self.hover_timer = Some(
      self.timers.every(tally_hover_poll_s, fn(_t) { self.poll_hover() }),
    )
  } else if !want && self.hover_timer is Some(t) {
    t.invalidate()
    self.hover_timer = None
  }
}

///|
fn EdgeTally::sync_slips(
  self : EdgeTally,
  world : @core.World,
  reduce_motion~ : Bool,
  dirty~ : Bool,
) -> Unit {
  let can_show = self.state is Some(Ticks(_)) &&
    !world.active_stack().notes.is_empty()
  let (over_tab, over_slips) = self.pointer_hits()
  let (next_hover, want_open) = self.hover_state.step(
    dt_ms=0.0,
    can_show~,
    queue_open=world.mode.is_queue_open(),
    over_tab~,
    over_slips~,
    editing=self.editing_slip,
  )
  self.hover_state = next_hover
  if want_open {
    if !self.slips_shown {
      self.show_slips(reduce_motion~)
    } else if dirty {
      self.layout_slips()
    }
  } else if self.slips_shown {
    self.hide_slips(reduce_motion~)
  }
}

///|
fn EdgeTally::show(self : EdgeTally, reduce_motion~ : Bool) -> Unit {
  guard self.win is Some(win) && self.view is Some(view) else { return }
  self.shown = true
  self.gen += 1
  guard view.root.layer() is Some(layer) else { return }
  layer.remove_all_animations()
  win.order_front_regardless()
  if self.offscreen || reduce_motion {
    @QuartzCore.CATransaction::without_actions(fn() { layer.set_opacity(1.0) })
  } else {
    fade(layer, 0.0, 1.0, tally_fade_in_s)
  }
}

///|
fn EdgeTally::hide(self : EdgeTally, reduce_motion~ : Bool) -> Unit {
  guard self.shown && self.win is Some(win) && self.view is Some(view) else {
    return
  }
  self.shown = false
  self.gen += 1
  self.hover_state = @core.SlipsHoverState::closed()
  self.hide_slips(reduce_motion~)
  self.sync_hover_timer()
  win.set_ignores_mouse_events(true)
  view.undo_chip.set_hidden(true)
  if self.offscreen || reduce_motion {
    if view.root.layer() is Some(layer) {
      layer.remove_all_animations()
      @QuartzCore.CATransaction::without_actions(fn() { layer.set_opacity(0.0) })
    }
    win.order_out()
    return
  }
  let gen = self.gen
  if view.root.layer() is Some(layer) {
    fade(layer, layer.opacity(), 0.0, tally_fade_out_s)
  }
  self.timers.after(tally_fade_out_s + 0.02, fn() {
    if self.gen == gen && !self.shown {
      win.order_out()
    }
  })
}

///|
/// Sync the tally overlay and its slips sibling panel to `world`: show ticks
/// whenever the active stack has notes, show hollow ticks + `⌘Z` during
/// `PasteToast` (with no slips), hide when empty.
pub fn EdgeTally::sync(
  self : EdgeTally,
  world : @core.World,
  reduce_motion~ : Bool,
) -> Unit {
  let prev = self.state
  let prev_stack = self.last_stack
  let prev_notes = self.last_world.active_stack().notes
  let next = @core.tally_for(world)
  self.state = next
  self.last_stack = Some(world.active)
  self.last_world = world
  self.last_reduce_motion = reduce_motion
  match next {
    None => {
      self.last_screen = None
      self.hover_state = @core.SlipsHoverState::closed()
      self.hide_slips(reduce_motion~)
      self.hide(reduce_motion~)
      self.sync_hover_timer()
    }
    Some(tally) => {
      let screen = self.screen_frame()
      let need_tab_layout = !self.shown ||
        prev != next ||
        self.last_screen != Some(screen)
      if need_tab_layout {
        self.ensure_window()
        let same_stack = prev_stack == Some(world.active)
        let pop_last = !self.offscreen &&
          !reduce_motion &&
          @core.tally_should_pop(prev~, next~, same_stack~)
        self.layout(tally, screen~, pop_last~)
        if !self.shown {
          self.show(reduce_motion~)
        }
      }
      let slips_dirty = need_tab_layout ||
        prev_notes != world.active_stack().notes
      self.sync_slips(world, reduce_motion~, dirty=slips_dirty)
      self.sync_hover_timer()
    }
  }
}

///|
/// Offscreen shots only: draw `view` under the tally at `rect` (AppKit screen
/// points, y up), and anchor the tally against `screen`'s right edge.
pub fn EdgeTally::stage_backdrop(
  self : EdgeTally,
  view : @AppKit.NSView,
  rect : @core.PanelFrame,
  screen~ : @core.PanelFrame,
) -> Unit {
  guard self.offscreen else { return }
  self.ensure_window()
  guard self.win is Some(win) &&
    self.view is Some(tv) &&
    win.content_view() is Some(content) else {
    return
  }
  if self.backdrop is Some((old, _)) {
    old.remove_from_superview()
  }
  content.add_subview_positioned(
    view,
    @AppKit.NSWindowOrderingMode::below(),
    relative_to=tv.root,
  )
  self.backdrop = Some((view, rect))
  self.staged_screen = Some(screen)
  self.last_screen = None
  if self.state is Some(tally) {
    self.layout(tally, screen~, pop_last=false)
  }
  if self.slips_shown {
    self.layout_slips()
  }
}

///|
/// Offscreen shots only: write the tally overlay (over its staged backdrop,
/// compositing the unfurled slips panel when open) to a PNG.
pub fn EdgeTally::capture_png(self : EdgeTally, path : String) -> Bool {
  guard self.win is Some(win) && win.content_view() is Some(content) else {
    return false
  }
  if self.view is Some(view) {
    if view.root.layer() is Some(layer) {
      layer.remove_all_animations()
      layer.set_opacity(1.0)
    }
    for t in view.ticks {
      t.remove_all_animations()
      t.set_opacity(1.0)
    }
  }
  content.layout_subtree_if_needed()
  let bounds = content.bounds()
  guard content.bitmap_image_rep_for_caching_display_in_rect(bounds)
    is Some(rep) else {
    return false
  }
  content.cache_display_in_rect(bounds, to_bitmap_image_rep=rep)

  if self.slips_shown &&
    self.slips_win is Some(slips_win) &&
    slips_win.content_view() is Some(slips_content) {
    if !self.editing_slip {
      ignore(slips_win.make_first_responder(None))
    }
    if self.slips_root_view is Some(rv) && rv.layer() is Some(layer) {
      layer.remove_all_animations()
      layer.set_opacity(1.0)
    }
    slips_content.layout_subtree_if_needed()
    let sb = slips_content.bounds()
    if slips_content.bitmap_image_rep_for_caching_display_in_rect(sb)
      is Some(slips_rep) {
      slips_content.cache_display_in_rect(sb, to_bitmap_image_rep=slips_rep)
      let wf = win.frame()
      let sf = slips_win.frame()
      let dst = @CoreFoundation.CGRect::new(
        sf.origin.x - wf.origin.x,
        sf.origin.y - wf.origin.y,
        sf.size.width,
        sf.size.height,
      )
      if @AppKit.NSGraphicsContext::graphics_context_with_bitmap_image_rep(rep)
        is Some(ctx) {
        @AppKit.NSGraphicsContext::save_graphics_state_cls()
        @AppKit.NSGraphicsContext::set_current_context(Some(ctx))
        ignore(
          slips_rep
          .as_nsimagerep()
          .draw_in_rect_from_rect(
            dst,
            @CoreFoundation.CGRect::new(0.0, 0.0, sb.size.width, sb.size.height),
            operation=@AppKit.NSCompositingOperation::source_over(),
            fraction=1.0,
            respect_flipped=true,
          ),
        )
        @AppKit.NSGraphicsContext::restore_graphics_state_cls()
      }
    }
  }

  guard rep.representation_using_type(
      @AppKit.NSBitmapImageFileType::png(),
      properties=@Foundation.NSDictionary::new(),
    )
    is Some(png) else {
    return false
  }
  png.write_to_file(path, atomically=true)
}

///|
pub fn EdgeTally::close(self : EdgeTally) -> Unit {
  self.shown = false
  self.slips_shown = false
  self.editing_slip = false
  self.hover_state = @core.SlipsHoverState::closed()
  self.state = None
  self.gen += 1
  self.slips_gen += 1
  if self.hover_timer is Some(t) {
    t.invalidate()
    self.hover_timer = None
  }
  if self.slips_key_monitor is Some(mon) {
    @AppKit.NSEvent::remove_monitor(mon)
    self.slips_key_monitor = None
  }
  for sub in self.slips_subs {
    sub.cancel()
  }
  self.slips_subs.clear()
  if self.slips_win is Some(w) {
    w.order_out()
  }
  if self.slips_root is Some(r) {
    r.dispose()
    self.slips_root = None
  }
  if self.slips_surface is Some(s) {
    s.close()
    self.slips_surface = None
  }
  if self.view is Some(view) {
    view.close()
  }
  if self.win is Some(w) {
    w.order_out()
  }
}
