///|
/// Shared aurora drawing helpers: the ember/amber/mint/teal gradient that
/// colours the recording capsule (tint, ring, glow) and the selection margin
/// rail, plus small Core Animation conveniences.

///|
/// Aurora palette: ember, amber, mint, teal, and ember again so the flowing
/// loop wraps seamlessly.
let aurora_hexes : Array[String] = [
  "#FF6A3D", "#FFB547", "#3DDC97", "#2BC3C9", "#FF6A3D",
]

///|
let aurora_flow_s : Double = 3.5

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
fn ns_num(v : Double) -> @Foundation.NSNumber {
  @Foundation.NSNumber::number_with_double(v)
}

///|
fn ns_nums(xs : Array[Double]) -> @Foundation.NSArrayOf[@Foundation.NSNumber] {
  @Foundation.NSArrayOf::from_array(xs.map(ns_num))
}

///|
/// CGColors (as an NSArray) for a list of `#RRGGBB` with one alpha.
fn cg_colors(hexes : Array[String], alpha : Double) -> @Foundation.NSArray {
  let objs : Array[@Foundation.NSObject] = []
  for hex in hexes {
    let (r, g, b) = hex_rgb(hex)
    let c = @AppKit.NSColor::color_with_srgb_red(r, green=g, blue=b, alpha~).cg_color()
    if cf_nsobject(c.as_cftype()) is Some(o) {
      objs.push(o)
    }
  }
  @Foundation.NSArray::from_objects(objs[:])
}

///|
/// Loop a gradient's `locations` so its colours travel along it forever.
fn add_flow(
  g : @QuartzCore.CAGradientLayer,
  from : Array[Double],
  to : Array[Double],
  duration_s : Double,
  key : String,
) -> Unit {
  let anim = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns_str("locations")),
  )
  anim.set_from_value(Some(ns_nums(from).as_nsarray().as_nsobject()))
  anim.set_to_value(Some(ns_nums(to).as_nsarray().as_nsobject()))
  let timing = anim.as_camediatiming()
  timing.set_duration(duration_s)
  timing.set_repeat_count(1.0e9)
  anim
  .as_caanimation()
  .set_timing_function(
    timing_named(@QuartzCore.k_ca_media_timing_function_linear()),
  )
  g.as_calayer().add_animation(anim.as_caanimation(), for_key=ns_str(key))
}

///|
let flow_from : Array[Double] = [-1.0, -0.5, 0.0, 0.5, 1.0]

///|
let flow_to : Array[Double] = [0.0, 0.5, 1.0, 1.5, 2.0]

///|
/// The aurora gradient, horizontal or vertical (ember at the bottom). With
/// `flowing`, its colours travel along it in a ~3.5s loop.
fn aurora_gradient(
  vertical~ : Bool,
  flowing~ : Bool,
) -> @QuartzCore.CAGradientLayer {
  let g = @QuartzCore.CAGradientLayer::new()
  g.set_colors(Some(cg_colors(aurora_hexes, 1.0)))
  if vertical {
    g.set_start_point(@CoreFoundation.CGPoint::new(0.5, 0.0))
    g.set_end_point(@CoreFoundation.CGPoint::new(0.5, 1.0))
  } else {
    g.set_start_point(@CoreFoundation.CGPoint::new(0.0, 0.5))
    g.set_end_point(@CoreFoundation.CGPoint::new(1.0, 0.5))
  }
  g.set_locations(Some(ns_nums([0.0, 0.25, 0.5, 0.75, 1.0])))
  g.as_calayer().set_contents_scale(2.0)
  if flowing {
    g.set_locations(Some(ns_nums(flow_from)))
    add_flow(g, flow_from, flow_to, aurora_flow_s, "flow")
  }
  g
}

///|
/// Set `layer`'s path to a rounded rect.
fn set_rounded_path(
  layer : @QuartzCore.CAShapeLayer,
  rect : @CoreFoundation.CGRect,
  radius : Double,
) -> Unit {
  let r = radius.min(rect.size.width * 0.5).min(rect.size.height * 0.5).max(0.0)
  match @CoreGraphics.cg_path_create_with_rounded_rect(rect, r, r, None) {
    Some(path) => path.with_raw(p => layer.set_path(Some(p)))
    None => ()
  }
}
