///|
/// The selection a note is about: the frontmost app's selected passage
/// (bounding box and last line), read over Accessibility when the note
/// starts and re-read by `refresh` so the note and voice tab follow the text
/// as it scrolls. Nothing is drawn beside the passage.

///|
pub struct SelectionRail {
  /// Selection bounding box and last-line rect (top-left origin) of the current note.
  priv mut geometry : @axcore.SelectionGeometry?
  /// Retained Accessibility element captured with `geometry`, reused on follow refreshes.
  priv mut target : @ax.SelectionTarget?
  /// Whether `AXEnhancedUserInterface` opt-in is allowed by config.
  priv mut allow_enhanced_ui : Bool
  /// Media-time deadline while waiting for exact bounds after enabling
  /// `AXEnhancedUserInterface` (0.0 when not waiting).
  priv mut awaiting_exact_until : Double
}

///|
/// Window (seconds) during which a pointer-fallback note keeps polling for
/// exact bounds after enabling `AXEnhancedUserInterface` (~2 s Chromium
/// debounce plus margin).
let await_exact_window_s : Double = 5.0

///|
pub fn SelectionRail::new() -> SelectionRail {
  {
    geometry: None,
    target: None,
    allow_enhanced_ui: true,
    awaiting_exact_until: 0.0,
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
  r : @axcore.Rect,
  screen_h : Double,
) -> @core.PanelFrame {
  { x: r.x, y: screen_h - r.y - r.h, w: r.w, h: r.h, }
}

///|
fn to_appkit_frame(r : @axcore.Rect) -> @core.PanelFrame {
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
/// Read the frontmost app's selection afresh, keeping its AX element only when
/// there is something to follow: geometry, or exact bounds on their way.
/// Returns whether they are.
fn SelectionRail::read_selection(
  self : SelectionRail,
) -> (@axcore.SelectionGeometry?, Bool) {
  self.drop_target()
  let found = @ax.selection(allow_enhanced_ui=self.allow_enhanced_ui)
  self.target = found.target
  if found.geometry is None && !found.awaiting_exact {
    self.drop_target()
  }
  (found.geometry, found.awaiting_exact)
}

///|
/// Snapshot the frontmost app's selection and retain its AX element for cheap
/// follow refreshes; call before the card takes focus.
pub fn SelectionRail::capture(
  self : SelectionRail,
  allow_enhanced_ui~ : Bool = true,
) -> Unit {
  self.allow_enhanced_ui = allow_enhanced_ui
  rail_capture_count.val += 1
  let (geom, awaiting_exact) = self.read_selection()
  self.geometry = geom
  self.awaiting_exact_until = if awaiting_exact {
    @QuartzCore.ca_current_media_time() + await_exact_window_s
  } else {
    0.0
  }
}

///|
/// Forget the selection and release the cached AX element.
pub fn SelectionRail::clear(self : SelectionRail) -> Unit {
  self.drop_target()
  self.geometry = None
  self.awaiting_exact_until = 0.0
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
/// exact). A selection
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
      let again = t.refresh()
      if again.geometry is Some(_) {
        again.geometry
      } else if !again.stopped && awaiting && self.geometry is None {
        // Still waiting for Chromium's debounce on a live element; avoid
        // repeated full captures.
        None
      } else {
        self.read_selection().0
      }
    }
    None => self.read_selection().0
  }
  match next {
    Some(g) => {
      if !g.approximate {
        self.awaiting_exact_until = 0.0
      }
      if Some(g) != self.geometry {
        self.geometry = Some(g)
        true
      } else {
        false
      }
    }
    None => false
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
pub fn SelectionRail::close(self : SelectionRail) -> Unit {
  self.drop_target()
}
