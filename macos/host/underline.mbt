///|
/// The voice tab: while a note tied to a passage records, transcribes or
/// ends with nothing kept, a small pill hangs just under the passage's last
/// line (see `@core.Underline`). While the microphone is open it is smoked
/// glass with the crimson sphere, bone level bars and the timer; once it
/// closes the glass clears, with graphite bars shimmering (a take with no
/// passage instead keeps its smoked tab, with a spinner for the sphere), then a ceramic
/// pill reads `nothing heard` or the failure notice. While the voice model
/// downloads, the tab sits past the line's end and fills. It lives in its own transparent, click-through, non-activating
/// overlay panel that never becomes key.

///|
/// Clear margin around the tab inside the overlay window, wide enough for
/// its shadow to fade out fully and for the shake.
let underline_pad : Double = 28.0

///|
let underline_label_size : Double = 11.0

///|
let underline_fade_in_s : Double = 0.16

///|
let underline_fade_out_s : Double = 0.16

///|
/// Ink on the tab: the act ink on smoked glass while the microphone is
/// open, the primary ink on clear glass and ceramic after.
fn tab_ink(
  state : @core.Underline,
  theme : @ui.Theme,
  alpha~ : Double = 1.0,
) -> @AppKit.NSColor {
  let k = theme.inks()
  match state {
    Wave(_, ..) | Busy(_, ..) => ink_color(k.act, alpha~)
    Ended(_) => ink_color(k.secondary, alpha~)
    _ => ink_color(k.primary, alpha~)
  }
}

///|
/// The tab's material: smoked glass while the microphone is open (and while
/// a take with no passage transcribes), clear glass while it works (transcribing,
/// downloading), and a ceramic pill for the words it ends on
/// (`nothing heard`, a failure).
fn tab_material(state : @core.Underline) -> @ui.Material {
  match state {
    Wave(_, ..) | Busy(_, ..) => Smoke
    Ended(_) => Ceramic
    _ => Clear
  }
}

///|
/// Embeddable voice tab (glass pill with sphere, level bars, label and
/// download fill) shared between the floating `PassageUnderline` window and offscreen
/// film stages.
pub struct UnderlineView {
  /// Click-through view filling the parent; the tab is placed inside it.
  priv ink : @AppKit.NSView
  /// The tab itself (shakes as one).
  priv tab : @AppKit.NSView
  priv glass : GlassView
  /// Holds the fill, dot and bars above the glass (AppKit keeps a view's own
  /// sublayers under its subviews).
  priv parts : @AppKit.NSView
  /// The download's fill, from the tab's left end.
  priv fill : @QuartzCore.CALayer
  /// The crimson sphere.
  priv dot : @QuartzCore.CAGradientLayer
  /// A bone arc turning in the sphere's place while a floating take
  /// transcribes.
  priv spinner : @QuartzCore.CAShapeLayer
  priv bars : Array[@QuartzCore.CALayer]
  priv label : @AppKit.NSTextField
  priv mut state : @core.Underline?
  priv mut theme : @ui.Theme
}

///|
/// `live` puts the system blur under the glass (on screen only).
pub fn UnderlineView::new(live~ : Bool = false) -> UnderlineView {
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, 28.0, 28.0)
  let ink = make_passthrough_view(rect)
  ink.set_autoresizing_mask(
    @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
    @AppKit.NSAutoresizingMaskOptions::view_height_sizable(),
  )
  let tab = make_passthrough_view(rect)
  ink.add_subview(tab)
  let glass = GlassView::new(live~, material=Smoke)
  glass.set_shadow(true)
  tab.add_subview(glass.view())
  let parts = make_passthrough_view(rect)
  tab.add_subview(parts)
  // The download fill: a graphite tint growing across the clear pill.
  let fill = @QuartzCore.CALayer::new()

  let dot = @QuartzCore.CAGradientLayer::new()
  style_sphere(dot, @core.voice_tab_dot)
  let spinner = make_spinner(@core.voice_tab_dot)
  let bars = Array::makei(@core.voice_tab_bars, fn(_) {
    let b = @QuartzCore.CALayer::new()
    b.set_corner_radius(@core.voice_tab_bar_w * 0.5)
    b
  })
  if parts.layer() is Some(host) {
    for l in [fill, dot.as_calayer(), spinner.as_calayer(), ..bars] {
      l.set_contents_scale(2.0)
      host.add_sublayer(l)
    }
  }
  let label = @AppKit.NSTextField::label("")
  tab.add_subview(label.as_nsview())
  let view = {
    ink,
    tab,
    glass,
    parts,
    fill,
    dot,
    spinner,
    bars,
    label,
    state: None,
    theme: Light,
  }
  view.apply_inks()
  view
}

