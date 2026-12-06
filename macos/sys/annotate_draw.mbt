///|
/// Pure MoonBit graphics, scene-change detection, contact-sheet compositing,
/// and aurora glow helpers for live screen annotation.

///|
let ink_hold_sec : Double = 0.65

///|
let ink_fade_sec : Double = 0.65

///|
let max_keyframes : Int32 = 16

///|
let thumb_w : Int32 = 64

///|
let thumb_h : Int32 = 36

///|
let thumb_pixels : Int32 = 64 * 36

///|
let scene_diff_threshold : Double = 0.055

///|
let min_keyframe_gap_sec : Double = 0.65

///|
let hud_glow_margin : Double = 56.0

///|
priv enum StrokeKind {
  Pen
  Arrow
}

///|
priv struct Stroke {
  kind : StrokeKind
  pts : Array[@CoreFoundation.CGPoint]
  mut ended_at : Double
}

///|
priv struct ClickRipple {
  pt : @CoreFoundation.CGPoint
  at : Double
}

///|
priv struct Keyframe {
  image : @Objc2Runtime.CFRetained[@CoreGraphics.CGImage]
  elapsed_sec : Double
  label : String
}

///|
fn stroke_alpha(age_sec : Double) -> Double {
  if age_sec <= ink_hold_sec {
    return 1.0
  }
  let t = (age_sec - ink_hold_sec) / ink_fade_sec
  if t >= 1.0 {
    return 0.0
  }
  let inv = 1.0 - t
  inv * inv
}

///|
fn draw_stroke(
  ctx : @CoreGraphics.CGContext,
  stroke : Stroke,
  alpha : Double,
) -> Unit {
  let count = stroke.pts.length()
  if count == 0 || alpha <= 0.01 {
    return
  }
  ctx.with_gstate(fn() {
    @CoreGraphics.cg_context_set_line_cap(
      Some(ctx),
      @CoreGraphics.CGLineCap::round(),
    )
    @CoreGraphics.cg_context_set_line_join(
      Some(ctx),
      @CoreGraphics.CGLineJoin::round(),
    )
    @CoreGraphics.cg_context_set_line_width(Some(ctx), 4.0)
    match @CoreGraphics.cg_color_generic_rgb(0.0, 0.0, 0.0, 0.45 * alpha) {
      Some(shadow) =>
        shadow.with_raw(fn(raw) {
          @CoreGraphics.cg_context_set_shadow_with_color(
            Some(ctx),
            @CoreFoundation.CGSize::new(0.0, -1.0),
            3.0,
            Some(raw),
          )
        })
      None => ()
    }
    @CoreGraphics.cg_context_set_rgb_stroke_color(
      Some(ctx),
      1.0,
      0.27,
      0.23,
      0.96 * alpha,
    )
    @CoreGraphics.cg_context_set_rgb_fill_color(
      Some(ctx),
      1.0,
      0.27,
      0.23,
      0.96 * alpha,
    )

    match stroke.kind {
      Arrow if count >= 2 => {
        let a = stroke.pts[0]
        let b = stroke.pts[count - 1]
        let dx = b.x - a.x
        let dy = b.y - a.y
        let len = @math.hypot(dx, dy)
        if len > 2.0 {
          let ux = dx / len
          let uy = dy / len
          let scaled = len * 0.28
          let head_len = if scaled < 12.0 {
            12.0
          } else if scaled > 20.0 {
            20.0
          } else {
            scaled
          }
          let head_w = head_len * 0.52
          let shaft_x = b.x - ux * (head_len * 0.65)
          let shaft_y = b.y - uy * (head_len * 0.65)

          @CoreGraphics.cg_context_begin_path(Some(ctx))
          @CoreGraphics.cg_context_move_to_point(Some(ctx), a.x, a.y)
          @CoreGraphics.cg_context_add_line_to_point(
            Some(ctx),
            shaft_x,
            shaft_y,
          )
          @CoreGraphics.cg_context_stroke_path(Some(ctx))

          let left_x = b.x - ux * head_len - uy * head_w
          let left_y = b.y - uy * head_len + ux * head_w
          let right_x = b.x - ux * head_len + uy * head_w
          let right_y = b.y - uy * head_len - ux * head_w
          @CoreGraphics.cg_context_begin_path(Some(ctx))
          @CoreGraphics.cg_context_move_to_point(Some(ctx), b.x, b.y)
          @CoreGraphics.cg_context_add_line_to_point(Some(ctx), left_x, left_y)
          @CoreGraphics.cg_context_add_line_to_point(
            Some(ctx),
            right_x,
            right_y,
          )
          @CoreGraphics.cg_context_close_path(Some(ctx))
          @CoreGraphics.cg_context_fill_path(Some(ctx))
        }
      }
      _ =>
        if count == 1 {
          let p = stroke.pts[0]
          @CoreGraphics.cg_context_fill_ellipse_in_rect(
            Some(ctx),
            @CoreFoundation.CGRect::new(p.x - 2.5, p.y - 2.5, 5.0, 5.0),
          )
        } else {
          @CoreGraphics.cg_context_begin_path(Some(ctx))
          @CoreGraphics.cg_context_move_to_point(
            Some(ctx),
            stroke.pts[0].x,
            stroke.pts[0].y,
          )
          for i in 1..<(count - 1) {
            let cur = stroke.pts[i]
            let nxt = stroke.pts[i + 1]
            let mid_x = (cur.x + nxt.x) * 0.5
            let mid_y = (cur.y + nxt.y) * 0.5
            @CoreGraphics.cg_context_add_quad_curve_to_point(
              Some(ctx),
              cur.x,
              cur.y,
              mid_x,
              mid_y,
            )
          }
          let last = stroke.pts[count - 1]
          @CoreGraphics.cg_context_add_line_to_point(Some(ctx), last.x, last.y)
          @CoreGraphics.cg_context_stroke_path(Some(ctx))
        }
    }
  })
}

