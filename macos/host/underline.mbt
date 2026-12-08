///|
/// The voice underline: while a note tied to a passage records, transcribes,
/// finds nothing, or waits for the voice model, a line under the passage's
/// last line (see `@core.Underline`) with its label past the right end. It
/// lives in its own transparent, click-through, non-activating overlay panel
/// that never becomes key.

///|
/// Clear margin around the line inside the overlay window.
let underline_pad : Double = 6.0

///|
let underline_stroke : Double = 1.5

///|
/// Opacity of the flat line while transcribing (and the progress track).
let underline_dim_alpha : Double = 0.35

///|
let underline_label_size : Double = 10.5

///|
let underline_fade_in_s : Double = 0.16

///|
fn dim_ink_color() -> @AppKit.NSColor {
  @AppKit.NSColor::color_with_srgb_red(
    156.0 / 255.0,
    green=156.0 / 255.0,
    blue=152.0 / 255.0,
    alpha=1.0,
  )
}

///|
fn ember_color() -> @AppKit.NSColor {
  @AppKit.NSColor::color_with_srgb_red(
    1.0,
    green=106.0 / 255.0,
    blue=61.0 / 255.0,
    alpha=1.0,
  )
}

///|
pub struct PassageUnderline {
  priv timers : Timers
  priv mut win : @AppKit.NSWindow?
  /// Layer-backed view holding the line layers and the label.
  priv mut ink : @AppKit.NSView?
  /// The waveform, or the flat line / progress track.
  priv mut track : @QuartzCore.CAShapeLayer?
  /// The travelling dash while transcribing, the fill of the progress bar.
  priv mut run : @QuartzCore.CAShapeLayer?
  priv mut label : @AppKit.NSTextField?
  /// Offscreen shots only: a stand-in page drawn under the line, and its
  /// rect in screen points.
  priv mut backdrop : (@AppKit.NSView, @core.PanelFrame)?
  priv mut state : @core.Underline?
  /// The passage's last line in AppKit screen points (y up).
  priv mut line : @core.PanelFrame
  priv mut shown : Bool
  /// Bumped on every show/hide so a stale fade-out never orders out.
  priv mut gen : Int32
}

///|
pub fn PassageUnderline::new(timers : Timers) -> PassageUnderline {
  {
    timers,
    win: None,
    ink: None,
    track: None,
    run: None,
    label: None,
    backdrop: None,
    state: None,
    line: { x: 0.0, y: 0.0, w: 0.0, h: 0.0, },
    shown: false,
    gen: 0,
  }
}

///|
/// Visible (or fading in): a voice note's line is on screen.
pub fn PassageUnderline::is_shown(self : PassageUnderline) -> Bool {
  self.shown
}

///|
pub fn PassageUnderline::state(self : PassageUnderline) -> @core.Underline? {
  self.state
}

///|
fn line_layer() -> @QuartzCore.CAShapeLayer {
  let l = @QuartzCore.CAShapeLayer::new()
  l.set_fill_color(None)
  l.set_stroke_color(Some(ember_cg_color()))
  l.set_line_width(underline_stroke)
  l.set_line_cap(@QuartzCore.k_ca_line_cap_round().unwrap_or("round"))
  l.set_line_join(@QuartzCore.k_ca_line_join_round().unwrap_or("round"))
  l.as_calayer().set_contents_scale(2.0)
  l
}