///|
/// Recast the tab for `theme` (the system appearance changed).
pub fn UnderlineView::set_theme(
  self : UnderlineView,
  theme : @ui.Theme,
) -> Unit {
  if self.theme != theme {
    self.theme = theme
    self.glass.set_theme(theme)
    self.apply_inks()
  }
}

///|
/// Colour the label, bars, spinner and download fill for the current state
/// and theme.
fn UnderlineView::apply_inks(self : UnderlineView) -> Unit {
  let k = self.theme.inks()
  let ink = match self.state {
    Some(s) => tab_ink(s, self.theme)
    None => ink_color(k.act)
  }
  self.label.set_text_color(Some(ink))
  @QuartzCore.CATransaction::without_actions(fn() {
    for bar in self.bars {
      bar.set_background_color(Some(ink.cg_color()))
    }
    self.spinner.set_stroke_color(Some(ink_color(k.act).cg_color()))
    self.fill.set_background_color(
      Some(ink_color(k.primary, alpha=0.16).cg_color()),
    )
  })
}

///|
/// Thickness of the spinner's arc.
let spinner_line_w : Double = 1.5

///|
/// One turn of the spinner.
let spinner_turn_s : Double = 0.9

///|
/// A bone arc, most of a circle `d` across, with round ends.
fn make_spinner(d : Double) -> @QuartzCore.CAShapeLayer {
  let layer = @QuartzCore.CAShapeLayer::new()
  layer.set_fill_color(None)
  layer.set_line_width(spinner_line_w)
  layer.set_stroke_end(0.72)
  if @QuartzCore.k_ca_line_cap_round() is Some(cap) {
    layer.set_line_cap(cap)
  }
  if @CoreGraphics.cg_path_mutable() is Some(path) {
    path.with_raw(fn(p) {
      let r = d * 0.5
      @CoreGraphics.cg_path_add_arc(
        Some(p),
        None,
        r,
        r,
        r - spinner_line_w * 0.5,
        @math.PI * 0.5,
        @math.PI * 2.5,
        false,
      )
      layer.set_path(Some(p.as_cgpath()))
    })
  }
  layer
}

///|
/// Turn the spinner clockwise, forever.
fn run_spinner(layer : @QuartzCore.CALayer) -> Unit {
  let anim = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("transform.rotation.z")),
  )
  anim.set_from_value(
    Some(@Foundation.NSNumber::number_with_double(0.0).as_nsobject()),
  )
  anim.set_to_value(
    Some(
      @Foundation.NSNumber::number_with_double(-2.0 * @math.PI).as_nsobject(),
    ),
  )
  let timing = anim.as_camediatiming()
  timing.set_duration(spinner_turn_s)
  timing.set_repeat_count(1.0 / 0.0) // forever
  layer.add_animation(anim.as_caanimation(), for_key=ns_str("spin"))
}

///|
pub fn UnderlineView::view(self : UnderlineView) -> @AppKit.NSView {
  self.ink
}

///|
fn underline_same_kind(a : @core.Underline?, b : @core.Underline) -> Bool {
  match (a, b) {
    (Some(Wave(_, ..)), Wave(_, ..))
    | (Some(Flat), Flat)
    | (Some(Busy(_, ..)), Busy(_, ..))
    | (Some(Progress(_)), Progress(_))
    | (Some(Ended(_)), Ended(_)) => true
    _ => false
  }
}

