///|
/// Element notes on screen: the ring drawn around the UI element a point
/// note is about, with a smoked-glass chip naming it (`button "Share"`). It
/// lives in its own transparent, click-through, non-activating overlay panel
/// that never becomes key, and looks the same in light and dark (a bone line
/// with a dark hairline outside it reads on any content).

///|
/// How far the ring sits outside the element's frame.
let ring_outset : Double = 3.0

///|
let ring_line_w : Double = 1.5

///|
let ring_hair_w : Double = 1.0

///|
let ring_radius : Double = 6.0

///|
/// Bone, the act ink on smoked glass (`@ui` dark theme `act`).
let ring_bone : String = "#F7F4EE"

///|
let chip_h : Double = 20.0

///|
let chip_gap : Double = 4.0

///|
let chip_pad_x : Double = 8.0

///|
let chip_max_w : Double = 320.0

///|
let chip_label_size : Double = 11.0

///|
/// Clear margin inside the overlay around the ring and chip (the chip's
/// shadow).
let ring_pad : Double = 14.0

///|
let ring_fade_s : Double = 0.12

///|
/// The pointer in Accessibility coordinates (top-left origin of the primary
/// screen).
pub fn pointer_ax_point() -> (Double, Double) {
  let m = @AppKit.NSEvent::mouse_location()
  (m.x, primary_screen_height() - m.y)
}

///|
/// Point hit-tests have no overall deadline: they walk the whole tree however
/// deep it is (a Bluesky post in Helium takes 45–65 ms). Each Accessibility
/// call still has its own short IPC timeout, so a hung app cannot freeze
/// Sendpoint.
let point_deadline_s : Double = @double.infinity

///|
/// The element under `(x, y)` (Accessibility coordinates) as a note anchor,
/// or `None` when nothing usable answers there (no overall deadline).
pub fn element_at(
  x : Double,
  y : Double,
  allow_enhanced_ui~ : Bool = true,
) -> @core.ElementAnchor? {
  match @sys.sp_element_at(x, y, point_deadline_s, allow_enhanced_ui~) {
    Some(hit) => @core.element_anchor(app=hit.app, hit.chain)
    None => None
  }
}

///|
/// The element under the pointer as a note anchor (see `element_at`).
pub fn element_at_pointer(
  allow_enhanced_ui~ : Bool = true,
) -> @core.ElementAnchor? {
  let (x, y) = pointer_ax_point()
  element_at(x, y, allow_enhanced_ui~)
}

///|
/// How far below an element's bottom edge its voice tab's line sits: just
/// past the ring.
pub let element_tab_drop : Double = ring_outset + ring_hair_w

///|
/// The element's frame in AppKit screen points (y up).
pub fn element_frame(anchor : @core.ElementAnchor) -> @core.PanelFrame {
  to_appkit_frame(anchor.frame)
}

///|
/// The line the voice tab hangs under for an element, in AppKit screen
/// points: its bottom line-height strip, lowered past the ring. `None` when
/// the element is too big or off screen for the tab to belong to it.
pub fn element_tab_line(
  anchor : @core.ElementAnchor,
  screens~ : Array[@core.PanelFrame],
) -> @core.PanelFrame? {
  guard @core.approx_selection_rects(Some(anchor.frame), None)
    is Some((_, last)) else {
    return None
  }
  let line = to_appkit_frame(last)
  let usable = @core.approx_underline_usable(
    last_line=line,
    source_h=anchor.frame.h,
    screens~,
  )
  if usable {
    Some({ ..line, y: line.y - element_tab_drop, })
  } else {
    None
  }
}

