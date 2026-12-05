///|
/// Selection margin rail: a quiet 2.5px aurora bar just left of the text a
/// note is about, in its own transparent, click-through, non-activating
/// overlay panel. A static snapshot of the selection's line rects taken when
/// the note starts (it does not follow scrolling).

///|
let rail_gap : Double = 9.0

///|
let rail_width : Double = 2.5

///|
let rail_halo_width : Double = 7.0

///|
/// Clear margin around the bar inside the overlay window.
let rail_pad : Double = 14.0

///|
let rail_fade_in_s : Double = 0.2

///|
let rail_fade_out_s : Double = 0.16

///|
/// Halo opacity while not recording.
pub let rail_calm_halo : Double = 0.2

///|
pub struct SelectionRail {
  priv timers : Timers
  priv mut win : @AppKit.NSWindow?
  priv mut root : @QuartzCore.CALayer?
  priv mut halo : @QuartzCore.CAGradientLayer?
  /// Selection line rects (x, y, w, h; top-left origin) of the current note.
  priv mut rects : Array[(Double, Double, Double, Double)]
  priv mut shown : Bool
  /// Bumped on every show/hide so a stale fade-out never orders out.
  priv mut gen : Int32
}

///|
pub fn SelectionRail::new(timers : Timers) -> SelectionRail {
  {
    timers,
    win: None,
    root: None,
    halo: None,
    rects: [],
    shown: false,
    gen: 0,
  }
}

///|
/// Snapshot the frontmost app's selection; call before the card takes focus.
pub fn SelectionRail::capture(self : SelectionRail) -> Unit {
  self.rects = @sys.sp_selection_line_rects()
}

///|
/// Forget the selection and fade the rail out.
pub fn SelectionRail::clear(self : SelectionRail) -> Unit {
  self.rects = []
  self.set_visible(false, false)
}

///|
pub fn SelectionRail::has_rects(self : SelectionRail) -> Bool {
  !self.rects.is_empty()
}

///|
fn primary_screen_height() -> Double {
  let screens = @AppKit.NSScreen::screens()
  let first : @AppKit.NSScreen? = if screens.len() > 0 {
    screens.get_as(0)
  } else {
    None
  }
  match first {
    Some(sc) => sc.frame().size.height
    None => 900.0
  }
}

///|
fn SelectionRail::ensure_window(
  self : SelectionRail,
) -> (@AppKit.NSWindow, @QuartzCore.CALayer)? {
  if self.win is Some(w) && self.root is Some(r) {
    return Some((w, r))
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
  guard content.layer() is Some(host) else { return None }
  let root = @QuartzCore.CALayer::new()
  root.set_opacity(0.0)
  host.add_sublayer(root)
  self.win = Some(win)
  self.root = Some(root)
  Some((win, root))
}

///|
/// Gradient masked to a rounded vertical strip.
fn rail_strip(
  bounds : @CoreFoundation.CGRect,
  strip : @CoreFoundation.CGRect,
  flowing : Bool,
) -> @QuartzCore.CAGradientLayer {
  let g = aurora_gradient(vertical=true, flowing~)
  g.as_calayer().set_frame(bounds)
  let mask = @QuartzCore.CAShapeLayer::new()
  mask.set_fill_color(Some(hex_cg_color("#FFFFFF")))
  mask.as_calayer().set_frame(bounds)
  set_rounded_path(mask, strip, strip.size.width * 0.5)
  g.as_calayer().set_mask(Some(mask.as_calayer()))
  g
}

///|
fn fade(
  layer : @QuartzCore.CALayer,
  from : Double,
  to : Double,
  s : Double,
) -> Unit {
  without_actions(fn() { layer.set_opacity(to) })
  let anim = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("opacity")),
  )
  anim.set_from_value(Some(ns_num(from).as_nsobject()))
  anim.set_to_value(Some(ns_num(to).as_nsobject()))
  anim.as_camediatiming().set_duration(s)
  anim
  .as_caanimation()
  .set_timing_function(
    timing_named(@QuartzCore.k_ca_media_timing_function_ease_out()),
  )
  layer.add_animation(anim.as_caanimation(), for_key=ns_str("fade"))
}

///|
fn SelectionRail::show(self : SelectionRail, reduce_motion : Bool) -> Unit {
  guard !self.rects.is_empty() else { return }
  guard self.ensure_window() is Some((win, root)) else { return }
  let mut top = self.rects[0].1
  let mut bottom = self.rects[0].1 + self.rects[0].3
  let mut left = self.rects[0].0
  for r in self.rects {
    top = top.min(r.1)
    bottom = bottom.max(r.1 + r.3)
    left = left.min(r.0)
  }
  let span = (bottom - top).max(4.0)
  let x = left - rail_gap
  let w = 2.0 * rail_pad
  let h = span + 2.0 * rail_pad
  win.set_frame(
    @CoreFoundation.CGRect::new(
      x - rail_pad,
      primary_screen_height() - bottom - rail_pad,
      w,
      h,
    ),
    display=false,
  )
  let bounds = @CoreFoundation.CGRect::new(0.0, 0.0, w, h)
  let cx = rail_pad
  without_actions(fn() {
    if root.sublayers() is Some(old) {
      for i in 0..<old.len() {
        let l : @QuartzCore.CALayer? = old.get_as(i)
        if l is Some(layer) {
          layer.remove_from_superlayer()
        }
      }
    }
    root.set_frame(bounds)
    let halo = rail_strip(
      bounds,
      @CoreFoundation.CGRect::new(
        cx - rail_halo_width * 0.5,
        rail_pad - 2.0,
        rail_halo_width,
        span + 4.0,
      ),
      !reduce_motion,
    )
    halo.as_calayer().set_opacity(rail_calm_halo)
    let bar = rail_strip(
      bounds,
      @CoreFoundation.CGRect::new(
        cx - rail_width * 0.5,
        rail_pad,
        rail_width,
        span,
      ),
      !reduce_motion,
    )
    root.add_sublayer(halo.as_calayer())
    root.add_sublayer(bar.as_calayer())
    self.halo = Some(halo)
  })
  win.set_alpha_value(1.0)
  win.order_front_regardless()
  fade(root, 0.0, 1.0, rail_fade_in_s)
}

///|
fn SelectionRail::hide(self : SelectionRail) -> Unit {
  guard self.win is Some(win) && self.root is Some(root) else { return }
  fade(root, root.opacity(), 0.0, rail_fade_out_s)
  let gen = self.gen
  self.timers.after(rail_fade_out_s + 0.02, fn() {
    if self.gen == gen && !self.shown {
      win.order_out()
    }
  })
}

///|
/// Show or hide the rail (no-op when unchanged; never shows without rects).
pub fn SelectionRail::set_visible(
  self : SelectionRail,
  on : Bool,
  reduce_motion : Bool,
) -> Unit {
  let want = on && !self.rects.is_empty()
  if want == self.shown {
    return
  }
  self.shown = want
  self.gen += 1
  if want {
    self.show(reduce_motion)
  } else {
    self.hide()
  }
}

///|
/// Halo opacity behind the bar (follows speech while recording).
pub fn SelectionRail::set_halo(self : SelectionRail, opacity : Double) -> Unit {
  if self.shown && self.halo is Some(h) {
    without_actions(fn() { h.as_calayer().set_opacity(opacity) })
  }
}

///|
pub fn SelectionRail::close(self : SelectionRail) -> Unit {
  self.shown = false
  self.gen += 1
  if self.win is Some(w) {
    w.order_out()
  }
}
