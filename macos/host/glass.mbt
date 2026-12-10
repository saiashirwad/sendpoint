///|
/// Ceramic: the materials every Sendpoint surface is drawn on, one
/// `GlassView` each (`@ui.Material` names them), in a light and a dark cast
/// (`@ui.Theme`, following the system appearance). In light, everything is
/// light: smoked glass turns to a pale frost with graphite type. In dark,
/// the ceramic is charcoal, keys and wells are cast from it, and clear glass
/// is a lighter smoke.
///
/// - Ceramic holds (the note, slips, the tally tab, settings, the notice): a
///   warm matte plate lit from the top left, a lighter raised lip round the
///   edge with a fine engraved groove inside it, a hairline warm rim and a
///   soft warm cast shadow. Opaque, so it reads the same over light and dark
///   windows and needs no system blur.
/// - Smoked glass acts (the open microphone, action pills): a thick round
///   capsule of dark warm glass, with a bright streak along its top, light
///   pooling on its floor, a darker rim, and a light hairline that keeps its
///   edge over dark windows. On screen the system glass blurs what is behind
///   it.
/// - Clear glass is the voice tab while it transcribes or downloads: the
///   same pill with nothing in it, a light frosted tint under a white sheen.
/// - Key and Well are small cast parts of the ceramic (a raised key, a
///   recessed well); Sphere is the crimson open-microphone dot.
///
/// Offscreen captures cannot render system blur, so there the smoked and
/// clear tints are denser to stand in for it.

///|
/// One sRGB colour with alpha, each channel 0 … 1.
type Rgba = (Double, Double, Double, Double)