///|
/// The timer counts in monospaced digits; words read in the system font.
fn tab_label_font(state : @core.Underline) -> @AppKit.NSFont {
  if state is (Wave(_, ..) | Busy(_, ..)) {
    @AppKit.NSFont::monospaced_digit_system_font_of_size(
      underline_label_size,
      weight=0.3,
    )
  } else {
    @AppKit.NSFont::system_font_of_size_weight(underline_label_size, 0.3)
  }
}

///|
/// Width of the label's ink (the text field adds ~2 pt of cell padding a side).
fn UnderlineView::label_w(self : UnderlineView) -> Double {
  if self.label.text().is_empty() {
    0.0
  } else {
    (self.label.as_nsview().frame().size.width - 4.0).max(0.0)
  }
}

///|
/// The shimmer across still bars while transcribing, forever.
fn run_shimmer(bars : Array[@QuartzCore.CALayer]) -> Unit {
  let steps = 24
  for i, bar in bars {
    let values : Array[@Foundation.NSNumber] = []
    let times : Array[@Foundation.NSNumber] = []
    for k in 0..<=steps {
      let t = k.to_double() / steps.to_double()
      values.push(
        @Foundation.NSNumber::number_with_double(
          @core.voice_tab_shimmer_alpha(i, t),
        ),
      )
      times.push(@Foundation.NSNumber::number_with_double(t))
    }
    let anim = @QuartzCore.CAKeyframeAnimation::animation_with_key_path(
      Some(ns_str("opacity")),
    )
    anim.set_values(
      Some(@Foundation.NSArrayOf::from_array(values[:]).as_nsarray()),
    )
    anim.set_key_times(Some(@Foundation.NSArrayOf::from_array(times[:])))
    let timing = anim.as_camediatiming()
    timing.set_duration(@core.voice_tab_shimmer_ms / 1000.0)
    timing.set_repeat_count(1.0 / 0.0) // forever
    bar.add_animation(anim.as_caanimation(), for_key=ns_str("shimmer"))
  }
}

///|
/// Update the tab's parts for `state`; returns true when its size changed
/// (caller should relayout). `shimmer` starts the live shimmer; offscreen
/// stages pass a fixed phase to `update` instead.
fn UnderlineView::apply_state(
  self : UnderlineView,
  state : @core.Underline,
  shimmer~ : Bool,
) -> Bool {
  let same_kind = underline_same_kind(self.state, state)
  self.state = Some(state)
  let text = state.label()
  let changed = self.label.text() != text || !same_kind
  if !same_kind {
    self.label.as_nscontrol().set_font(Some(tab_label_font(state)))
    self.glass.set_material(tab_material(state))
    self.apply_inks()
  }
  if changed {
    self.label.set_text(text)
    self.label.as_nscontrol().size_to_fit()
  }
  @QuartzCore.CATransaction::without_actions(fn() {
    self.dot.as_calayer().set_hidden(!state.shows_dot())
    self.spinner.as_calayer().set_hidden(!state.shows_spinner())
    if !same_kind {
      self.spinner.as_calayer().remove_all_animations()
    }
    self.fill.set_hidden(!(state is Progress(_)))
    let heights = match state {
      Wave(levels, ..) | Busy(levels, ..) => @core.voice_tab_bar_heights(levels)
      _ => @core.voice_tab_bar_heights([])
    }
    for i, bar in self.bars {
      bar.set_hidden(!state.shows_bars())
      let b = bar.bounds()
      bar.set_bounds(
        @CoreFoundation.CGRect::new(0.0, 0.0, b.size.width, heights[i]),
      )
      if !same_kind {
        bar.remove_all_animations()
        bar.set_opacity(1.0)
      }
    }
  })
  if state is Wave(levels, ..) {
    self.light_dot(
      @core.voice_dot_opacity(levels),
      animate=same_kind && shimmer,
    )
  }
  if !same_kind && state is (Flat | Busy(_, ..)) && shimmer {
    run_shimmer(self.bars)
  }
  if !same_kind && state is Busy(_, ..) && shimmer {
    run_spinner(self.spinner.as_calayer())
  }
  changed
}

///|
/// How long the sphere takes to light up or dim.
let dot_fade_s : Double = 0.18

