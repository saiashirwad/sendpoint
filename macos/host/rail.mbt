///|
/// The bracket: a plain 2.5 pt ember bar just left of the text a note is
/// about, in its own transparent, click-through, non-activating overlay
/// panel. While the note hangs below the passage the bar runs on down to the
/// note's bottom edge. The selection's geometry (bounding box and last line)
/// is read when the note starts and re-read by `refresh` so the bar follows
/// the text as it scrolls.

///|
let rail_gap : Double = 9.0

///|
let rail_width : Double = 2.5

///|
/// Clear margin around the bar inside the overlay window.
let rail_pad : Double = 14.0

///|
pub let rail_fade_in_s : Double = 0.2

///|
pub let rail_fade_out_s : Double = 0.16

///|
/// Embeddable ember bracket view (2.5 pt rounded bar, 9 pt left of the
/// passage's first column) shared with offscreen film stages.
pub struct BracketView {
  priv root : @AppKit.NSView
  priv bar : @QuartzCore.CALayer
}

///|
pub fn BracketView::new() -> BracketView {
  let root = make_passthrough_view(
    @CoreFoundation.CGRect::new(0.0, 0.0, 28.0, 28.0),
  )
  root.set_autoresizing_mask(
    @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
    @AppKit.NSAutoresizingMaskOptions::view_height_sizable(),
  )
  let bar = @QuartzCore.CALayer::new()
  bar.set_background_color(Some(ember_color().cg_color()))
  bar.set_corner_radius(rail_width * 0.5)
  bar.set_contents_scale(2.0)
  bar.set_opacity(0.0)
  if root.layer() is Some(host) {
    host.add_sublayer(bar)
  }
  { root, bar, }
}

///|
pub fn BracketView::view(self : BracketView) -> @AppKit.NSView {
  self.root
}

///|
/// Place the ember bracket beside `passage` (AppKit bottom-left coordinates
/// inside the parent view), running `tail` points on below `passage` at
/// `alpha`.
pub fn BracketView::update(
  self : BracketView,
  passage : @core.PanelFrame,
  tail~ : Double = 0.0,
  alpha~ : Double = 1.0,
) -> Unit {
  let span = (passage.h + tail).max(4.0)
  let x = passage.x - rail_gap - rail_width * 0.5
  let y = passage.y - tail
  @QuartzCore.CATransaction::without_actions(fn() {
    self.bar.set_frame(@CoreFoundation.CGRect::new(x, y, rail_width, span))
    self.bar.set_opacity(alpha)
  })
  self.root.set_hidden(alpha <= 0.001)
}

///|
pub fn BracketView::hide(self : BracketView) -> Unit {
  @QuartzCore.CATransaction::without_actions(fn() { self.bar.set_opacity(0.0) })
  self.root.set_hidden(true)
}

///|
pub struct SelectionRail {
  priv timers : Timers
  priv mut win : @AppKit.NSWindow?
  priv mut root : @QuartzCore.CALayer?
  priv mut bar : @QuartzCore.CALayer?
  /// Selection bounding box and last-line rect (top-left origin) of the current note.
  priv mut geometry : @sys.SelectionGeometry?
  /// Retained Accessibility element captured with `geometry`, reused on follow refreshes.
  priv mut target : @sys.SelectionTarget?
  /// Whether `AXEnhancedUserInterface` opt-in is allowed by config.
  priv mut allow_enhanced_ui : Bool
  /// Media-time deadline while waiting for exact bounds after enabling
  /// `AXEnhancedUserInterface` (0.0 when not waiting).
  priv mut awaiting_exact_until : Double
  priv mut shown : Bool
  /// How far the bar runs on below the passage (down to a note under it).
  priv mut tail : Double
  /// Bumped on every show/hide so a stale fade-out never orders out.
  priv mut gen : Int32
}

///|
/// Window (seconds) during which a pointer-fallback note keeps polling for
/// exact bounds after enabling `AXEnhancedUserInterface` (~2 s Chromium
/// debounce plus margin).
let await_exact_window_s : Double = 5.0

///|
pub fn SelectionRail::new(timers : Timers) -> SelectionRail {
  {
    timers,
    win: None,
    root: None,
    bar: None,
    geometry: None,
    target: None,
    allow_enhanced_ui: true,
    awaiting_exact_until: 0.0,
    shown: false,
    tail: 0.0,
    gen: 0,
  }
}

///|
let rail_capture_count : Ref[Int32] = { val: 0, }

///|
let rail_refresh_count : Ref[Int32] = { val: 0, }

