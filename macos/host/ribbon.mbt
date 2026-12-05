///|
/// Host side of the `voice-ribbon` custom view: one continuous loudness line
/// drawn with `CAShapeLayer`s. Live, a few gentle undulations whose height
/// comes only from gated, eased speech energy (silence is a flat line) in
/// the accent; frozen, it flattens into a dim baseline and a bright dash
/// sweeps along it until transcription ends.

///|
let ribbon_max_amplitude : Double = 20.0

///|
/// Sample points along the line (about 9 per hump).
let ribbon_point_count : Int32 = 64

///|
let ribbon_pad : Double = 4.0

///|
/// Carrier drift, radians per second: the humps flow slowly leftwards.
let ribbon_drift : Double = 2.2

///|
let ribbon_frozen_stroke : String = "#5E5E5B"

///|
let ribbon_sweep_stroke : String = "#F2F2F0"

///|
let ribbon_sweep_dash : Double = 70.0

///|
let ribbon_flatten_s : Double = 0.3

///|
let ribbon_sweep_s : Double = 1.15

///|
priv struct Ribbon {
  container : @AppKit.NSView
  line : @QuartzCore.CAShapeLayer
  sweep : @QuartzCore.CAShapeLayer
  /// Raw meter levels (oldest first) as last received.
  mut raw : Array[Double]
  /// Gated levels (oldest first).
  mut history : Array[Double]
  /// Displayed amplitude per sample point, eased toward its target.
  amps : Array[Double]
  mut phase : Double
  mut frozen : Bool
  mut color : String
  mut w : Double
  mut h : Double
  /// When the history last scrolled by one sample, and the measured
  /// interval between scrolls (the meter pushes about every 66ms).
  mut last_shift_s : Double
  mut interval_s : Double
}

///|
/// Live `voice-ribbon` views of one surface; call `sync_bounds` after a
/// relayout so the line follows the view's new size.
pub struct VoiceRibbons {
  priv items : Map[Int32, Ribbon]
  priv reduce_motion : Ref[Bool]
  /// Stepped every display frame by the host (`step`); otherwise each
  /// levels update draws its final shape at once (offscreen shots, demo).
  priv driven : Bool
}

///|
fn ns_str(s : String) -> @Foundation.NSString {
  @Foundation.NSString::of(s)
}

///|
/// `#RRGGBB` as sRGB components (white on malformed input).
fn hex_rgb(hex : String) -> (Double, Double, Double) {
  let s = if hex.has_prefix("#") {
    hex.clamped_view(start=1).to_owned()
  } else {
    hex
  }
  if s.length() != 6 {
    return (1.0, 1.0, 1.0)
  }
  let digit = (c : Char) => {
    let n = c.to_int()
    if n >= '0'.to_int() && n <= '9'.to_int() {
      n - '0'.to_int()
    } else if n >= 'a'.to_int() && n <= 'f'.to_int() {
      n - 'a'.to_int() + 10
    } else if n >= 'A'.to_int() && n <= 'F'.to_int() {
      n - 'A'.to_int() + 10
    } else {
      0
    }
  }
  let chars = s.to_array()
  let byte = (i : Int32) => {
    (digit(chars[i]) * 16 + digit(chars[i + 1])).to_double() / 255.0
  }
  (byte(0), byte(2), byte(4))
}

///|
fn hex_cg_color(hex : String) -> @CoreGraphics.CGColor {
  let (r, g, b) = hex_rgb(hex)
  @AppKit.NSColor::color_with_srgb_red(r, green=g, blue=b, alpha=1.0).cg_color()
}

///|
fn cf_nsobject(value : @Objc2Runtime.CFType) -> @Foundation.NSObject? {
  @Objc2Runtime.bridge_from_cf(value)
}

///|
fn parse_levels(csv : String) -> Array[Double] {
  let out : Array[Double] = []
  for part in csv.split(",") {
    let v = @string.parse_double(part.to_owned()) catch { _ => 0.0 }
    out.push(v.max(0.0).min(1.0))
  }
  out
}