///|
fn PassageUnderline::ensure_window(self : PassageUnderline) -> Unit {
  guard self.win is None else { return }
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
  win.set_level(3L) // NSFloatingWindowLevel
  win.set_collection_behavior(
    @AppKit.NSWindowCollectionBehavior::can_join_all_spaces() |
    @AppKit.NSWindowCollectionBehavior::full_screen_auxiliary(),
  )
  win.set_opaque(false)
  win.set_background_color(@AppKit.NSColor::clear_color())
  win.set_has_shadow(false)
  win.set_ignores_mouse_events(true)
  win.set_hides_on_deactivate(false)
  win.set_released_when_closed(false)
  win.set_animation_behavior(@AppKit.NSWindowAnimationBehavior::none())
  let content = @AppKit.NSView::with_frame(rect)
  content.set_wants_layer(true)
  win.set_view(view=content)
  let ink = @AppKit.NSView::with_frame(rect)
  ink.set_wants_layer(true)
  ink.set_autoresizing_mask(
    @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
    @AppKit.NSAutoresizingMaskOptions::view_height_sizable(),
  )
  content.add_subview(ink)
  let track = line_layer()
  let run = line_layer()
  if ink.layer() is Some(host) {
    host.add_sublayer(track.as_calayer())
    host.add_sublayer(run.as_calayer())
  }
  let label = @AppKit.NSTextField::label("")
  label
  .as_nscontrol()
  .set_font(
    Some(
      @AppKit.NSFont::monospaced_system_font_of_size(
        underline_label_size,
        weight=0.0,
      ),
    ),
  )
  ink.add_subview(label.as_nsview())
  self.win = Some(win)
  self.ink = Some(ink)
  self.track = Some(track)
  self.run = Some(run)
  self.label = Some(label)
}

///|
/// A path along `steps`, `amp` up from the bottom of the line layer.
fn set_steps(
  layer : @QuartzCore.CAShapeLayer,
  steps : Array[@core.PathStep],
) -> Unit {
  guard @CoreGraphics.cg_path_mutable() is Some(path) else { return }
  let amp = @core.underline_amp
  path.with_raw(fn(p) {
    for s in steps {
      match s {
        MoveTo(x, y) =>
          @CoreGraphics.cg_path_move_to_point(Some(p), None, x, amp + y)
        QuadTo(cx, cy, x, y) =>
          @CoreGraphics.cg_path_add_quad_curve_to_point(
            Some(p),
            None,
            cx,
            amp + cy,
            x,
            amp + y,
          )
        LineTo(x, y) =>
          @CoreGraphics.cg_path_add_line_to_point(Some(p), None, x, amp + y)
      }
    }
    layer.set_path(Some(p.as_cgpath()))
  })
}

///|
fn flat_steps(width : Double) -> Array[@core.PathStep] {
  [MoveTo(0.0, 0.0), LineTo(width, 0.0)]
}

///|
/// The travelling dash: stroke start and end sweep the flat line, entering
/// at the left and leaving at the right, forever.
fn run_dash(run : @QuartzCore.CAShapeLayer, width : Double) -> Unit {
  let f = @core.underline_dash / width
  let layer = run.as_calayer()
  // A still capture (offscreen shots) shows the dash a third of the way in.
  run.set_stroke_start(0.33)
  run.set_stroke_end(0.33 + f)
  for key in [("strokeStart", -f, 1.0), ("strokeEnd", 0.0, 1.0 + f)] {
    let (path, from, to) = key
    let anim = @QuartzCore.CABasicAnimation::animation_with_key_path(
      Some(ns_str(path)),
    )
    anim.set_from_value(
      Some(@Foundation.NSNumber::number_with_double(from).as_nsobject()),
    )
    anim.set_to_value(
      Some(@Foundation.NSNumber::number_with_double(to).as_nsobject()),
    )
    let timing = anim.as_camediatiming()
    timing.set_duration(@core.underline_dash_ms / 1000.0)
    timing.set_repeat_count(1.0 / 0.0) // forever
    layer.add_animation(anim.as_caanimation(), for_key=ns_str(path))
  }
}

///|
/// The line shakes once, as the notice pill used to (`@core.shake_offset`).
fn shake(layer : @QuartzCore.CALayer) -> Unit {
  let n = 12
  let values : Array[@Foundation.NSNumber] = []
  let times : Array[@Foundation.NSNumber] = []
  for i in 0..<=n {
    let t = i.to_double() / n.to_double()
    values.push(
      @Foundation.NSNumber::number_with_double(
        @core.shake_offset(t * @core.shake_ms),
      ),
    )
    times.push(@Foundation.NSNumber::number_with_double(t))
  }
  let anim = @QuartzCore.CAKeyframeAnimation::animation_with_key_path(
    Some(ns_str("transform.translation.x")),
  )
  anim.set_values(
    Some(@Foundation.NSArrayOf::from_array(values[:]).as_nsarray()),
  )
  anim.set_key_times(Some(@Foundation.NSArrayOf::from_array(times[:])))
  anim.as_camediatiming().set_duration(@core.shake_ms / 1000.0)
  layer.add_animation(anim.as_caanimation(), for_key=ns_str("shake"))
}