///|
/// Where the ring and its chip go around an element `frame` (AppKit screen
/// points) for a chip `chip_w` wide on `screen`: the chip sits just above the
/// ring's top-left corner, below the ring when there is no room above, and
/// inside its top-left corner when there is room for neither.
pub fn element_ring_layout(
  frame : @core.PanelFrame,
  chip_w~ : Double,
  screen~ : @core.PanelFrame,
) -> (@core.PanelFrame, @core.PanelFrame) {
  let ring : @core.PanelFrame = {
    x: frame.x - ring_outset,
    y: frame.y - ring_outset,
    w: frame.w + ring_outset * 2.0,
    h: frame.h + ring_outset * 2.0,
  }
  let w = chip_w.min(chip_max_w).min(screen.w - 8.0).max(chip_h)
  let above = ring.y + ring.h + chip_gap
  let below = ring.y - chip_gap - chip_h
  let y = if above + chip_h <= screen.y + screen.h {
    above
  } else if below >= screen.y {
    below
  } else {
    ring.y + ring.h - chip_gap - chip_h
  }
  let x = ring.x.min(screen.x + screen.w - w - 4.0).max(screen.x + 4.0)
  (ring, { x, y, w, h: chip_h, })
}

///|
fn rounded_path(
  r : @CoreFoundation.CGRect,
  radius : Double,
) -> @Objc2Runtime.CFRetained[@CoreGraphics.CGPath]? {
  let rad = radius.min(r.size.width * 0.5).min(r.size.height * 0.5).max(0.0)
  @CoreGraphics.cg_path_create_with_rounded_rect(r, rad, rad, None)
}

///|
priv struct RingParts {
  win : @AppKit.NSWindow
  content : @AppKit.NSView
  /// Everything that fades together.
  ink : @AppKit.NSView
  hair : @QuartzCore.CAShapeLayer
  line : @QuartzCore.CAShapeLayer
  chip : GlassView
  label : @AppKit.NSTextField
}

///|
pub struct ElementRing {
  priv timers : Timers
  /// On screen: the chip's glass blurs what is behind it.
  priv live : Bool
  priv mut parts : RingParts?
  /// The element frame (AppKit screen points) and chip text drawn.
  priv mut drawn : (@core.PanelFrame, String)?
  /// Offscreen shots only: a stand-in page under the ring and its rect.
  priv mut backdrop : (@AppKit.NSView, @core.PanelFrame)?
  priv mut shown : Bool
  /// Bumped on every show/hide so a stale fade-out never orders out.
  priv mut gen : Int32
}

///|
pub fn ElementRing::new(timers : Timers, live~ : Bool) -> ElementRing {
  {
    timers,
    live,
    parts: None,
    drawn: None,
    backdrop: None,
    shown: false,
    gen: 0,
  }
}

///|
pub fn ElementRing::is_shown(self : ElementRing) -> Bool {
  self.shown
}

///|
fn ElementRing::ensure(self : ElementRing) -> RingParts {
  if self.parts is Some(p) {
    return p
  }
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, 28.0, 28.0)
  let panel = @AppKit.NSPanel::alloc().init_with_content_rect(
    rect,
    style_mask=@AppKit.NSWindowStyleMask::borderless() |
      @AppKit.NSWindowStyleMask::nonactivating_panel(),
    backing=@AppKit.NSBackingStoreType::buffered(),
    defer_=false,
  )
  panel.set_becomes_key_only_if_needed(true)
  let win = panel.as_nswindow()
  configure_floating_window(win)
  let content = @AppKit.NSView::with_frame(rect)
  content.set_wants_layer(true)
  win.set_view(view=content)
  let ink = make_passthrough_view(rect)
  ink.set_autoresizing_mask(
    @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
    @AppKit.NSAutoresizingMaskOptions::view_height_sizable(),
  )
  content.add_subview(ink)
  let hair = @QuartzCore.CAShapeLayer::new()
  hair.set_fill_color(None)
  hair.set_line_width(ring_hair_w)
  hair.set_stroke_color(Some(cg_rgba(black(0.6))))
  let line = @QuartzCore.CAShapeLayer::new()
  line.set_fill_color(None)
  line.set_line_width(ring_line_w)
  line.set_stroke_color(Some(ink_color(ring_bone).cg_color()))
  if ink.layer() is Some(host) {
    for l in [hair, line] {
      l.as_calayer().set_contents_scale(2.0)
      host.add_sublayer(l.as_calayer())
    }
  }
  // Smoked glass with bone type in either theme.
  let chip = GlassView::new(live=self.live, material=Smoke, theme=Dark)
  chip.set_shadow(true)
  ink.add_subview(chip.view())
  let label = @AppKit.NSTextField::label("")
  label
  .as_nscontrol()
  .set_font(
    Some(@AppKit.NSFont::system_font_of_size_weight(chip_label_size, 0.3)),
  )
  label.set_text_color(Some(ink_color(ring_bone)))
  label
  .as_nscontrol()
  .set_line_break_mode(@AppKit.NSLineBreakMode::by_truncating_tail())
  ink.add_subview(label.as_nsview())
  let p = { win, content, ink, hair, line, chip, label, }
  self.parts = Some(p)
  p
}