///|
pub fn rail_query_counts() -> (Int32, Int32) {
  (rail_capture_count.val, rail_refresh_count.val)
}

///|
pub fn reset_rail_query_counts() -> Unit {
  rail_capture_count.val = 0
  rail_refresh_count.val = 0
}

///|
fn to_appkit_frame_with_h(
  r : @core.AxRect,
  screen_h : Double,
) -> @core.PanelFrame {
  { x: r.x, y: screen_h - r.y - r.h, w: r.w, h: r.h, }
}

///|
fn to_appkit_frame(r : @core.AxRect) -> @core.PanelFrame {
  to_appkit_frame_with_h(r, primary_screen_height())
}

///|
fn SelectionRail::drop_target(self : SelectionRail) -> Unit {
  if self.target is Some(t) {
    t.release()
    self.target = None
  }
}

///|
/// Snapshot the frontmost app's selection and retain its AX element for cheap
/// follow refreshes; call before the card takes focus.
pub fn SelectionRail::capture(
  self : SelectionRail,
  allow_enhanced_ui~ : Bool = true,
) -> Unit {
  self.drop_target()
  self.allow_enhanced_ui = allow_enhanced_ui
  rail_capture_count.val += 1
  let (geom, target, awaiting_exact) = @sys.sp_selection_capture(
    allow_enhanced_ui~,
  )
  self.geometry = geom
  self.target = target
  self.awaiting_exact_until = if awaiting_exact {
    @QuartzCore.ca_current_media_time() + await_exact_window_s
  } else {
    0.0
  }
}

///|
/// Forget the selection, release the cached AX element, and fade the rail out.
pub fn SelectionRail::clear(self : SelectionRail) -> Unit {
  self.drop_target()
  self.geometry = None
  self.awaiting_exact_until = 0.0
  self.tail = 0.0
  self.set_visible(false)
}

///|
pub fn SelectionRail::has_geometry(self : SelectionRail) -> Bool {
  self.geometry is Some(_)
}

///|
/// True when the captured geometry is approximate (derived from element frames
/// rather than exact text-box bounds).
pub fn SelectionRail::is_approximate(self : SelectionRail) -> Bool {
  match self.geometry {
    Some(g) => g.approximate
    None => false
  }
}

///|
/// True while waiting for exact bounds to arrive after enabling
/// `AXEnhancedUserInterface` on a Chromium-family browser.
pub fn SelectionRail::awaiting_exact(self : SelectionRail) -> Bool {
  self.awaiting_exact_until > 0.0 &&
  @QuartzCore.ca_current_media_time() < self.awaiting_exact_until
}

///|
/// The selected passage's bounding box in AppKit screen points (y up), or
/// `None` when the app reported no geometry for the selection.
pub fn SelectionRail::bounds(self : SelectionRail) -> @core.PanelFrame? {
  self.geometry.map(fn(g) { to_appkit_frame(g.bounds) })
}

///|
/// The passage's last (lowest) line in AppKit screen points (y up).
pub fn SelectionRail::last_line(self : SelectionRail) -> @core.PanelFrame? {
  self.geometry.map(fn(g) { to_appkit_frame(g.last_line) })
}

///|
/// Snapshot `(bounds, last_line, last_line_source_h, approximate)` in AppKit
/// screen points with a single primary-screen height lookup.
fn SelectionRail::snapshot(
  self : SelectionRail,
) -> (@core.PanelFrame, @core.PanelFrame, Double, Bool)? {
  self.geometry.map(fn(g) {
    let h = primary_screen_height()
    (
      to_appkit_frame_with_h(g.bounds, h),
      to_appkit_frame_with_h(g.last_line, h),
      g.last_line_source_h,
      g.approximate,
    )
  })
}

///|
/// Re-read the selection's geometry using the retained AX element when present
/// (dropping it and falling back to one full query if the refresh fails); true
/// when the passage moved or changed (including upgrading from approximate to
/// exact), in which case a visible rail has already followed it. A selection
/// the app no longer reports keeps its last geometry, so the note stays where
/// it is.
pub fn SelectionRail::refresh(self : SelectionRail) -> Bool {
  let awaiting = self.awaiting_exact()
  if !awaiting {
    self.awaiting_exact_until = 0.0
  }
  guard self.geometry is Some(_) || awaiting else { return false }
  rail_refresh_count.val += 1
  let next = match self.target {
    Some(t) => {
      let (rg, _, aborted) = t.refresh()
      match rg {
        Some(g) => Some(g)
        None =>
          if !aborted && awaiting && self.geometry is None {
            // Still waiting for Chromium's debounce on a live element; avoid
            // repeated full captures.
            None
          } else {
            self.drop_target()
            let (g, fresh_target, _) = @sys.sp_selection_capture(
              allow_enhanced_ui=self.allow_enhanced_ui,
            )
            self.target = fresh_target
            g
          }
      }
    }
    None => {
      let (g, fresh_target, _) = @sys.sp_selection_capture(
        allow_enhanced_ui=self.allow_enhanced_ui,
      )
      self.target = fresh_target
      g
    }
  }
  match next {
    Some(g) => {
      if !g.approximate {
        self.awaiting_exact_until = 0.0
      }
      if Some(g) != self.geometry {
        self.geometry = Some(g)
        if self.shown {
          ignore(self.layout())
        }
        true
      } else {
        false
      }
    }
    None => false
  }
}