///|
/// Light or dim the sphere to `opacity`, easing between the two while the
/// tab is live.
fn UnderlineView::light_dot(
  self : UnderlineView,
  opacity : Double,
  animate~ : Bool,
) -> Unit {
  let dot = self.dot.as_calayer()
  let now = dot.opacity()
  // Layer opacity is single precision: compare loosely.
  guard (now - opacity).abs() > 0.01 else { return }
  if animate {
    fade(dot, now, opacity, dot_fade_s)
  } else {
    @QuartzCore.CATransaction::without_actions(fn() { dot.set_opacity(opacity) })
  }
}

///|
/// Place the tab at `anchor` on `screen` (screen points) inside the ink view
/// whose origin sits at (`origin_x`, `origin_y`).
fn UnderlineView::layout_in(
  self : UnderlineView,
  anchor : @core.TabAnchor,
  screen~ : @core.PanelFrame,
  origin_x~ : Double,
  origin_y~ : Double,
) -> Unit {
  guard self.state is Some(state) else { return }
  let lw = self.label_w()
  let f = @core.voice_tab_frame(state, anchor, label_w=lw, screen~)
  let h = f.h
  self.tab.set_frame(
    @CoreFoundation.CGRect::new(f.x - origin_x, f.y - origin_y, f.w, h),
  )
  let radius = h * 0.5
  self.glass.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, f.w, h), radius)
  self.parts.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, f.w, h))
  let mid = h * 0.5
  let mut x = @core.voice_tab_pad_x
  @QuartzCore.CATransaction::without_actions(fn() {
    self.fill.set_frame(
      @CoreFoundation.CGRect::new(0.0, 0.0, f.w * state.fill(), h),
    )
    self.fill.set_corner_radius(radius)
    if state.shows_dot() || state.shows_spinner() {
      let d = @core.voice_tab_dot
      let slot = @CoreFoundation.CGRect::new(x, mid - d * 0.5, d, d)
      self.dot.as_calayer().set_frame(slot)
      self.spinner.as_calayer().set_frame(slot)
      x += d + @core.voice_tab_gap
    }
    if state.shows_bars() {
      for i, bar in self.bars {
        let bh = bar.bounds().size.height
        bar.set_frame(
          @CoreFoundation.CGRect::new(
            x +
            i.to_double() * (@core.voice_tab_bar_w + @core.voice_tab_bar_gap),
            mid - bh * 0.5,
            @core.voice_tab_bar_w,
            bh,
          ),
        )
      }
      x += @core.voice_tab_bars_w() + @core.voice_tab_gap
    }
  })
  let lsize = self.label.as_nsview().frame().size
  // A download label sits centred in its (wider) tab.
  let lx = if state is Progress(_) { (f.w - lw) * 0.5 } else { x }
  self.label
  .as_nsview()
  .set_frame(
    @CoreFoundation.CGRect::new(
      (lx - 2.0).round(),
      (mid - lsize.height * 0.5).round(),
      lsize.width,
      lsize.height,
    ),
  )
}

///|
/// Draw `state` at `anchor` inside a parent view (AppKit
/// bottom-left coordinates) with a deterministic film-clock shimmer `phase`
/// and `alpha`.
pub fn UnderlineView::update(
  self : UnderlineView,
  state : @core.Underline,
  anchor : @core.TabAnchor,
  phase~ : Double = 0.5,
  alpha~ : Double = 1.0,
) -> Unit {
  ignore(self.apply_state(state, shimmer=false))
  // The parent view stands in for the screen.
  let b = self.ink.frame()
  let screen : @core.PanelFrame = {
    x: 0.0,
    y: 0.0,
    w: b.size.width,
    h: b.size.height,
  }
  self.layout_in(anchor, screen~, origin_x=0.0, origin_y=0.0)
  @QuartzCore.CATransaction::without_actions(fn() {
    if state is (Flat | Busy(_, ..)) {
      for i, bar in self.bars {
        bar.set_opacity(@core.voice_tab_shimmer_alpha(i, phase))
      }
    }
    if self.ink.layer() is Some(layer) {
      layer.set_opacity(alpha)
    }
  })
  self.ink.set_hidden(alpha <= 0.001)
}