///|
fn draw_click_marker(
  ctx : @CoreGraphics.CGContext,
  pt : @CoreFoundation.CGPoint,
  progress : Double,
  alpha : Double,
) -> Unit {
  ctx.with_gstate(fn() {
    let r = 8.0 + progress * 16.0
    @CoreGraphics.cg_context_set_rgb_stroke_color(
      Some(ctx),
      1.0,
      0.27,
      0.23,
      alpha,
    )
    @CoreGraphics.cg_context_set_line_width(Some(ctx), 3.0)
    @CoreGraphics.cg_context_stroke_ellipse_in_rect(
      Some(ctx),
      @CoreFoundation.CGRect::new(pt.x - r, pt.y - r, r * 2.0, r * 2.0),
    )
    @CoreGraphics.cg_context_set_rgb_fill_color(
      Some(ctx),
      1.0,
      0.27,
      0.23,
      alpha * 0.35,
    )
    @CoreGraphics.cg_context_fill_ellipse_in_rect(
      Some(ctx),
      @CoreFoundation.CGRect::new(pt.x - 5.0, pt.y - 5.0, 10.0, 10.0),
    )
  })
}

///|
/// Zero-allocation 64x36 Rec. 709 luma thumbnail sampled directly from a
/// locked 32-bpp `'BGRA'` or `'RGBA'` `IOSurface` (no `CGImage`, no
/// `CGBitmapContext`, no full-frame downscale).
fn compute_luma_thumb_iosurface(
  surf : @IOSurface.IOSurface,
) -> FixedArray[Double]? {
  let is_rgba = surf.pixel_format() == @IOSurface.IO_SURFACE_PIXEL_FORMAT_RGBA
  let sampled : FixedArray[Double]?? = surf.with_locked_bytes(read_only=true, fn(
    ptr,
    w,
    h,
    bpr,
  ) {
    if @Objc2Runtime.ptr_is_null(ptr) || w <= 0 || h <= 0 || bpr < w * 4 {
      return None
    }
    let out = FixedArray::make(thumb_pixels, 0.0)
    let bpr64 = bpr.to_int64()
    for y in 0..<thumb_h {
      let sy = (y * h + h / 2) / thumb_h
      let row_off = sy.to_int64() * bpr64
      let dst_row = y * thumb_w
      for x in 0..<thumb_w {
        let sx = (x * w + w / 2) / thumb_w
        let px = ptr.read_u32(offset=row_off + (sx * 4).to_int64())
        let c0 = (px & 0xFFU).reinterpret_as_int().to_double()
        let c1 = ((px >> 8) & 0xFFU).reinterpret_as_int().to_double()
        let c2 = ((px >> 16) & 0xFFU).reinterpret_as_int().to_double()
        let (r, g, b) = if is_rgba { (c0, c1, c2) } else { (c2, c1, c0) }
        out[dst_row + x] = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0
      }
    }
    Some(out)
  })
  match sampled {
    Some(inner) => inner
    None => None
  }
}

