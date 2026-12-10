///|
/// Liquid glass: the one material every Sendpoint surface is drawn on (the
/// note, the voice tab, capsules, the notice, settings, the tally tab and
/// the slips). On screen it is the system glass (`NSGlassEffectView` on
/// macOS 26+, a behind-window HUD blur before that) under a dark tint, a
/// top-lit sheen and a hairline rim. It always uses the dark appearance and a
/// dark tint, so it looks the same over light and dark pages. Offscreen
/// captures cannot render system blur, so there the tint is denser to stand
/// in for it.

///|
/// Dark tint over the system glass. Heavy enough that a white page behind
/// the glass still reads as dark glass, as it does over a dark page.
let glass_tint_live : Double = 0.62

///|
/// Offscreen: no blur is captured, so the tint alone has to hold text back.
let glass_tint_offscreen : Double = 0.84

///|
/// Sheen, top to bottom: bright lip, clear middle, a faint lift at the base.
let glass_sheen : FixedArray[(Double, Double, Double, Double)] = [
  (1.0, 1.0, 1.0, 0.16),
  (1.0, 1.0, 1.0, 0.04),
  (1.0, 1.0, 1.0, 0.02),
  (1.0, 1.0, 1.0, 0.06),
]

///|
let glass_sheen_stops : FixedArray[Double] = [0.0, 0.42, 0.8, 1.0]

///|
let glass_rim_alpha : Double = 0.16

///|
pub struct GlassView {
  priv root : @AppKit.NSView
  priv glass : @AppKit.NSGlassEffectView?
  priv blur : @AppKit.NSView?
  priv tint : @QuartzCore.CALayer
  priv sheen : @QuartzCore.CAGradientLayer
  priv rim : @QuartzCore.CALayer
}

///|
fn continuous_corners(layer : @QuartzCore.CALayer) -> Unit {
  layer.set_corner_curve(
    @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
  )
}

///|
/// The system glass behind everything else, when the OS has it.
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
      // Tint the glass itself dark, so a light page behind it cannot lift it.
      if @AppKit.NSGlassEffectView::set_tint_color_available() {
        g.set_tint_color(
          Some(
            @AppKit.NSColor::color_with_srgb_red(
              0.05,
              green=0.05,
              blue=0.06,
              alpha=0.7,
            ),
          ),
        )
      }
      g
    },
  ) catch {
    _ => None
  }
}

///|
/// A glass surface. `live` adds the system blur (on screen only); without it
/// the surface is tint, sheen and rim, which offscreen captures can draw.
/// The root never takes clicks: whatever sits on the glass handles them.
pub fn GlassView::new(live~ : Bool) -> GlassView {
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, 28.0, 28.0)
  let root = make_passthrough_view(rect)
  // Dark glass in light mode too: the system glass and its edge highlights
  // follow this appearance, not the page's.
  root
  .as_nsappearancecustomization()
  .set_appearance(
    @AppKit.NSAppearance::appearance_named("NSAppearanceNameDarkAqua"),
  )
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
  let tint_alpha = if live { glass_tint_live } else { glass_tint_offscreen }
  let tint = @QuartzCore.CALayer::new()
  tint.set_background_color(
    Some(
      @AppKit.NSColor::color_with_srgb_red(
        14.0 / 255.0,
        green=14.0 / 255.0,
        blue=17.0 / 255.0,
        alpha=tint_alpha,
      ).cg_color(),
    ),
  )
  let sheen = @QuartzCore.CAGradientLayer::new()
  sheen.set_colors_rgba(glass_sheen[:])
  sheen.set_location_stops(glass_sheen_stops[:])
  // Layer space is y-up on macOS: start at the top edge.
  sheen.set_start_point(@CoreFoundation.CGPoint::new(0.5, 1.0))
  sheen.set_end_point(@CoreFoundation.CGPoint::new(0.5, 0.0))
  let rim = @QuartzCore.CALayer::new()
  rim.set_border_width(1.0)
  rim.set_border_color(
    Some(
      @AppKit.NSColor::color_with_srgb_red(
        1.0,
        green=1.0,
        blue=1.0,
        alpha=glass_rim_alpha,
      ).cg_color(),
    ),
  )
  for l in [tint, sheen.as_calayer(), rim] {
    continuous_corners(l)
    l.set_contents_scale(2.0)
    if root.layer() is Some(host) {
      host.add_sublayer(l)
    }
  }
  { root, glass, blur, tint, sheen, rim, }
}

///|
pub fn GlassView::view(self : GlassView) -> @AppKit.NSView {
  self.root
}