///|
/// `#RRGGBB` (as the `@ui` inks are written) at `alpha`.
fn hex_rgba(hex : String, alpha : Double) -> Rgba {
  let digit = fn(c : Char) -> Int32 {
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
  let cs : Array[Char] = []
  for c in hex {
    if c != '#' {
      cs.push(c)
    }
  }
  guard cs.length() >= 6 else { return (0.0, 0.0, 0.0, alpha) }
  let ch = fn(i : Int32) {
    (digit(cs[i]) * 16 + digit(cs[i + 1])).to_double() / 255.0
  }
  (ch(0), ch(2), ch(4), alpha)
}

///|
/// An `@ui` ink as an `NSColor`.
fn ink_color(hex : String, alpha~ : Double = 1.0) -> @AppKit.NSColor {
  let (r, g, b, a) = hex_rgba(hex, alpha)
  @AppKit.NSColor::color_with_srgb_red(r, green=g, blue=b, alpha=a)
}

///|
fn cg_rgba(c : Rgba) -> @CoreGraphics.CGColor {
  let (r, g, b, a) = c
  @AppKit.NSColor::color_with_srgb_red(r, green=g, blue=b, alpha=a).cg_color()
}

///|
/// The light theme's warm shadow, as `Rgba` at `alpha`.
fn shade(alpha : Double) -> Rgba {
  hex_rgba(@ui.Theme::Light.inks().shade, alpha)
}

///|
/// The dark theme's shadow and grooves.
fn black(alpha : Double) -> Rgba {
  (0.0, 0.0, 0.0, alpha)
}

///|
/// The theme's shadow, as `Rgba` at `alpha`.
fn theme_shade(theme : @ui.Theme, alpha : Double) -> Rgba {
  hex_rgba(theme.inks().shade, alpha)
}

///|
fn white(alpha : Double) -> Rgba {
  (1.0, 1.0, 1.0, alpha)
}

///|
/// How one material is drawn. Gradients run top to bottom.
priv struct Finish {
  fill : FixedArray[Rgba]
  fill_stops : FixedArray[Double]
  /// Light over the fill (empty: none).
  sheen : FixedArray[Rgba]
  sheen_stops : FixedArray[Double]
  /// Glass only: the bright streak lying along the top of the pill, and the
  /// light pooling along its bottom, as white alphas (0: none). They are what
  /// make the pill read as a thick round capsule rather than a flat tint.
  shine : Double
  pool : Double
  /// Band just inside the edge: the ceramic's raised lip, the smoke's
  /// darker rim.
  band_w : Double
  band : Rgba
  /// Engraved groove inside the band (ceramic).
  groove : Rgba
  /// Bright line along the top inside edge (light from above).
  edge_light : Double
  /// Bright line just under the groove at the top (the groove's far wall).
  glint : Double
  rim_w : Double
  rim : Rgba
  /// Rim while lit (a slip being edited, a shortcut being recorded).
  rim_lit : Rgba
  /// Cast shadow: colour (alpha unused), opacity, blur radius, y offset.
  shadow : Rgba
  shadow_opacity : Double
  shadow_radius : Double
  shadow_y : Double
  /// How far the shadow's caster is pulled in from the surface's edge, so
  /// the shadow gathers beneath a pill instead of ringing it.
  shadow_inset : Double
  /// The system blur sits under it on screen.
  system : Bool
  /// Tint alpha offscreen, where no blur is captured to hold back what is
  /// behind (translucent materials only; the fill's own alpha on screen).
  offscreen_alpha : Double
}

///|
let ceramic_finish : Finish = {
  fill: [
    hex_rgba("#FCFAF6", 1.0),
    hex_rgba("#F3F0E9", 1.0),
    hex_rgba("#ECE8DF", 1.0),
  ],
  fill_stops: [0.0, 0.46, 1.0],
  sheen: [],
  sheen_stops: [],
  shine: 0.0,
  pool: 0.0,
  band_w: 3.5,
  band: hex_rgba("#F8F6F0", 1.0),
  groove: shade(0.2),
  edge_light: 1.0,
  glint: 0.9,
  rim_w: 0.5,
  rim: shade(0.24),
  rim_lit: shade(0.5),
  shadow: shade(1.0),
  shadow_opacity: 0.34,
  shadow_radius: 8.0,
  shadow_y: -5.0,
  shadow_inset: 0.0,
  system: false,
  offscreen_alpha: 1.0,
}

///|
/// Smoked glass tint: dark and warm.
let smoke_tint : Rgba = (52.0 / 255.0, 47.0 / 255.0, 44.0 / 255.0, 0.66)

///|
let smoke_finish : Finish = {
  fill: [smoke_tint, smoke_tint],
  fill_stops: [0.0, 1.0],
  sheen: [white(0.14), white(0.03), white(0.0), white(0.1)],
  sheen_stops: [0.0, 0.38, 0.56, 1.0],
  shine: 0.6,
  pool: 0.22,
  band_w: 2.0,
  band: (16.0 / 255.0, 12.0 / 255.0, 10.0 / 255.0, 0.32),
  groove: white(0.0),
  edge_light: 0.44,
  glint: 0.0,
  rim_w: 0.5,
  // A light hairline, so the pill keeps its edge over dark windows.
  rim: white(0.3),
  rim_lit: white(0.6),
  shadow: shade(1.0),
  shadow_opacity: 0.45,
  shadow_radius: 5.0,
  shadow_y: -4.0,
  shadow_inset: 4.0,
  system: true,
  offscreen_alpha: 0.93,
}

///|
/// Clear glass tint: a light frosted warm grey.
let clear_tint : Rgba = (196.0 / 255.0, 190.0 / 255.0, 180.0 / 255.0, 0.55)

///|
let clear_finish : Finish = {
  fill: [clear_tint, clear_tint],
  fill_stops: [0.0, 1.0],
  sheen: [white(0.5), white(0.15), white(0.4)],
  sheen_stops: [0.0, 0.44, 1.0],
  shine: 0.9,
  pool: 0.4,
  band_w: 2.0,
  band: shade(0.1),
  groove: white(0.0),
  edge_light: 1.0,
  glint: 0.0,
  rim_w: 0.5,
  rim: shade(0.36),
  rim_lit: shade(0.6),
  shadow: shade(1.0),
  shadow_opacity: 0.36,
  shadow_radius: 5.0,
  shadow_y: -4.0,
  shadow_inset: 4.0,
  system: true,
  offscreen_alpha: 0.94,
}

///|
/// Raised key face; its 1 pt top light and darker bottom edge are set per
/// height (see `GlassView::fit_sheen`).
let key_finish : Finish = {
  fill: [hex_rgba("#FEFDFA", 1.0), hex_rgba("#EBE7DE", 1.0)],
  fill_stops: [0.0, 1.0],
  sheen: [],
  sheen_stops: [],
  shine: 0.0,
  pool: 0.0,
  band_w: 0.0,
  band: white(0.0),
  groove: white(0.0),
  edge_light: 0.0,
  glint: 0.0,
  rim_w: 0.5,
  rim: shade(0.28),
  rim_lit: hex_rgba(@ui.Theme::Light.inks().primary, 0.55),
  shadow: shade(1.0),
  shadow_opacity: 0.3,
  shadow_radius: 1.2,
  shadow_y: -1.2,
  shadow_inset: 0.0,
  system: false,
  offscreen_alpha: 1.0,
}

///|
/// Recessed well; its inner top shadow is set per height, and its "shadow"
/// is the light ledge below it.
let well_finish : Finish = {
  fill: [hex_rgba("#E5E0D6", 1.0), hex_rgba("#E5E0D6", 1.0)],
  fill_stops: [0.0, 1.0],
  sheen: [],
  sheen_stops: [],
  shine: 0.0,
  pool: 0.0,
  band_w: 0.0,
  band: white(0.0),
  groove: white(0.0),
  edge_light: 0.0,
  glint: 0.0,
  rim_w: 0.5,
  rim: shade(0.16),
  rim_lit: hex_rgba(@ui.Theme::Light.inks().primary, 0.5),
  shadow: white(1.0),
  shadow_opacity: 0.9,
  shadow_radius: 0.0,
  shadow_y: -1.0,
  shadow_inset: 0.0,
  system: false,
  offscreen_alpha: 1.0,
}

///|
/// The crimson sphere, centre outwards from a highlight up and to the left.
let sphere_colors : FixedArray[Rgba] = [
  hex_rgba("#FFA3B3", 1.0),
  hex_rgba("#F23659", 1.0),
  hex_rgba("#D81642", 1.0),
  hex_rgba("#A30D2F", 1.0),
]

///|
let sphere_stops : FixedArray[Double] = [0.0, 0.3, 0.66, 1.0]

///|
let sphere_rim : Rgba = (120.0 / 255.0, 0.0, 28.0 / 255.0, 0.5)

///|
let sphere_finish : Finish = {
  fill: sphere_colors,
  fill_stops: sphere_stops,
  sheen: [],
  sheen_stops: [],
  shine: 0.0,
  pool: 0.0,
  band_w: 0.0,
  band: white(0.0),
  groove: white(0.0),
  edge_light: 0.0,
  glint: 0.0,
  rim_w: 0.5,
  rim: sphere_rim,
  rim_lit: sphere_rim,
  shadow: (110.0 / 255.0, 0.0, 24.0 / 255.0, 1.0),
  shadow_opacity: 0.45,
  shadow_radius: 1.5,
  shadow_y: -1.0,
  shadow_inset: 0.0,
  system: false,
  offscreen_alpha: 1.0,
}

///|
/// Light theme's acting glass: a pale warm frost under a white sheen, so the
/// open microphone and action pills stay light with graphite type.
let frost_tint : Rgba = (250.0 / 255.0, 248.0 / 255.0, 243.0 / 255.0, 0.74)

///|
let frost_finish : Finish = {
  fill: [frost_tint, frost_tint],
  fill_stops: [0.0, 1.0],
  sheen: [white(0.6), white(0.12), white(0.0), white(0.3)],
  sheen_stops: [0.0, 0.4, 0.6, 1.0],
  shine: 0.95,
  pool: 0.35,
  band_w: 2.0,
  band: shade(0.06),
  groove: white(0.0),
  edge_light: 1.0,
  glint: 0.0,
  rim_w: 0.5,
  rim: shade(0.3),
  rim_lit: shade(0.55),
  shadow: shade(1.0),
  shadow_opacity: 0.34,
  shadow_radius: 5.0,
  shadow_y: -4.0,
  shadow_inset: 4.0,
  system: true,
  offscreen_alpha: 0.96,
}

///|
/// Dark ceramic: a charcoal plate lit from the top left, a slightly lighter
/// raised lip, a black engraved groove and a faint light along the top.
let dark_ceramic_finish : Finish = {
  fill: [
    hex_rgba("#3A3734", 1.0),
    hex_rgba("#312F2C", 1.0),
    hex_rgba("#2A2826", 1.0),
  ],
  fill_stops: [0.0, 0.46, 1.0],
  sheen: [],
  sheen_stops: [],
  shine: 0.0,
  pool: 0.0,
  band_w: 3.5,
  band: hex_rgba("#3F3C38", 1.0),
  groove: black(0.42),
  edge_light: 0.16,
  glint: 0.07,
  rim_w: 0.5,
  rim: black(0.6),
  rim_lit: white(0.45),
  shadow: black(1.0),
  shadow_opacity: 0.5,
  shadow_radius: 9.0,
  shadow_y: -5.0,
  shadow_inset: 0.0,
  system: false,
  offscreen_alpha: 1.0,
}

///|
/// Dark theme's clear glass: a lighter smoke, still dark, with bone type.
let dark_clear_tint : Rgba = (88.0 / 255.0, 83.0 / 255.0, 78.0 / 255.0, 0.62)

///|
let dark_clear_finish : Finish = {
  ..smoke_finish,
  fill: [dark_clear_tint, dark_clear_tint],
  sheen: [white(0.18), white(0.05), white(0.0), white(0.12)],
  rim: white(0.24),
}

///|
/// Dark raised key: cast from the charcoal, lit along its top.
let dark_key_finish : Finish = {
  ..key_finish,
  fill: [hex_rgba("#4A4743", 1.0), hex_rgba("#3C3A36", 1.0)],
  rim: black(0.6),
  rim_lit: white(0.5),
  shadow: black(1.0),
  shadow_opacity: 0.55,
}

///|
/// Dark recessed well; its ledge below catches a faint light.
let dark_well_finish : Finish = {
  ..well_finish,
  fill: [hex_rgba("#242220", 1.0), hex_rgba("#242220", 1.0)],
  rim: black(0.5),
  rim_lit: white(0.45),
  shadow: white(1.0),
  shadow_opacity: 0.08,
}

///|
fn finish_of(m : @ui.Material, theme : @ui.Theme) -> Finish {
  match (theme, m) {
    (_, Sphere) => sphere_finish
    (Light, Ceramic) => ceramic_finish
    (Light, Smoke) => frost_finish
    (Light, Clear) => clear_finish
    (Light, Key) => key_finish
    (Light, Well) => well_finish
    (Dark, Ceramic) => dark_ceramic_finish
    (Dark, Smoke) => smoke_finish
    (Dark, Clear) => dark_clear_finish
    (Dark, Key) => dark_key_finish
    (Dark, Well) => dark_well_finish
  }
}

///|
/// The ceramic plate's gradient, top to bottom (the tally tab is cast from
/// it, flared into the screen edge).
fn ceramic_plate(theme : @ui.Theme) -> (FixedArray[Rgba], FixedArray[Double]) {
  let f = finish_of(Ceramic, theme)
  (f.fill, f.fill_stops)
}

///|
/// Paint `layer` as the crimson sphere `d` across: a radial gradient lit from
/// the top left, with a dark crimson rim.
fn style_sphere(layer : @QuartzCore.CAGradientLayer, d : Double) -> Unit {
  layer.set_type(@QuartzCore.k_ca_gradient_layer_radial().unwrap_or("radial"))
  layer.set_colors_rgba(sphere_colors[:])
  layer.set_location_stops(sphere_stops[:])
  // Layer space is y-up: the highlight sits 36% in, 30% down.
  layer.set_start_point(@CoreFoundation.CGPoint::new(0.36, 0.7))
  layer.set_end_point(@CoreFoundation.CGPoint::new(1.31, -0.25))
  let l = layer.as_calayer()
  l.set_corner_radius(d * 0.5)
  l.set_masks_to_bounds(true)
  l.set_border_width(0.5)
  l.set_border_color(Some(cg_rgba(sphere_rim)))
}

///|
/// A ring that shows only along the top (a mask fades it out downwards):
/// light falling on an inner edge from above.
priv struct TopRing {
  ring : @QuartzCore.CALayer
  mask : @QuartzCore.CAGradientLayer
}

///|
fn TopRing::new() -> TopRing {
  let ring = @QuartzCore.CALayer::new()
  let mask = @QuartzCore.CAGradientLayer::new()
  mask.set_colors_rgba([(0.0, 0.0, 0.0, 1.0), (0.0, 0.0, 0.0, 0.0)][:])
  mask.set_start_point(@CoreFoundation.CGPoint::new(0.5, 1.0))
  mask.set_end_point(@CoreFoundation.CGPoint::new(0.5, 0.0))
  ring.set_mask(Some(mask.as_calayer()))
  { ring, mask, }
}

///|
/// Place the ring `inset` in from `w` x `h` (corner `radius`), `width` wide,
/// `alpha` white, dropped `drop` points; it fades out within ~9 pt.
fn TopRing::place(
  self : TopRing,
  w : Double,
  h : Double,
  radius : Double,
  inset~ : Double,
  width~ : Double,
  alpha~ : Double,
  drop~ : Double,
) -> Unit {
  let iw = (w - 2.0 * inset).max(0.0)
  let ih = (h - 2.0 * inset).max(0.0)
  self.ring.set_hidden(alpha <= 0.0 || ih <= 0.0)
  self.ring.set_frame(@CoreFoundation.CGRect::new(inset, inset - drop, iw, ih))
  self.ring.set_corner_radius((radius - inset).max(0.0))
  self.ring.set_border_width(width)
  self.ring.set_border_color(Some(cg_rgba(white(alpha))))
  self.mask
  .as_calayer()
  .set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, iw, ih))
  let fade = if ih > 0.0 { (9.0 / ih).min(0.6) } else { 0.5 }
  self.mask.set_location_stops([0.0, fade][:])
}