///|
/// Combines global luma diff with localized 8x6 block diff (4th-highest block)
/// so a moving cursor never false-triggers while real UI transitions do.
fn scene_diff(a : FixedArray[Double], b : FixedArray[Double]) -> Double {
  let mut total = 0.0
  for i in 0..<thumb_pixels {
    total += (a[i] - b[i]).abs()
  }
  let global = total / thumb_pixels.to_double()

  let cols = 8
  let rows = 6
  let bw = thumb_w / cols
  let bh = thumb_h / rows
  let block_area = (bw * bh).to_double()
  let top = FixedArray::make(4, 0.0)
  for by in 0..<rows {
    for bx in 0..<cols {
      let mut sum = 0.0
      let y0 = by * bh
      let x0 = bx * bw
      for y in y0..<(y0 + bh) {
        let row = y * thumb_w
        for x in x0..<(x0 + bw) {
          sum += (a[row + x] - b[row + x]).abs()
        }
      }
      let bd = sum / block_area
      if bd > top[3] {
        top[3] = bd
        let mut k = 3
        while k > 0 && top[k] > top[k - 1] {
          let tmp = top[k]
          top[k] = top[k - 1]
          top[k - 1] = tmp
          k -= 1
        }
      }
    }
  }
  let raw_local = top[3] * 1.4
  let local_diff = if raw_local > 1.0 { 1.0 } else { raw_local }
  if global > local_diff {
    global
  } else {
    local_diff
  }
}

///|
fn format_time(sec : Double) -> String {
  let total = (if sec < 0.0 { 0.0 } else { sec }).floor().to_int()
  let mins = total / 60
  let secs = total % 60
  let ss = if secs < 10 { "0\{secs}" } else { "\{secs}" }
  "\{mins}:\{ss}"
}

///|
fn format_two_digits(n : Int32) -> String {
  if n < 10 {
    "0\{n}"
  } else {
    "\{n}"
  }
}

///|
/// Gated, boosted speech amplitude (0 in silence) — mirrors `core/motion.mbt`
/// `gate_level` + `speech_amp` so the HUD glow matches the recording capsule.
fn hud_voice_amp(level : Double) -> Double {
  let floor_ = 0.2
  if level <= floor_ {
    return 0.0
  }
  let g = (level - floor_) / (1.0 - floor_)
  let a = @math.pow(g, 0.6) * 1.15
  if a > 1.0 {
    1.0
  } else {
    a
  }
}

///|
fn make_text_attrs(
  font : @AppKit.NSFont,
  color : @AppKit.NSColor,
) -> @Foundation.NSDictionary {
  let font_key = @AppKit.ns_font_attribute_name().unwrap_or("NSFont")
  let color_key = @AppKit.ns_foreground_color_attribute_name().unwrap_or(
    "NSColor",
  )
  let dict : @Foundation.NSDictionaryOf[
    @Foundation.NSString,
    @Foundation.NSObject,
  ] = @Foundation.NSDictionaryOf::from_pairs([
    (@Foundation.NSString::of(font_key), font.as_nsobject()),
    (@Foundation.NSString::of(color_key), color.as_nsobject()),
  ])
  dict.as_nsdictionary()
}