///|
/// Place the glass at `rect` (in its superview) with corner `radius`.
pub fn GlassView::set_frame(
  self : GlassView,
  rect : @CoreFoundation.CGRect,
  radius : Double,
) -> Unit {
  let bounds = @CoreFoundation.CGRect::new(
    0.0,
    0.0,
    rect.size.width,
    rect.size.height,
  )
  @QuartzCore.CATransaction::without_actions(fn() {
    self.root.set_frame(rect)
    for l in [self.tint, self.sheen.as_calayer(), self.rim] {
      l.set_frame(bounds)
      l.set_corner_radius(radius)
    }
    if self.blur is Some(b) && b.layer() is Some(l) {
      l.set_corner_radius(radius)
    }
  })
  if self.glass is Some(g) &&
    @AppKit.NSGlassEffectView::set_corner_radius_available() {
    g.set_corner_radius(radius) catch {
      _ => ()
    }
  }
}

///|
/// Scale the dark tint by `opacity` (the config's `opacity`, 0 … 1).
pub fn GlassView::set_opacity(self : GlassView, opacity : Double) -> Unit {
  @QuartzCore.CATransaction::without_actions(fn() {
    self.tint.set_opacity(opacity.max(0.0).min(1.0))
  })
}

///|
/// Cast a soft drop shadow under the glass that follows its shape.
pub fn GlassView::set_shadow(
  self : GlassView,
  opacity~ : Double,
  radius~ : Double,
  offset_y~ : Double,
) -> Unit {
  if self.root.layer() is Some(layer) {
    layer.set_shadow(a=1.0, opacity~, offset_x=0.0, offset_y~, radius~)
  }
}

///|
/// Keep the shadow on the glass's rounded shape (`w` x `h`, corner `radius`)
/// so Core Animation never has to render the shape offscreen.
fn GlassView::fit_shadow(
  self : GlassView,
  w : Double,
  h : Double,
  radius : Double,
) -> Unit {
  guard self.root.layer() is Some(layer) && layer.shadow_opacity() > 0.0 else {
    return
  }
  match
    @CoreGraphics.cg_path_create_with_rounded_rect(
      @CoreFoundation.CGRect::new(0.0, 0.0, w, h),
      radius,
      radius,
      None,
    ) {
    Some(path) => path.with_raw(p => layer.set_shadow_path(Some(p)))
    None => ()
  }
}

///|
/// Brighten the rim (a slip being edited, a recording shortcut).
pub fn GlassView::set_lit(self : GlassView, lit : Bool) -> Unit {
  @QuartzCore.CATransaction::without_actions(fn() {
    self.rim.set_border_color(
      Some(
        @AppKit.NSColor::color_with_srgb_red(
          1.0,
          green=1.0,
          blue=1.0,
          alpha=if lit { 0.42 } else { glass_rim_alpha },
        ).cg_color(),
      ),
    )
  })
}

///|
/// Register the `glass` custom view on `surface`, so UiNative trees (the
/// slips, staged cards) can sit on the same material as the floating card.
/// Props: `radius` (corner radius), `lit` (brighter rim), `shadow`.
pub fn register_glass_view(
  surface : @UiAppKit.AppKitSurface,
  live~ : Bool,
) -> Unit {
  let ops = surface.host_ops()
  let glasses : Map[Int32, (GlassView, Ref[Double])] = Map([])
  surface.define_view(
    "glass",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(@UiNative.NativeKind::Custom("glass"))
        if surface.view_of(id) is Some(v) {
          let g = GlassView::new(live~)
          v.add_subview(g.view())
          glasses[id] = (g, { val: 0.0, })
        }
        id
      },
      set_prop=fn(id, prop) {
        guard glasses.get(id) is Some((g, radius)) else { return }
        match prop {
          CustomProp("radius", Num(r)) => radius.val = r
          CustomProp("lit", Bool(b)) => g.set_lit(b)
          CustomProp("shadow", Bool(true)) =>
            g.set_shadow(opacity=0.32, radius=12.0, offset_y=-4.0)
          _ => ()
        }
      },
      set_frame=fn(id, _x, _y, w, h) {
        guard glasses.get(id) is Some((g, radius)) else { return }
        g.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, w, h), radius.val)
        g.fit_shadow(w, h, radius.val)
      },
      destroy=fn(id) {
        if glasses.get(id) is Some((g, _)) {
          g.view().remove_from_superview()
          glasses.remove(id)
        }
      },
    ),
  )
}