///|
/// Chip text while a point note is still looking for its element.
let seeking_chip : String = "Looking for an element…"

///|
/// Draw the ring around `frame` (AppKit screen points) with `chip` text, on
/// `screen` (its visible frame). A zero-size `frame` (the pointer, while a
/// point note is still seeking) draws the chip alone, with no ring.
fn ElementRing::layout(
  self : ElementRing,
  frame : @core.PanelFrame,
  chip : String,
  screen : @core.PanelFrame,
) -> Unit {
  let ringed = frame.w > 0.0 || frame.h > 0.0
  let p = self.ensure()
  if p.label.text() != chip {
    p.label.set_text(chip)
    p.label.as_nscontrol().size_to_fit()
  }
  let lsize = p.label.as_nsview().frame().size
  let text_w = (lsize.width - 4.0).max(0.0)
  let (ring, chip_f) = element_ring_layout(
    frame,
    chip_w=text_w + chip_pad_x * 2.0,
    screen~,
  )
  let mut x0 = ring.x.min(chip_f.x) - ring_pad
  let mut y0 = ring.y.min(chip_f.y) - ring_pad
  let mut x1 = (ring.x + ring.w).max(chip_f.x + chip_f.w) + ring_pad
  let mut y1 = (ring.y + ring.h).max(chip_f.y + chip_f.h) + ring_pad
  if self.backdrop is Some((_, b)) {
    x0 = x0.min(b.x)
    y0 = y0.min(b.y)
    x1 = x1.max(b.x + b.w)
    y1 = y1.max(b.y + b.h)
  }
  p.win.set_frame(
    @CoreFoundation.CGRect::new(x0, y0, x1 - x0, y1 - y0),
    display=false,
  )
  if self.backdrop is Some((bv, b)) {
    bv.set_frame(@CoreFoundation.CGRect::new(b.x - x0, b.y - y0, b.w, b.h))
  }
  let rr = @CoreFoundation.CGRect::new(ring.x - x0, ring.y - y0, ring.w, ring.h)
  let half = (ring_line_w + ring_hair_w) * 0.5
  let hr = @CoreFoundation.CGRect::new(
    rr.origin.x - half,
    rr.origin.y - half,
    rr.size.width + half * 2.0,
    rr.size.height + half * 2.0,
  )
  @QuartzCore.CATransaction::without_actions(fn() {
    p.line.as_calayer().set_hidden(!ringed)
    p.hair.as_calayer().set_hidden(!ringed)
    if ringed && rounded_path(rr, ring_radius) is Some(path) {
      path.with_raw(fn(raw) { p.line.set_path(Some(raw)) })
    }
    if ringed && rounded_path(hr, ring_radius + half) is Some(path) {
      path.with_raw(fn(raw) { p.hair.set_path(Some(raw)) })
    }
  })
  p.chip.set_frame(
    @CoreFoundation.CGRect::new(
      chip_f.x - x0,
      chip_f.y - y0,
      chip_f.w,
      chip_f.h,
    ),
    chip_h * 0.5,
  )
  let lw = (chip_f.w - chip_pad_x * 2.0 + 4.0).max(0.0)
  p.label
  .as_nsview()
  .set_frame(
    @CoreFoundation.CGRect::new(
      (chip_f.x - x0 + chip_pad_x - 2.0).round(),
      (chip_f.y - y0 + (chip_h - lsize.height) * 0.5).round(),
      lw,
      lsize.height,
    ),
  )
}