///|
pub fn UnderlineView::hide(self : UnderlineView) -> Unit {
  self.state = None
  @QuartzCore.CATransaction::without_actions(fn() {
    if self.ink.layer() is Some(layer) {
      layer.set_opacity(0.0)
    }
  })
  self.ink.set_hidden(true)
}

///|
pub struct PassageUnderline {
  priv timers : Timers
  /// On screen: the tab's glass blurs what is behind it.
  priv live : Bool
  priv mut win : @AppKit.NSWindow?
  priv mut view : UnderlineView?
  /// Offscreen shots only: a stand-in page drawn under the tab, and its
  /// rect in screen points.
  priv mut backdrop : (@AppKit.NSView, @core.PanelFrame)?
  priv mut state : @core.Underline?
  /// Where the tab sits.
  priv mut anchor : @core.TabAnchor
  /// The visible frame of the screen the tab is on, picked when the anchor
  /// changes so a floating tab never jumps screens mid-take.
  priv mut screen : @core.PanelFrame
  priv mut shown : Bool
  /// Bumped on every show/hide so a stale fade-out never orders out.
  priv mut gen : Int32
  priv mut theme : @ui.Theme
}

///|
pub fn PassageUnderline::new(timers : Timers, live~ : Bool) -> PassageUnderline {
  {
    timers,
    live,
    win: None,
    view: None,
    backdrop: None,
    state: None,
    anchor: Floor,
    screen: { x: 0.0, y: 0.0, w: 0.0, h: 0.0, },
    shown: false,
    gen: 0,
    theme: Light,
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
  configure_floating_window(win)
  let content = @AppKit.NSView::with_frame(rect)
  content.set_wants_layer(true)
  win.set_view(view=content)
  let view = UnderlineView::new(live=self.live)
  view.set_theme(self.theme)
  view.ink.set_frame(rect)
  content.add_subview(view.ink)
  self.win = Some(win)
  self.view = Some(view)
}

///|
/// Let the tab take clicks (a note session ends on one) or pass them through.
/// The panel never activates the app, so a click leaves focus where it was.
pub fn PassageUnderline::set_clickable(
  self : PassageUnderline,
  on : Bool,
) -> Unit {
  if self.win is Some(win) {
    win.set_ignores_mouse_events(!on)
  }
}

///|
/// Whether `win` is the tab's window.
pub fn PassageUnderline::owns(
  self : PassageUnderline,
  win : @AppKit.NSWindow?,
) -> Bool {
  match (self.win, win) {
    (Some(a), Some(b)) => a.as_object() == b.as_object()
    _ => false
  }
}

///|
/// The tab shakes once, as the notice pill used to (`@core.shake_offset`).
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
/// Draw `state` at `anchor` (under a passage's last line, in AppKit screen
/// points, or floating at the bottom of the screen under the pointer),
/// showing the overlay if it is not up yet.
pub fn PassageUnderline::set(
  self : PassageUnderline,
  state : @core.Underline,
  anchor : @core.TabAnchor,
  reduce_motion~ : Bool,
) -> Unit {
  self.ensure_window()
  guard self.view is Some(view) else { return }
  let moved = !self.shown || anchor != self.anchor
  self.state = Some(state)
  if moved {
    self.anchor = anchor
    self.screen = visible_frame_at(
      match anchor {
        Under(line) => @CoreFoundation.CGPoint::new(line.x, line.y)
        Floor => @AppKit.NSEvent::mouse_location()
      },
    )
  }
  let changed = view.apply_state(state, shimmer=!reduce_motion)
  if changed || moved {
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
    self.set(s, Under(line), reduce_motion~)
  }
}

///|
/// Put the overlay around the tab (and the staged backdrop).
fn PassageUnderline::layout(self : PassageUnderline) -> Unit {
  guard self.win is Some(win) &&
    self.view is Some(view) &&
    self.state is Some(state) else {
    return
  }
  let screen = self.screen
  let f = @core.voice_tab_frame(
    state,
    self.anchor,
    label_w=view.label_w(),
    screen~,
  )
  let mut x0 = f.x - underline_pad
  let mut y0 = f.y - underline_pad
  let mut x1 = f.x + f.w + underline_pad
  let mut y1 = f.y + f.h + underline_pad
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
  if self.backdrop is Some((bv, b)) {
    bv.set_frame(@CoreFoundation.CGRect::new(b.x - x0, b.y - y0, b.w, b.h))
  }
  view.layout_in(self.anchor, screen~, origin_x=x0, origin_y=y0)
}

///|
fn PassageUnderline::show(self : PassageUnderline) -> Unit {
  guard self.win is Some(win) && self.view is Some(view) else { return }
  self.shown = true
  self.gen += 1
  guard view.ink.layer() is Some(layer) else { return }
  layer.remove_all_animations()
  win.order_front_regardless()
  fade(layer, 0.0, 1.0, underline_fade_in_s)
}

///|
/// Fade the tab out over `s` seconds, then order the overlay out.
fn PassageUnderline::fade_out(self : PassageUnderline, s : Double) -> Unit {
  guard self.shown && self.win is Some(win) && self.view is Some(view) else {
    return
  }
  self.shown = false
  self.state = None
  view.state = None
  self.gen += 1
  let gen = self.gen
  if view.ink.layer() is Some(layer) {
    fade(layer, layer.opacity(), 0.0, s)
  }
  self.timers.after(s + 0.02, fn() { if self.gen == gen { win.order_out() } })
}

///|
pub fn PassageUnderline::hide(self : PassageUnderline) -> Unit {
  self.fade_out(underline_fade_out_s)
}

///|
/// The recording ended with nothing kept (or failed): the tab shakes, holds
/// with the dim label of `notice` (`nothing heard` for an empty take), then
/// fades; `done` runs once it is gone (not if another note has taken the tab
/// over meanwhile).
pub fn PassageUnderline::nothing_heard(
  self : PassageUnderline,
  notice : String,
  reduce_motion~ : Bool,
  done : () -> Unit,
) -> Unit {
  guard self.shown && self.view is Some(view) else { return }
  self.set(@core.underline_ended(notice), self.anchor, reduce_motion~)
  if !reduce_motion {
    if view.tab.layer() is Some(layer) {
      shake(layer)
    }
  }
  let gen = self.gen
  let fade_s = @core.nothing_heard_fade_ms / 1000.0
  self.timers.after(@core.nothing_heard_ms() / 1000.0 - fade_s, fn() {
    if self.gen == gen && self.state is Some(Ended(_)) {
      self.fade_out(fade_s)
      let faded = self.gen
      self.timers.after(fade_s, fn() { if self.gen == faded { done() } })
    }
  })
}

///|
/// Offscreen shots only: draw `view` under the tab, at `rect` in screen
/// points (y up), so the tab can be judged against text.
pub fn PassageUnderline::stage_backdrop(
  self : PassageUnderline,
  view : @AppKit.NSView,
  rect : @core.PanelFrame,
) -> Unit {
  self.ensure_window()
  guard self.win is Some(win) &&
    self.view is Some(uv) &&
    win.content_view() is Some(content) else {
    return
  }
  if self.backdrop is Some((old, _)) {
    old.remove_from_superview()
  }
  content.add_subview_positioned(
    view,
    @AppKit.NSWindowOrderingMode::below(),
    relative_to=uv.ink,
  )
  self.backdrop = Some((view, rect))
  self.layout()
}

///|
/// Recast the tab for `theme`.
pub fn PassageUnderline::set_theme(
  self : PassageUnderline,
  theme : @ui.Theme,
) -> Unit {
  self.theme = theme
  if self.view is Some(view) {
    view.set_theme(theme)
  }
}

///|
/// Opacity of the tab's sphere, if the tab is up (for smoke checks).
pub fn PassageUnderline::dot_opacity(self : PassageUnderline) -> Double? {
  guard self.shown && self.view is Some(view) else { return None }
  Some(view.dot.as_calayer().opacity())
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
  if self.view is Some(view) && view.ink.layer() is Some(layer) {
    // Captures skip running animations: show the tab at rest.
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
  if self.view is Some(view) {
    view.state = None
  }
  self.gen += 1
  if self.win is Some(w) {
    w.order_out()
  }
}