///|
/// Points of the line in the view: `amps` shaped by the carrier and the end
/// taper around the vertical centre; all on the baseline when `flat`.
/// Always `ribbon_point_count` points so live and flat paths interpolate.
fn Ribbon::points(self : Ribbon, flat : Bool) -> Array[(Double, Double)] {
  let n = ribbon_point_count
  let span = (self.w - 2.0 * ribbon_pad).max(1.0)
  let cy = self.h * 0.5
  let amp = ribbon_max_amplitude.min((self.h * 0.5 - 3.0).max(0.0))
  let pts : Array[(Double, Double)] = []
  for k in 0..<n {
    let u = k.to_double() / (n - 1).to_double()
    let off = if flat {
      0.0
    } else {
      @core.ribbon_offset(u, self.amps[k], self.phase)
    }
    pts.push((ribbon_pad + u * span, cy - off * amp))
  }
  pts
}

///|
/// A smooth line through `pts` (quadratic curves between midpoints).
fn ribbon_path(
  pts : Array[(Double, Double)],
) -> @Objc2Runtime.CFRetained[@CoreGraphics.CGMutablePath]? {
  guard @CoreGraphics.cg_path_create_mutable() is Some(retained) else {
    return None
  }
  let p = Some(retained.raw())
  let n = pts.length()
  @CoreGraphics.cg_path_move_to_point(p, None, pts[0].0, pts[0].1)
  for i in 1..<(n - 1) {
    let (cx, cy) = pts[i]
    let (nx, ny) = pts[i + 1]
    @CoreGraphics.cg_path_add_quad_curve_to_point(
      p,
      None,
      cx,
      cy,
      (cx + nx) * 0.5,
      (cy + ny) * 0.5,
    )
  }
  @CoreGraphics.cg_path_add_line_to_point(p, None, pts[n - 1].0, pts[n - 1].1)
  Some(retained)
}

///|
fn Ribbon::set_path(
  self : Ribbon,
  layer : @QuartzCore.CAShapeLayer,
  flat : Bool,
) -> Unit {
  if self.w <= 0.0 || self.h <= 0.0 {
    return
  }
  if ribbon_path(self.points(flat)) is Some(r) {
    r.with_raw(p => layer.set_path(Some(p.as_cgpath())))
  }
}

///|
fn without_actions(f : () -> Unit) -> Unit {
  @QuartzCore.CATransaction::begin()
  @QuartzCore.CATransaction::set_disable_actions(true)
  f()
  @QuartzCore.CATransaction::commit()
}

///|
fn timing_named(name : String?) -> @QuartzCore.CAMediaTimingFunction? {
  match name {
    Some(n) => Some(@QuartzCore.CAMediaTimingFunction::function_with_name(n))
    None => None
  }
}

///|
/// Gated target amplitude at sample point `k`. `frac` (0..1) is how far the
/// history has scrolled toward its next sample, so speech glides leftwards
/// between meter updates instead of stepping.
fn Ribbon::target(self : Ribbon, k : Int32, frac : Double) -> Double {
  let n = self.history.length()
  if n == 0 {
    return 0.0
  }
  let u = k.to_double() / (ribbon_point_count - 1).to_double()
  @core.history_at(self.history, u * (n - 1).to_double() + frac - 1.0)
}

///|
/// One display frame: ease every amplitude toward its target, drift the
/// carrier, redraw the line.
fn Ribbon::step(self : Ribbon, now_s : Double, dt_ms : Double) -> Unit {
  if self.frozen || self.w <= 0.0 {
    return
  }
  let frac = @core.clamp01((now_s - self.last_shift_s) / self.interval_s)
  for k in 0..<ribbon_point_count {
    self.amps[k] = @core.ease_toward(self.amps[k], self.target(k, frac), dt_ms)
  }
  self.phase += ribbon_drift * dt_ms / 1000.0
  without_actions(fn() { self.set_path(self.line, false) })
}

///|
/// Take a new levels list from the UI: gate it, and note when it scrolled.
fn Ribbon::take_levels(
  self : Ribbon,
  raw : Array[Double],
  driven : Bool,
) -> Unit {
  let old = self.raw
  if raw == old {
    return
  }
  let now = @QuartzCore.ca_current_media_time()
  let n = raw.length()
  let shifted = n == old.length() &&
    n > 1 &&
    ({
      let mut same = true
      for i in 0..<(n - 1) {
        if raw[i] != old[i + 1] {
          same = false
          break
        }
      }
      same
    })
  if shifted {
    let measured = (now - self.last_shift_s).max(0.03).min(0.15)
    self.interval_s = self.interval_s * 0.7 + measured * 0.3
  }
  self.last_shift_s = now
  self.raw = raw
  self.history = raw.map(fn(l) { @core.gate_level(l) })
  if !driven && !self.frozen {
    // No frame driver: draw the settled shape now.
    for k in 0..<ribbon_point_count {
      self.amps[k] = self.target(k, 1.0)
    }
    without_actions(fn() { self.set_path(self.line, false) })
  }
}