///|
pub struct GlassView {
  priv root : @AppKit.NSView
  priv glass : @AppKit.NSGlassEffectView?
  priv blur : @AppKit.NSView?
  priv live : Bool
  priv fill : @QuartzCore.CAGradientLayer
  priv sheen : @QuartzCore.CAGradientLayer
  priv shine : @QuartzCore.CAGradientLayer
  priv pool : @QuartzCore.CAGradientLayer
  priv band : @QuartzCore.CALayer
  priv groove : @QuartzCore.CALayer
  priv glint : TopRing
  priv edge : TopRing
  priv rim : @QuartzCore.CALayer
  priv mut material : @ui.Material
  priv mut theme : @ui.Theme
  priv mut lit : Bool
  priv mut opacity : Double
  priv mut shadow_on : Bool
  priv mut w : Double
  priv mut h : Double
  priv mut radius : Double
}

///|
fn continuous_corners(layer : @QuartzCore.CALayer) -> Unit {
  layer.set_corner_curve(
    @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
  )
}

///|
/// Continuous corners, except on a full pill: there a continuous curve has
/// no room and Core Animation draws a stray hairline across each end, so the
/// ends are true half circles.
fn fit_corner_curve(
  layer : @QuartzCore.CALayer,
  w : Double,
  h : Double,
  radius : Double,
) -> Unit {
  if radius * 2.0 >= w.min(h) - 0.5 {
    layer.set_corner_curve(
      @QuartzCore.k_ca_corner_curve_circular().unwrap_or("circular"),
    )
  } else {
    continuous_corners(layer)
  }
}