///|
/// Draw `state` under `line` (the passage's last line, AppKit screen
/// points), showing the overlay if it is not up yet.
pub fn PassageUnderline::set(
  self : PassageUnderline,
  state : @core.Underline,
  line : @core.PanelFrame,
  reduce_motion~ : Bool,
) -> Unit {
  self.ensure_window()
  guard self.track is Some(track) &&
    self.run is Some(run) &&
    self.label is Some(label) else {
    return
  }
  let prev = self.state
  let moved = line != self.line
  self.state = Some(state)
  self.line = line
  let width = @core.underline_width(line.w)
  let same_kind = match (prev, state) {
    (Some(Wave(_, ..)), Wave(_, ..))
    | (Some(Flat), Flat)
    | (Some(Progress(_)), Progress(_))
    | (Some(NothingHeard), NothingHeard) => true
    _ => false
  }
  @QuartzCore.CATransaction::without_actions(fn() {
    match state {
      Wave(levels, ..) => set_steps(track, @core.wave_path(levels, width~))
      _ => if !same_kind || moved { set_steps(track, flat_steps(width)) }
    }
    if !same_kind || moved {
      track
      .as_calayer()
      .set_opacity(if state is Wave(_, ..) { 1.0 } else { underline_dim_alpha })
      set_steps(run, flat_steps(width))
      run.as_calayer().remove_all_animations()
      run.set_stroke_start(0.0)
      run.set_stroke_end(state.fill())
      let dash = state is Flat && !reduce_motion
      run.as_calayer().set_hidden(!(dash || state is Progress(_)))
      if dash {
        run_dash(run, width)
      }
      label.set_text_color(
        Some(if state is Wave(_, ..) { ember_color() } else { dim_ink_color() }),
      )
    } else if state is Progress(_) {
      run.set_stroke_end(state.fill())
    }
  })
  let text = state.label()
  if label.text() != text || !same_kind || moved {
    label.set_text(text)
    label.as_nscontrol().size_to_fit()
    self.layout()
  }
  if !self.shown {
    self.layout()
    self.show()
  }
}

///|
/// Follow the passage: the same line under its new last line.
pub fn PassageUnderline::move_to(
  self : PassageUnderline,
  line : @core.PanelFrame,
  reduce_motion~ : Bool,
) -> Unit {
  if self.shown && self.state is Some(s) {
    self.set(s, line, reduce_motion~)
  }
}

///|
/// Put the overlay around the line and its label (and the staged backdrop).
fn PassageUnderline::layout(self : PassageUnderline) -> Unit {
  guard self.win is Some(win) &&
    self.track is Some(track) &&
    self.run is Some(run) &&
    self.label is Some(label) else {
    return
  }
  let amp = @core.underline_amp
  let width = @core.underline_width(self.line.w)
  let centre = self.line.y - @core.underline_gap
  let lsize = label.as_nsview().frame().size
  let lw = if label.text().is_empty() { 0.0 } else { lsize.width }
  let mut x0 = self.line.x - underline_pad
  let mut y0 = centre - amp - underline_pad
  let mut x1 = self.line.x +
    width +
    @core.underline_label_gap +
    lw +
    underline_pad
  let mut y1 = centre + amp + underline_pad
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
  if self.backdrop is Some((view, b)) {
    view.set_frame(@CoreFoundation.CGRect::new(b.x - x0, b.y - y0, b.w, b.h))
  }
  let band = @CoreFoundation.CGRect::new(
    self.line.x - x0,
    centre - amp - y0,
    width,
    2.0 * amp,
  )
  @QuartzCore.CATransaction::without_actions(fn() {
    track.as_calayer().set_frame(band)
    run.as_calayer().set_frame(band)
  })
  label
  .as_nsview()
  .set_frame(
    @CoreFoundation.CGRect::new(
      self.line.x + width + @core.underline_label_gap - x0,
      centre - lsize.height * 0.5 - y0 + 1.0, // optical centre on the line
      lsize.width,
      lsize.height,
    ),
  )
}