///|
fn Ribbon::stop(self : Ribbon) -> Unit {
  self.line.as_calayer().remove_all_animations()
  self.sweep.as_calayer().remove_all_animations()
  self.sweep.as_calayer().set_hidden(true)
}

///|
/// Start the dash travelling left to right along the baseline, forever,
/// after `delay_s`.
fn Ribbon::start_sweep(self : Ribbon, delay_s : Double) -> Unit {
  self.sweep.as_calayer().remove_all_animations()
  without_actions(fn() {
    self.set_path(self.sweep, true)
    // Model phase hides the dash before the animation begins.
    self.sweep.set_line_dash_phase(ribbon_sweep_dash)
    self.sweep.as_calayer().set_hidden(false)
  })
  let anim = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("lineDashPhase")),
  )
  anim.set_from_value(
    Some(
      @Foundation.NSNumber::number_with_double(ribbon_sweep_dash).as_nsobject(),
    ),
  )
  anim.set_to_value(
    Some(@Foundation.NSNumber::number_with_double(-self.w).as_nsobject()),
  )
  let timing = anim.as_camediatiming()
  timing.set_duration(ribbon_sweep_s)
  timing.set_repeat_count(1.0e9)
  timing.set_begin_time(@QuartzCore.ca_current_media_time() + delay_s)
  anim
  .as_caanimation()
  .set_timing_function(
    timing_named(@QuartzCore.k_ca_media_timing_function_linear()),
  )
  self.sweep
  .as_calayer()
  .add_animation(anim.as_caanimation(), for_key=ns_str("sweep"))
}

///|
/// Flatten the live line into the dim baseline, then start the sweep.
fn Ribbon::freeze(self : Ribbon, reduce_motion : Bool) -> Unit {
  let from_path = self.line.path()
  let from_color = self.line.stroke_color()
  without_actions(fn() {
    self.line.set_stroke_color(Some(hex_cg_color(ribbon_frozen_stroke)))
    self.set_path(self.line, true)
  })
  self.line.as_calayer().remove_all_animations()
  for k in 0..<ribbon_point_count {
    self.amps[k] = 0.0
  }
  if reduce_motion {
    self.sweep.as_calayer().set_hidden(true)
    return
  }
  let ease = timing_named(
    @QuartzCore.k_ca_media_timing_function_ease_in_ease_out(),
  )
  let flatten = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("path")),
  )
  flatten.set_from_value(cf_nsobject(from_path.as_cftype()))
  flatten.as_camediatiming().set_duration(ribbon_flatten_s)
  flatten.as_caanimation().set_timing_function(ease)
  self.line
  .as_calayer()
  .add_animation(flatten.as_caanimation(), for_key=ns_str("flatten"))
  let tint = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("strokeColor")),
  )
  tint.set_from_value(cf_nsobject(from_color.as_cftype()))
  tint.as_camediatiming().set_duration(ribbon_flatten_s)
  tint.as_caanimation().set_timing_function(ease)
  self.line
  .as_calayer()
  .add_animation(tint.as_caanimation(), for_key=ns_str("tint"))
  self.start_sweep(ribbon_flatten_s)
}

///|
/// Re-read the container size; rebuild layer frames and paths when it moved.
fn Ribbon::sync(self : Ribbon, reduce_motion : Bool) -> Unit {
  let b = self.container.bounds()
  let w = b.size.width
  let h = b.size.height
  if w <= 0.0 || h <= 0.0 || (w == self.w && h == self.h) {
    return
  }
  self.w = w
  self.h = h
  without_actions(fn() {
    self.line.as_calayer().set_frame(b)
    self.sweep.as_calayer().set_frame(b)
    self.set_path(self.line, self.frozen)
  })
  if self.frozen && !reduce_motion {
    self.start_sweep(0.0)
  }
}