///|
/// The system glass behind smoked and clear glass, when the OS has it.
fn make_system_glass(
  rect : @CoreFoundation.CGRect,
) -> @AppKit.NSGlassEffectView? {
  guard @AppKit.NSGlassEffectView::alloc_available() &&
    @AppKit.NSGlassEffectView::init_with_frame_available() &&
    @AppKit.NSGlassEffectView::set_style_available() else {
    return None
  }
  Some(
    {
      let g = @AppKit.NSGlassEffectView::alloc().init_with_frame(rect)
      g.set_style(@AppKit.NSGlassEffectViewStyle::regular())
      g
    },
  ) catch {
    _ => None
  }
}

///|
/// A surface of `material`. `live` adds the system blur under smoked and
/// clear glass (on screen only); offscreen it is tint, sheen and rim, which
/// captures can draw. The root never takes clicks: whatever sits on the
/// surface handles them.
pub fn GlassView::new(
  live~ : Bool,
  material~ : @ui.Material = Ceramic,
  theme~ : @ui.Theme = Light,
) -> GlassView {
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, 28.0, 28.0)
  let root = make_passthrough_view(rect)
  let mut glass = None
  let mut blur = None
  if live {
    match make_system_glass(rect) {
      Some(g) => {
        let v = g.as_nsview()
        v.set_autoresizing_mask(
          @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
          @AppKit.NSAutoresizingMaskOptions::view_height_sizable(),
        )
        root.add_subview(v)
        glass = Some(g)
      }
      None => {
        let v = @AppKit.make_visual_effect_view(
          rect,
          material=@AppKit.NSVisualEffectMaterial::hud_window(),
          blending_mode=@AppKit.NSVisualEffectBlendingMode::behind_window(),
          passthrough_hit_test=true,
        )
        v.set_autoresizing_mask(
          @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
          @AppKit.NSAutoresizingMaskOptions::view_height_sizable(),
        )
        if v.layer() is Some(l) {
          l.set_masks_to_bounds(true)
          continuous_corners(l)
        }
        root.add_subview(v)
        blur = Some(v)
      }
    }
  }
  // The material's own layers live in a view above the system glass. As
  // sublayers of `root` they sat beside the glass view's layer, and on
  // screen the system glass covered them: only its tint showed.
  let paint = make_passthrough_view(rect)
  paint.set_autoresizing_mask(
    @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
    @AppKit.NSAutoresizingMaskOptions::view_height_sizable(),
  )
  root.add_subview(paint)
  let fill = @QuartzCore.CAGradientLayer::new()
  let sheen = @QuartzCore.CAGradientLayer::new()
  let shine = @QuartzCore.CAGradientLayer::new()
  let pool = @QuartzCore.CAGradientLayer::new()
  for g in [fill, sheen, shine, pool] {
    g.as_calayer().set_masks_to_bounds(true)
    // Layer space is y-up on macOS: start at the top edge.
    g.set_start_point(@CoreFoundation.CGPoint::new(0.5, 1.0))
    g.set_end_point(@CoreFoundation.CGPoint::new(0.5, 0.0))
  }
  let band = @QuartzCore.CALayer::new()
  let groove = @QuartzCore.CALayer::new()
  let glint = TopRing::new()
  let edge = TopRing::new()
  let rim = @QuartzCore.CALayer::new()
  for
    l in [
      fill.as_calayer(),
      sheen.as_calayer(),
      shine.as_calayer(),
      pool.as_calayer(),
      band,
      groove,
      glint.ring,
      edge.ring,
      rim,
    ] {
    continuous_corners(l)
    l.set_contents_scale(2.0)
    if paint.layer() is Some(host) {
      host.add_sublayer(l)
    }
  }
  let view = {
    root,
    glass,
    blur,
    live,
    fill,
    sheen,
    shine,
    pool,
    band,
    groove,
    glint,
    edge,
    rim,
    material,
    theme,
    lit: false,
    opacity: 1.0,
    shadow_on: false,
    w: 28.0,
    h: 28.0,
    radius: 14.0,
  }
  view.apply_material()
  view
}