///|
/// Ring `anchor`'s element (moving the ring if it is up elsewhere).
pub fn ElementRing::show(
  self : ElementRing,
  anchor : @core.ElementAnchor,
) -> Unit {
  let frame = element_frame(anchor)
  let chip = anchor.chip()
  self.show_at(
    frame,
    chip,
    visible_frame_at(
      @CoreFoundation.CGPoint::new(frame.x + frame.w * 0.5, frame.y + frame.h),
    ),
  )
}

///|
/// A point note still looking for its element: the chip alone, just above
/// the pointer at `at` (AppKit screen points), with no ring.
pub fn ElementRing::show_seeking(
  self : ElementRing,
  at : @CoreFoundation.CGPoint,
) -> Unit {
  self.show_at(
    { x: at.x, y: at.y, w: 0.0, h: 0.0, },
    seeking_chip,
    visible_frame_at(at),
  )
}

///|
fn ElementRing::show_at(
  self : ElementRing,
  frame : @core.PanelFrame,
  chip : String,
  screen : @core.PanelFrame,
) -> Unit {
  let p = self.ensure()
  if self.drawn != Some((frame, chip)) {
    self.drawn = Some((frame, chip))
    self.layout(frame, chip, screen)
  }
  if !self.shown {
    self.shown = true
    self.gen += 1
    guard p.ink.layer() is Some(layer) else { return }
    layer.remove_all_animations()
    p.win.order_front_regardless()
    fade(layer, 0.0, 1.0, ring_fade_s)
  }
}

///|
pub fn ElementRing::hide(self : ElementRing) -> Unit {
  guard self.shown && self.parts is Some(p) else { return }
  self.shown = false
  self.drawn = None
  self.gen += 1
  let gen = self.gen
  if p.ink.layer() is Some(layer) {
    fade(layer, layer.opacity(), 0.0, ring_fade_s)
  }
  self.timers.after(ring_fade_s + 0.02, fn() {
    if self.gen == gen {
      p.win.order_out()
    }
  })
}

///|
/// Offscreen shots only: ring `frame` (AppKit screen points) with `chip`
/// text over `backdrop` drawn at `rect`, on a stand-in `screen`.
pub fn ElementRing::stage(
  self : ElementRing,
  frame : @core.PanelFrame,
  chip : String,
  screen~ : @core.PanelFrame,
  backdrop? : (@AppKit.NSView, @core.PanelFrame),
) -> Unit {
  let p = self.ensure()
  if backdrop is Some((view, _)) {
    if self.backdrop is Some((old, _)) {
      old.remove_from_superview()
    }
    p.content.add_subview_positioned(
      view,
      @AppKit.NSWindowOrderingMode::below(),
      relative_to=p.ink,
    )
    self.backdrop = backdrop
  }
  self.drawn = None
  self.show_at(frame, chip, screen)
}

///|
/// Offscreen shots only: write the overlay as it stands to a PNG.
pub fn ElementRing::capture_png(self : ElementRing, path : String) -> Bool {
  guard self.parts is Some(p) else { return false }
  if p.ink.layer() is Some(layer) {
    layer.remove_all_animations()
    layer.set_opacity(1.0)
  }
  p.content.layout_subtree_if_needed()
  let bounds = p.content.bounds()
  guard p.content.bitmap_image_rep_for_caching_display_in_rect(bounds)
    is Some(rep) else {
    return false
  }
  p.content.cache_display_in_rect(bounds, to_bitmap_image_rep=rep)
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
pub fn ElementRing::close(self : ElementRing) -> Unit {
  self.shown = false
  self.drawn = None
  self.gen += 1
  if self.parts is Some(p) {
    p.win.order_out()
  }
}