///|
/// Run the bar `tail` points on below the passage (0: the passage only).
pub fn SelectionRail::set_tail(self : SelectionRail, tail : Double) -> Unit {
  if tail == self.tail {
    return
  }
  self.tail = tail
  if self.shown {
    ignore(self.layout())
  }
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
  configure_floating_window(win)
  let content = @AppKit.NSView::with_frame(rect)
  content.set_wants_layer(true)
  win.set_view(view=content)
  guard content.layer() is Some(host) else { return None }
  let root = @QuartzCore.CALayer::new()
  root.set_opacity(0.0)
  host.add_sublayer(root)
  let bar = @QuartzCore.CALayer::new()
  bar.set_background_color(Some(ember_color().cg_color()))
  bar.set_corner_radius(rail_width * 0.5)
  root.add_sublayer(bar)
  self.win = Some(win)
  self.root = Some(root)
  self.bar = Some(bar)
  Some((win, root))
}

///|
fn ns_str(s : String) -> @Foundation.NSString {
  @Foundation.NSString::of(s)
}

///|
fn timing_named(name : String?) -> @QuartzCore.CAMediaTimingFunction? {
  match name {
    Some(n) => Some(@QuartzCore.CAMediaTimingFunction::function_with_name(n))
    None => None
  }
}

///|
fn fade(
  layer : @QuartzCore.CALayer,
  from : Double,
  to : Double,
  s : Double,
) -> Unit {
  @QuartzCore.CATransaction::without_actions(fn() { layer.set_opacity(to) })
  let anim = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("opacity")),
  )
  anim.set_from_value(
    Some(@Foundation.NSNumber::number_with_double(from).as_nsobject()),
  )
  anim.set_to_value(
    Some(@Foundation.NSNumber::number_with_double(to).as_nsobject()),
  )
  anim.as_camediatiming().set_duration(s)
  anim
  .as_caanimation()
  .set_timing_function(
    timing_named(@QuartzCore.k_ca_media_timing_function_ease_out()),
  )
  layer.add_animation(anim.as_caanimation(), for_key=ns_str("fade"))
}

///|
/// Put the overlay beside the current geometry, from the passage's top down to
/// its bottom plus `tail`.
fn SelectionRail::layout(
  self : SelectionRail,
) -> (@AppKit.NSWindow, @QuartzCore.CALayer)? {
  guard self.bounds() is Some(b) else { return None }
  guard self.ensure_window() is Some((win, root)) else { return None }
  let span = (b.h + self.tail).max(4.0)
  let x = b.x - rail_gap
  let w = 2.0 * rail_pad
  let h = span + 2.0 * rail_pad
  win.set_frame(
    @CoreFoundation.CGRect::new(x - rail_pad, b.y - self.tail - rail_pad, w, h),
    display=false,
  )
  @QuartzCore.CATransaction::without_actions(fn() {
    root.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
    if self.bar is Some(bar) {
      bar.set_frame(
        @CoreFoundation.CGRect::new(
          rail_pad - rail_width * 0.5,
          rail_pad,
          rail_width,
          span,
        ),
      )
    }
  })
  Some((win, root))
}

///|
fn SelectionRail::show(self : SelectionRail) -> Unit {
  guard self.layout() is Some((win, root)) else { return }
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
/// Show or hide the rail (no-op when unchanged; never shows without geometry).
pub fn SelectionRail::set_visible(self : SelectionRail, on : Bool) -> Unit {
  let want = on && self.geometry is Some(_)
  if want == self.shown {
    return
  }
  self.shown = want
  self.gen += 1
  if want {
    self.show()
  } else {
    self.hide()
  }
}

///|
pub fn SelectionRail::close(self : SelectionRail) -> Unit {
  self.drop_target()
  self.shown = false
  self.gen += 1
  if self.win is Some(w) {
    w.order_out()
  }
}