///|
pub fn GlassView::view(self : GlassView) -> @AppKit.NSView {
  self.root
}

///|
/// Switch to `material` (the card turning from the smoked capsule into the
/// ceramic note, the voice tab clearing when the microphone closes).
pub fn GlassView::set_material(self : GlassView, m : @ui.Material) -> Unit {
  if self.material != m {
    self.material = m
    self.apply_material()
  }
}

///|
/// Recast the surface for `theme` (the system appearance changed).
pub fn GlassView::set_theme(self : GlassView, theme : @ui.Theme) -> Unit {
  if self.theme != theme {
    self.theme = theme
    self.apply_material()
  }
}

///|
fn GlassView::apply_material(self : GlassView) -> Unit {
  let f = finish_of(self.material, self.theme)
  let dark = self.theme is Dark
  // System glass and its edge highlights follow this appearance.
  self.root
  .as_nsappearancecustomization()
  .set_appearance(
    @AppKit.NSAppearance::appearance_named(
      if dark {
        "NSAppearanceNameDarkAqua"
      } else {
        "NSAppearanceNameAqua"
      },
    ),
  )
  if self.glass is Some(g) {
    g.as_nsview().set_hidden(!f.system)
    if @AppKit.NSGlassEffectView::set_tint_color_available() {
      let (r, gr, b, _) = f.fill[0]
      g.set_tint_color(
        Some(
          @AppKit.NSColor::color_with_srgb_red(
            r,
            green=gr,
            blue=b,
            alpha=if dark { 0.6 } else { 0.35 },
          ),
        ),
      ) catch {
        _ => ()
      }
    }
  }
  if self.blur is Some(v) {
    v.set_hidden(!f.system)
  }
  @QuartzCore.CATransaction::without_actions(fn() {
    // Offscreen there is no blur to hold text back: the tint is denser.
    let fill_colors = f.fill.map(fn(c) {
      (c.0, c.1, c.2, if self.live { c.3 } else { c.3.max(f.offscreen_alpha) })
    })
    if self.material is Sphere {
      style_sphere(self.fill, self.w.min(self.h))
    } else {
      self.fill.set_type(
        @QuartzCore.k_ca_gradient_layer_axial().unwrap_or("axial"),
      )
      self.fill.set_colors_rgba(fill_colors[:])
      self.fill.set_location_stops(f.fill_stops[:])
      self.fill.set_start_point(@CoreFoundation.CGPoint::new(0.5, 1.0))
      self.fill.set_end_point(@CoreFoundation.CGPoint::new(0.5, 0.0))
      self.fill.as_calayer().set_border_width(0.0)
    }
    self.fill
    .as_calayer()
    .set_opacity(if f.system { self.opacity } else { 1.0 })
    self.band.set_border_color(Some(cg_rgba(f.band)))
    self.groove.set_border_color(Some(cg_rgba(f.groove)))
    self.groove.set_hidden(f.groove.3 <= 0.0)
    self.band.set_hidden(f.band_w <= 0.0)
    let (sr, sg, sb, _) = f.shadow
    if self.root.layer() is Some(layer) {
      layer.set_shadow(
        r=sr,
        g=sg,
        b=sb,
        a=1.0,
        opacity=if self.shadow_on { f.shadow_opacity } else { 0.0 },
        offset_x=0.0,
        offset_y=f.shadow_y,
        radius=f.shadow_radius,
      )
    }
  })
  self.apply_rim()
  self.layout()
}