///|
fn ns_double_array(
  vals : ArrayView[Double],
) -> @Foundation.NSArrayOf[@Foundation.NSNumber] {
  let nums : Array[@Foundation.NSNumber] = Array(capacity=vals.length())
  for v in vals {
    nums.push(@Foundation.NSNumber::number_with_double(v))
  }
  @Foundation.NSArrayOf::from_array(nums[:])
}

///|
fn rect_contains(
  r : @CoreFoundation.CGRect,
  pt : @CoreFoundation.CGPoint,
) -> Bool {
  pt.x >= r.origin.x &&
  pt.x < r.origin.x + r.size.width &&
  pt.y >= r.origin.y &&
  pt.y < r.origin.y + r.size.height
}

///|
fn rect_inset(
  r : @CoreFoundation.CGRect,
  dx : Double,
  dy : Double,
) -> @CoreFoundation.CGRect {
  @CoreFoundation.CGRect::new(
    r.origin.x + dx,
    r.origin.y + dy,
    r.size.width - dx * 2.0,
    r.size.height - dy * 2.0,
  )
}

///|
fn rect_is_empty(r : @CoreFoundation.CGRect) -> Bool {
  r.size.width <= 0.0 || r.size.height <= 0.0
}

///|
/// Render numbered `contact-sheet.png` (1 col for 1 frame, 2 cols for 2..4
/// frames, 3 cols for 5+).
fn render_contact_sheet(
  frames : ArrayView[Keyframe],
) -> @Objc2Runtime.CFRetained[@CoreGraphics.CGImage]? {
  let count = frames.length()
  if count == 0 {
    return None
  }
  let cols = if count == 1 { 1 } else if count <= 4 { 2 } else { 3 }
  let rows = (count + cols - 1) / cols

  let (src_w, src_h) = frames[0].image.with_raw(fn(img) { img.size() })
  let aspect = if src_w > 0 && src_h > 0 {
    src_h.to_double() / src_w.to_double()
  } else {
    0.625
  }

  let tile_w = if cols == 2 { 720 } else { 520 }
  let raw_tile_h = (tile_w.to_double() * aspect).round().to_int()
  let tile_h = if raw_tile_h < 120 { 120 } else { raw_tile_h }
  let pad = 16
  let total_w = cols * tile_w + (cols + 1) * pad
  let total_h = rows * tile_h + (rows + 1) * pad

  let ctx = match @CoreGraphics.cg_bitmap_context_rgba8(total_w, total_h) {
    Some(c) => c
    None => return None
  }
  ctx.with_raw(fn(c) {
    // Dark backdrop
    @CoreGraphics.cg_context_set_rgb_fill_color(Some(c), 0.08, 0.08, 0.09, 1.0)
    @CoreGraphics.cg_context_fill_rect(
      Some(c),
      @CoreFoundation.CGRect::new(
        0.0,
        0.0,
        total_w.to_double(),
        total_h.to_double(),
      ),
    )
    @CoreGraphics.cg_context_set_interpolation_quality(
      Some(c),
      @CoreGraphics.CGInterpolationQuality::high(),
    )

    @AppKit.NSGraphicsContext::with_cg_context(c, flipped=false, fn() {
      let chip_attrs = make_text_attrs(
        @AppKit.NSFont::monospaced_system_font_of_size(
          18.0,
          weight=@AppKit.ns_font_weight_bold(),
        ),
        @AppKit.NSColor::white_color(),
      )
      let badge_fill = @AppKit.NSColor::color_with_srgb_red(
        1.0,
        green=0.27,
        blue=0.23,
        alpha=0.94,
      )
      for i in 0..<count {
        let col = i % cols
        let row = i / cols
        let x = (pad + col * (tile_w + pad)).to_double()
        // CoreGraphics origin is bottom-left; row 0 is at the top.
        let y = (total_h - pad - (row + 1) * tile_h - row * pad).to_double()
        let tile_rect = @CoreFoundation.CGRect::new(
          x,
          y,
          tile_w.to_double(),
          tile_h.to_double(),
        )

        frames[i].image.with_raw(fn(img) {
          @CoreGraphics.cg_context_draw_image(Some(c), tile_rect, Some(img))
        })

        // Subtle tile border
        @CoreGraphics.cg_context_set_rgb_stroke_color(
          Some(c),
          1.0,
          1.0,
          1.0,
          0.14,
        )
        @CoreGraphics.cg_context_set_line_width(Some(c), 2.0)
        @CoreGraphics.cg_context_stroke_rect(Some(c), tile_rect)

        // Numbered #N badge in top-left of tile
        let num = "#\{i + 1}"
        let sz = @AppKit.ns_string_size_with_attributes(num, Some(chip_attrs))
        let bw = sz.width + 18.0
        let bh = sz.height + 8.0
        let badge = @CoreFoundation.CGRect::new(
          x + 12.0,
          y + tile_h.to_double() - bh - 12.0,
          bw,
          bh,
        )
        let bp = @AppKit.NSBezierPath::bezier_path_with_rounded_rect(
          badge,
          x_radius=8.0,
          y_radius=8.0,
        )
        badge_fill.set_fill()
        bp.fill()
        @AppKit.ns_string_draw_at_point_with_attributes(
          num,
          @CoreFoundation.CGPoint::new(
            badge.origin.x + 9.0,
            badge.origin.y + 4.0,
          ),
          Some(chip_attrs),
        )
      }
    })
    @CoreGraphics.cg_bitmap_to_image(c)
  })
}