///|
fn PassageUnderline::show(self : PassageUnderline) -> Unit {
  guard self.win is Some(win) && self.ink is Some(ink) else { return }
  self.shown = true
  self.gen += 1
  guard ink.layer() is Some(layer) else { return }
  layer.remove_all_animations()
  win.order_front_regardless()
  fade(layer, 0.0, 1.0, underline_fade_in_s)
}

///|
/// Fade the line out over `s` seconds, then order the overlay out.
fn PassageUnderline::fade_out(self : PassageUnderline, s : Double) -> Unit {
  guard self.shown && self.win is Some(win) && self.ink is Some(ink) else {
    return
  }
  self.shown = false
  self.state = None
  self.gen += 1
  let gen = self.gen
  if ink.layer() is Some(layer) {
    fade(layer, layer.opacity(), 0.0, s)
  }
  self.timers.after(s + 0.02, fn() { if self.gen == gen { win.order_out() } })
}

///|
pub fn PassageUnderline::hide(self : PassageUnderline) -> Unit {
  self.fade_out(rail_fade_out_s)
}

///|
/// The recording ended with nothing kept: the line shakes, holds with a dim
/// `nothing heard` past its end, then fades; `done` runs once it is gone
/// (not if another note has taken the line over meanwhile).
pub fn PassageUnderline::nothing_heard(
  self : PassageUnderline,
  reduce_motion~ : Bool,
  done : () -> Unit,
) -> Unit {
  guard self.shown && self.track is Some(track) else { return }
  self.set(NothingHeard, self.line, reduce_motion~)
  if !reduce_motion {
    shake(track.as_calayer())
  }
  let gen = self.gen
  let fade_s = @core.nothing_heard_fade_ms / 1000.0
  self.timers.after(@core.nothing_heard_ms() / 1000.0 - fade_s, fn() {
    if self.gen == gen && self.state is Some(NothingHeard) {
      self.fade_out(fade_s)
      let faded = self.gen
      self.timers.after(fade_s, fn() { if self.gen == faded { done() } })
    }
  })
}

///|
/// Offscreen shots only: draw `view` under the line, at `rect` in screen
/// points (y up), so the line can be judged against text.
pub fn PassageUnderline::stage_backdrop(
  self : PassageUnderline,
  view : @AppKit.NSView,
  rect : @core.PanelFrame,
) -> Unit {
  self.ensure_window()
  guard self.win is Some(win) &&
    self.ink is Some(ink) &&
    win.content_view() is Some(content) else {
    return
  }
  if self.backdrop is Some((old, _)) {
    old.remove_from_superview()
  }
  content.add_subview_positioned(
    view,
    @AppKit.NSWindowOrderingMode::below(),
    relative_to=ink,
  )
  self.backdrop = Some((view, rect))
  self.layout()
}

///|
/// Offscreen shots only: write the overlay as it stands to a PNG.
pub fn PassageUnderline::capture_png(
  self : PassageUnderline,
  path : String,
) -> Bool {
  guard self.win is Some(win) && win.content_view() is Some(content) else {
    return false
  }
  if self.ink is Some(ink) && ink.layer() is Some(layer) {
    // Captures skip running animations: show the line at rest.
    layer.remove_all_animations()
    layer.set_opacity(1.0)
  }
  content.layout_subtree_if_needed()
  let bounds = content.bounds()
  guard content.bitmap_image_rep_for_caching_display_in_rect(bounds)
    is Some(rep) else {
    return false
  }
  content.cache_display_in_rect(bounds, to_bitmap_image_rep=rep)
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
pub fn PassageUnderline::close(self : PassageUnderline) -> Unit {
  self.shown = false
  self.state = None
  self.gen += 1
  if self.win is Some(w) {
    w.order_out()
  }
}