///|
fn GlassView::apply_rim(self : GlassView) -> Unit {
  let f = finish_of(self.material, self.theme)
  @QuartzCore.CATransaction::without_actions(fn() {
    self.rim.set_border_width(if self.lit { f.rim_w.max(1.0) } else { f.rim_w })
    self.rim.set_border_color(
      Some(cg_rgba(if self.lit { f.rim_lit } else { f.rim })),
    )
  })
}

///|
/// Light that depends on the height in points: a key's 1 pt top light and
/// 1.5 pt darker bottom edge, a well's 3 pt inner shadow under its top.
fn GlassView::fit_sheen(self : GlassView) -> Unit {
  let f = finish_of(self.material, self.theme)
  let h = self.h.max(1.0)
  let (colors, stops) : (Array[Rgba], Array[Double]) = match self.material {
    Key => {
      let top = (1.0 / h).min(0.5)
      let bottom = 1.0 - (1.5 / h).min(0.5)
      (
        if self.theme is Dark {
          [white(0.22), white(0.0), black(0.0), black(0.3), black(0.3)]
        } else {
          [white(0.95), white(0.0), shade(0.0), shade(0.14), shade(0.14)]
        },
        [0.0, top, bottom, bottom + 0.0001, 1.0],
      )
    }
    Well => {
      let s = theme_shade(
        self.theme,
        if self.theme is Dark {
          0.6
        } else {
          0.24
        },
      )
      ([s, (s.0, s.1, s.2, 0.0)], [0.0, (3.0 / h).min(0.6)])
    }
    _ =>
      (Array::from_fixed_array(f.sheen), Array::from_fixed_array(f.sheen_stops))
  }
  @QuartzCore.CATransaction::without_actions(fn() {
    self.sheen.as_calayer().set_hidden(colors.is_empty())
    if !colors.is_empty() {
      self.sheen.set_colors_rgba(colors[:])
      self.sheen.set_location_stops(stops[:])
    }
  })
}