///|
/// Aurora glow behind the HUD pill: a flowing ember/amber/mint/teal gradient
/// masked by the pill, whose soft shadow is the visible glow.
fn make_hud_glow(
  bounds : @CoreFoundation.CGRect,
  pill : @CoreFoundation.CGRect,
) -> (@QuartzCore.CAGradientLayer, @QuartzCore.CAShapeLayer) {
  let g = @QuartzCore.CAGradientLayer::layer()
  let gl = g.as_calayer()
  gl.set_frame(bounds)
  g.set_colors_rgba([
    (1.0, 0.416, 0.239, 1.0),
    (1.0, 0.71, 0.278, 1.0),
    (0.239, 0.863, 0.592, 1.0),
    (0.169, 0.765, 0.788, 1.0),
    (1.0, 0.416, 0.239, 1.0),
  ])
  g.set_start_point(@CoreFoundation.CGPoint::new(0.0, 0.5))
  g.set_end_point(@CoreFoundation.CGPoint::new(1.0, 0.5))
  g.set_location_stops([-1.0, -0.5, 0.0, 0.5, 1.0])

  let flow = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(@Foundation.NSString::of("locations")),
  )
  flow.set_from_value(
    Some(
      ns_double_array([-1.0, -0.5, 0.0, 0.5, 1.0]).as_nsarray().as_nsobject(),
    ),
  )
  flow.set_to_value(
    Some(ns_double_array([0.0, 0.5, 1.0, 1.5, 2.0]).as_nsarray().as_nsobject()),
  )
  let timing = flow.as_camediatiming()
  timing.set_duration(3.5)
  timing.set_repeat_count(@double.infinity)
  gl.add_animation(
    flow.as_caanimation(),
    for_key=@Foundation.NSString::of("flow"),
  )

  let mask = @QuartzCore.CAShapeLayer::layer()
  let ml = mask.as_calayer()
  ml.set_frame(bounds)
  let r = pill.size.height * 0.5
  match @CoreGraphics.cg_path_with_rounded_rect(pill, r, r) {
    Some(path) =>
      path.with_raw(fn(raw) {
        mask.set_path(Some(raw))
        ml.set_shadow_path(Some(raw))
      })
    None => ()
  }
  match @CoreGraphics.cg_color_srgb(1.0, 1.0, 1.0, 1.0) {
    Some(white) =>
      white.with_raw(fn(raw) {
        mask.set_fill_color(Some(raw))
        ml.set_shadow_color(Some(raw))
      })
    None => ()
  }
  ml.set_shadow_opacity(1.0)
  ml.set_shadow_offset(@CoreFoundation.CGSize::new(0.0, 0.0))
  ml.set_shadow_radius(12.0)

  gl.set_mask(Some(ml))
  gl.set_opacity(0.18)
  (g, mask)
}
