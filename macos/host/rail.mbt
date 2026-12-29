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
/// True while waiting for exact bounds to arrive after enabling
/// `AXEnhancedUserInterface` on a Chromium-family browser.
pub fn SelectionRail::awaiting_exact(self : SelectionRail) -> Bool {
  self.awaiting_exact_until > 0.0 &&
  @QuartzCore.ca_current_media_time() < self.awaiting_exact_until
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
/// it is, and so does the note when other text is selected now, there or in
/// another app: `about` is the note's passage.
pub fn SelectionRail::refresh(self : SelectionRail, about~ : String) -> Bool {
  let awaiting = self.awaiting_exact()
  if !awaiting {
    self.awaiting_exact_until = 0.0
  }
  guard self.geometry is Some(_) || awaiting else { return false }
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
    Some(g) if Some(g) != self.geometry => {
      let now = @core.trimmed(@sys.sp_selection_read().unwrap_or(""))
      guard now.is_empty() || now == @core.trimmed(about) else { return false }
      if !g.approximate {
        self.awaiting_exact_until = 0.0
      }
      self.geometry = Some(g)
      true
    }
    _ => false
  }
}

///|
fn primary_screen_height() -> Double {
  match @AppKit.NSScreen::primary_screen() {
    Some(sc) => sc.frame().size.height
    None => 900.0
  }
}

///|
fn ns_str(s : String) -> @Foundation.NSString {
  @Foundation.NSString::of(s)
}

///|
fn fade(
  layer : @QuartzCore.CALayer,
  from : Double,
  to : Double,
  s : Double,
) -> Unit {
  @QuartzCore.CATransaction::without_actions(fn() { layer.set_opacity(to) })
  animate_layer(
    layer,
    "opacity",
    from,
    to,
    s,
    timing=@QuartzCore.k_ca_media_timing_function_ease_out().map(
      @QuartzCore.CAMediaTimingFunction::function_with_name,
    ),
  )
}