///|
/// The glass's streak and pool for the current size: two soft capsules
/// inside the pill, the streak under its top edge and the pool on its floor,
/// each pulled in from the ends so it follows the pill's curve.
fn GlassView::fit_gloss(self : GlassView, f : Finish) -> Unit {
  let (w, h) = (self.w, self.h)
  let edge = (h * 0.09).max(1.5)
  let side = (h * 0.24).max(3.0)
  let place = fn(
    layer : @QuartzCore.CAGradientLayer,
    alpha : Double,
    side : Double,
    y : Double,
    height : Double,
    colors : Array[Rgba],
    stops : Array[Double],
  ) {
    let l = layer.as_calayer()
    let lw = w - 2.0 * side
    l.set_hidden(alpha <= 0.0 || lw <= height)
    l.set_frame(@CoreFoundation.CGRect::new(side, y, lw, height))
    l.set_corner_radius(height * 0.5)
    fit_corner_curve(l, lw, height, height * 0.5)
    layer.set_colors_rgba(colors[:])
    layer.set_location_stops(stops[:])
  }
  // Layer space is y-up: the streak hangs from the top edge.
  let streak_h = h * 0.4
  place(
    self.shine,
    f.shine,
    side,
    h - edge - streak_h,
    streak_h,
    [white(f.shine), white(f.shine * 0.2), white(0.0)],
    [0.0, 0.55, 1.0],
  )
  place(
    self.pool,
    f.pool,
    side * 1.4,
    edge,
    h * 0.22,
    [white(0.0), white(f.pool)],
    [0.0, 1.0],
  )
}

///|
/// Lay every layer out for the current size, radius and material.
fn GlassView::layout(self : GlassView) -> Unit {
  let f = finish_of(self.material, self.theme)
  let (w, h, radius) = (self.w, self.h, self.radius)
  let bounds = @CoreFoundation.CGRect::new(0.0, 0.0, w, h)
  @QuartzCore.CATransaction::without_actions(fn() {
    for l in [self.fill.as_calayer(), self.sheen.as_calayer(), self.rim] {
      l.set_frame(bounds)
      l.set_corner_radius(radius)
    }
    if self.material is Sphere {
      style_sphere(self.fill, w.min(h))
    }
    self.band.set_frame(bounds)
    self.band.set_corner_radius(radius)
    self.band.set_border_width(f.band_w)
    let gi = f.band_w
    self.groove.set_frame(
      @CoreFoundation.CGRect::new(
        gi,
        gi,
        (w - 2.0 * gi).max(0.0),
        (h - 2.0 * gi).max(0.0),
      ),
    )
    self.groove.set_corner_radius((radius - gi).max(0.0))
    self.groove.set_border_width(0.6)
    self.edge.place(
      w,
      h,
      radius,
      inset=f.rim_w,
      width=1.0,
      alpha=f.edge_light,
      drop=0.0,
    )
    self.glint.place(
      w,
      h,
      radius,
      inset=gi + 0.6,
      width=1.2,
      alpha=f.glint,
      drop=0.0,
    )
    for
      l in [
        self.fill.as_calayer(),
        self.sheen.as_calayer(),
        self.band,
        self.groove,
        self.glint.ring,
        self.edge.ring,
        self.rim,
      ] {
      fit_corner_curve(l, w, h, radius)
    }
    self.fit_gloss(f)
    if self.blur is Some(b) && b.layer() is Some(l) {
      l.set_corner_radius(radius)
      fit_corner_curve(l, w, h, radius)
    }
  })
  self.fit_sheen()
  if self.glass is Some(g) &&
    @AppKit.NSGlassEffectView::set_corner_radius_available() {
    g.set_corner_radius(radius) catch {
      _ => ()
    }
  }
  self.fit_shadow(w, h, radius)
}