///|
fn new_ribbon(container : @AppKit.NSView) -> Ribbon {
  container.set_wants_layer(true)
  let make = (width : Double) => {
    let l = @QuartzCore.CAShapeLayer::new()
    l.set_fill_color(None)
    l.set_line_width(width)
    if @QuartzCore.k_ca_line_cap_round() is Some(c) {
      l.set_line_cap(c)
    }
    if @QuartzCore.k_ca_line_join_round() is Some(j) {
      l.set_line_join(j)
    }
    l.as_calayer().set_contents_scale(2.0)
    l
  }
  let line = make(2.0)
  let sweep = make(2.0)
  sweep.set_stroke_color(Some(hex_cg_color(ribbon_sweep_stroke)))
  sweep.set_line_dash_pattern(
    Some(
      @Foundation.NSArrayOf::from_array([
        @Foundation.NSNumber::number_with_double(ribbon_sweep_dash),
        @Foundation.NSNumber::number_with_double(2000.0),
      ]),
    ),
  )
  sweep.as_calayer().set_hidden(true)
  if container.layer() is Some(host) {
    host.add_sublayer(line.as_calayer())
    host.add_sublayer(sweep.as_calayer())
  }
  line.set_stroke_color(Some(hex_cg_color(@ui.accent_hex)))
  {
    container,
    line,
    sweep,
    raw: [],
    history: [],
    amps: Array::make(ribbon_point_count, 0.0),
    phase: 0.0,
    frozen: false,
    color: @ui.accent_hex,
    w: 0.0,
    h: 0.0,
    last_shift_s: 0.0,
    interval_s: 0.066,
  }
}

///|
/// Register the `voice-ribbon` custom view on `surface`. With `driven`, the
/// host calls `step` every display frame so the line eases and flows;
/// without it (offscreen shots, staged demo) each update draws its settled
/// shape. `reduce_motion` is read on phase changes: when set, freezing
/// just draws the flat baseline with no path animation or sweep.
pub fn define_voice_ribbon(
  surface : @UiAppKit.AppKitSurface,
  reduce_motion~ : Ref[Bool] = { val: false, },
  driven~ : Bool = false,
) -> VoiceRibbons {
  let ops = surface.host_ops()
  let items : Map[Int32, Ribbon] = Map([])
  surface.define_view(
    "voice-ribbon",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(@UiNative.NativeKind::Custom("voice-ribbon"))
        if surface.view_of(id) is Some(container) {
          items[id] = new_ribbon(container)
        }
        id
      },
      set_prop=fn(id, prop) {
        guard items.get(id) is Some(r) else { return }
        r.sync(reduce_motion.val)
        match prop {
          CustomProp("levels", Str(csv)) =>
            r.take_levels(parse_levels(csv), driven)
          CustomProp("phase", Str(phase)) => {
            let frozen = phase == "frozen"
            if frozen && !r.frozen {
              r.frozen = true
              r.freeze(reduce_motion.val)
            } else if !frozen && r.frozen {
              r.frozen = false
              r.stop()
              without_actions(fn() {
                r.line.set_stroke_color(Some(hex_cg_color(r.color)))
                r.set_path(r.line, false)
              })
            }
          }
          CustomProp("color", Str(hex)) => {
            r.color = hex
            if !r.frozen {
              without_actions(fn() {
                r.line.set_stroke_color(Some(hex_cg_color(hex)))
              })
            }
          }
          _ => ()
        }
      },
      measure_leaf=fn(_id, aw, ah) { (aw.unwrap_or(428.0), ah.unwrap_or(64.0)) },
      destroy=fn(id) {
        if items.get(id) is Some(r) {
          items.remove(id)
          r.stop()
          r.line.as_calayer().remove_from_superlayer()
          r.sweep.as_calayer().remove_from_superlayer()
        }
      },
    ),
  )
  { items, reduce_motion, driven, }
}

///|
/// Follow relayouts: resize every ribbon's layers to its view's bounds.
pub fn VoiceRibbons::sync_bounds(self : VoiceRibbons) -> Unit {
  for _, r in self.items {
    r.sync(self.reduce_motion.val)
  }
}

///|
/// Advance every live ribbon by one display frame at time `now_s`.
pub fn VoiceRibbons::step(
  self : VoiceRibbons,
  now_s : Double,
  dt_ms : Double,
) -> Unit {
  if !self.driven {
    return
  }
  for _, r in self.items {
    r.step(now_s, dt_ms)
  }
}

///|
/// Whether any ribbon is live (drawing speech, not frozen).
pub fn VoiceRibbons::has_live(self : VoiceRibbons) -> Bool {
  for _, r in self.items {
    if !r.frozen {
      return true
    }
  }
  false
}