///|
/// Place the surface at `rect` (in its superview) with corner `radius`.
pub fn GlassView::set_frame(
  self : GlassView,
  rect : @CoreFoundation.CGRect,
  radius : Double,
) -> Unit {
  @QuartzCore.CATransaction::without_actions(fn() { self.root.set_frame(rect) })
  let (w, h) = (rect.size.width, rect.size.height)
  if w == self.w && h == self.h && radius == self.radius {
    return
  }
  self.w = w
  self.h = h
  self.radius = radius
  self.layout()
}

///|
/// Scale the translucent tint of smoked and clear glass by `opacity` (the
/// config's `opacity`, 0 … 1). Ceramic is opaque by design and ignores it.
pub fn GlassView::set_opacity(self : GlassView, opacity : Double) -> Unit {
  self.opacity = opacity.max(0.0).min(1.0)
  let f = finish_of(self.material, self.theme)
  @QuartzCore.CATransaction::without_actions(fn() {
    self.fill
    .as_calayer()
    .set_opacity(if f.system { self.opacity } else { 1.0 })
  })
}

///|
/// Cast the material's shadow under the surface, following its shape.
pub fn GlassView::set_shadow(self : GlassView, on : Bool) -> Unit {
  if self.shadow_on != on {
    self.shadow_on = on
    self.apply_material()
  }
}

///|
/// Keep the shadow on the surface's rounded shape (`w` x `h`, corner
/// `radius`) so Core Animation never has to render the shape offscreen.
fn GlassView::fit_shadow(
  self : GlassView,
  w : Double,
  h : Double,
  radius : Double,
) -> Unit {
  guard self.root.layer() is Some(layer) && layer.shadow_opacity() > 0.0 else {
    return
  }
  let inset = finish_of(self.material, self.theme).shadow_inset
    .min(w * 0.25)
    .min(h * 0.25)
  let (cw, ch) = (w - 2.0 * inset, h - 2.0 * inset)
  let r = (radius - inset).max(0.0).min(cw * 0.5).min(ch * 0.5)
  match
    @CoreGraphics.cg_path_create_with_rounded_rect(
      @CoreFoundation.CGRect::new(inset, inset, cw, ch),
      r,
      r,
      None,
    ) {
    Some(path) => path.with_raw(p => layer.set_shadow_path(Some(p)))
    None => ()
  }
}

///|
/// Mark the surface active (a slip being edited, a recording shortcut).
pub fn GlassView::set_lit(self : GlassView, lit : Bool) -> Unit {
  if self.lit != lit {
    self.lit = lit
    self.apply_rim()
  }
}

///|
/// Register the `glass` custom view on `surface`, so UiNative trees (the
/// slips, keys and wells, staged cards) sit on the same materials as the
/// floating card. Props: `material` (an `@ui.Material` name), `radius`,
/// `lit`, `shadow` (the floating cast shadow; keys, wells and the sphere
/// always cast their small one).
pub fn register_glass_view(
  surface : @UiAppKit.AppKitSurface,
  live~ : Bool,
) -> Unit {
  let ops = surface.host_ops()
  let glasses : Map[Int32, (GlassView, Ref[Double], Ref[Bool])] = Map([])
  let fit_shadow = fn(g : GlassView, cast : Bool) {
    g.set_shadow(cast || g.material is (Key | Well | Sphere))
  }
  surface.define_view(
    "glass",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(@UiNative.NativeKind::Custom("glass"))
        if surface.view_of(id) is Some(v) {
          // A custom node is an interactive view that keeps every mouse-down
          // it is hit with. Glass only paints: let the click reach the
          // pressable it sits on (a keycap, a model segment).
          ignore(v.set_hit_test_passthrough(true))
          let g = GlassView::new(live~)
          v.add_subview(g.view())
          glasses[id] = (g, { val: 0.0, }, { val: false, })
        }
        id
      },
      set_prop=fn(id, prop) {
        guard glasses.get(id) is Some((g, radius, cast)) else { return }
        match prop {
          CustomProp("material", Str(name)) => {
            g.set_material(@ui.Material::from_name(name))
            fit_shadow(g, cast.val)
          }
          CustomProp("radius", Num(r)) => radius.val = r
          CustomProp("lit", Bool(b)) => g.set_lit(b)
          CustomProp("theme", Str(name)) =>
            g.set_theme(@ui.Theme::from_name(name))
          CustomProp("shadow", Bool(b)) => {
            cast.val = b
            fit_shadow(g, b)
          }
          _ => ()
        }
      },
      set_frame=fn(id, _x, _y, w, h) {
        guard glasses.get(id) is Some((g, radius, _)) else { return }
        g.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, w, h), radius.val)
      },
      destroy=fn(id) {
        if glasses.get(id) is Some((g, _, _)) {
          g.view().remove_from_superview()
          glasses.remove(id)
        }
      },
    ),
  )
}
