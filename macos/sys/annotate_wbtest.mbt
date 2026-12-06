///|
test "annotate stroke alpha hold and quadratic fade" {
  assert_eq(stroke_alpha(0.0), 1.0)
  assert_eq(stroke_alpha(0.65), 1.0)
  let mid = stroke_alpha(0.65 + 0.325)
  assert_true((mid - 0.25).abs() < 1.0e-6)
  assert_eq(stroke_alpha(1.30), 0.0)
  assert_eq(stroke_alpha(5.0), 0.0)
}

///|
test "annotate format_time, format_two_digits, and hud_voice_amp" {
  assert_eq(format_time(-1.0), "0:00")
  assert_eq(format_time(0.0), "0:00")
  assert_eq(format_time(9.9), "0:09")
  assert_eq(format_time(65.2), "1:05")
  assert_eq(format_two_digits(1), "01")
  assert_eq(format_two_digits(12), "12")
  assert_eq(hud_voice_amp(0.0), 0.0)
  assert_eq(hud_voice_amp(0.2), 0.0)
  assert_true(hud_voice_amp(0.5) > 0.0 && hud_voice_amp(0.5) < 1.0)
  assert_eq(hud_voice_amp(1.0), 1.0)
}

///|
test "annotate scene_diff distinguishes identical, tiny cursor, and real UI change" {
  let a = FixedArray::make(thumb_pixels, 0.2)
  let b = FixedArray::make(thumb_pixels, 0.2)
  assert_eq(scene_diff(a, b), 0.0)

  // Moving a tiny 2x2 cursor only affects 1 block -> 4th-highest block is still 0.
  b[0] = 1.0
  b[1] = 1.0
  b[thumb_w] = 1.0
  b[thumb_w + 1] = 1.0
  assert_true(scene_diff(a, b) < scene_diff_threshold)

  // Changing 4 separate 8x6 blocks triggers the localized scene-change detector.
  for blk in 0..<4 {
    let bx = blk * 8
    for y in 0..<6 {
      for x in bx..<(bx + 8) {
        b[y * thumb_w + x] = 0.8
      }
    }
  }
  assert_true(scene_diff(a, b) >= scene_diff_threshold)
}

///|
test "annotate render_contact_sheet produces valid CGImage from keyframes" {
  let px = Bytes::make(64 * 36 * 4, b'\x80')
  let img = match @CoreGraphics.CGImage::create_rgba8(64, 36, px) {
    Some(i) => i
    None => abort("create_rgba8")
  }
  let frames : Array[Keyframe] = [
    { image: img, elapsed_sec: 0.0, label: "start", },
    { image: img, elapsed_sec: 1.5, label: "marked", },
  ]
  let sheet = match render_contact_sheet(frames[:]) {
    Some(s) => s
    None => abort("render_contact_sheet")
  }
  let (sw, sh) = sheet.with_raw(fn(raw) { raw.size() })
  assert_true(sw > 720 && sh > 120)
}

///|
test "annotate compute_luma_thumb_iosurface handles BGRA and RGBA channel order zero-copy" {
  // Pure red pixel: Rec. 709 luma = 0.2126
  let bgra_surf = match @IOSurface.IOSurface::create_bgra8(64, 36) {
    Some(s) => s
    None => abort("create_bgra8")
  }
  // BGRA pure red = (B=0x00, G=0x00, R=0xFF, A=0xFF)
  let bgra_buf = FixedArray::make(64 * 36 * 4, b'\x00')
  for i in 0..<(64 * 36) {
    bgra_buf[i * 4 + 2] = b'\xFF'
    bgra_buf[i * 4 + 3] = b'\xFF'
  }
  let bgra_ok = bgra_surf.with_raw(fn(raw) {
    raw.upload_pixels(64, 36, Bytes::from_array(bgra_buf))
  })
  assert_true(bgra_ok)
  let bgra_thumb = match
    bgra_surf.with_raw(fn(raw) { compute_luma_thumb_iosurface(raw) }) {
    Some(t) => t
    None => abort("compute_luma_thumb_iosurface BGRA")
  }
  assert_eq(bgra_thumb.length(), thumb_pixels)
  assert_true((bgra_thumb[0] - 0.2126).abs() < 0.01)
  bgra_surf.release()

  // RGBA pure green = (R=0x00, G=0xFF, B=0x00, A=0xFF) -> luma = 0.7152
  let rgba_surf = match @IOSurface.IOSurface::create_rgba8(64, 36) {
    Some(s) => s
    None => abort("create_rgba8")
  }
  let rgba_buf = FixedArray::make(64 * 36 * 4, b'\x00')
  for i in 0..<(64 * 36) {
    rgba_buf[i * 4 + 1] = b'\xFF'
    rgba_buf[i * 4 + 3] = b'\xFF'
  }
  let rgba_ok = rgba_surf.with_raw(fn(raw) {
    raw.upload_pixels(64, 36, Bytes::from_array(rgba_buf))
  })
  assert_true(rgba_ok)
  let rgba_thumb = match
    rgba_surf.with_raw(fn(raw) { compute_luma_thumb_iosurface(raw) }) {
    Some(t) => t
    None => abort("compute_luma_thumb_iosurface RGBA")
  }
  assert_true((rgba_thumb[0] - 0.7152).abs() < 0.01)
  rgba_surf.release()
}

///|
test "annotate overlay panels, IOSurface frozen layer, canvas/HUD views, and display tick lifecycle" {
  ignore(@AppKit.ns_app())
  let screen_frame = @CoreFoundation.CGRect::new(0.0, 0.0, 640.0, 400.0)
  let now_media = @QuartzCore.ca_current_media_time()
  let sess : AnnotateSession = {
    seq: 999UL,
    display_id: 0U,
    screen_frame,
    scale: 2.0,
    screen_max_fps: 120.0,
    start_time: @CoreFoundation.cf_absolute_time_get_current(),
    last_keyframe_time: 0.0,
    overlay_panel: None,
    frozen_layer: None,
    canvas_view: None,
    hud_panel: None,
    hud_view: None,
    hud_glow: None,
    hud_glow_mask: None,
    hud_voice: 0.0,
    monitors: [],
    stream: None,
    last_seen_serial: 0UL,
    display_link: None,
    fallback_timer: None,
    last_tick_s: now_media,
    last_scene_check_s: now_media,
    last_hud_second: -1,
    high_refresh: false,
    frozen_surface: None,
    strokes: [
      {
        kind: Pen,
        pts: [
          @CoreFoundation.CGPoint::new(10.0, 10.0),
          @CoreFoundation.CGPoint::new(40.0, 30.0),
          @CoreFoundation.CGPoint::new(90.0, 80.0),
        ],
        ended_at: @CoreFoundation.cf_absolute_time_get_current(),
      },
      {
        kind: Arrow,
        pts: [
          @CoreFoundation.CGPoint::new(100.0, 50.0),
          @CoreFoundation.CGPoint::new(220.0, 140.0),
        ],
        ended_at: @CoreFoundation.cf_absolute_time_get_current(),
      },
    ],
    active_stroke: None,
    drawing: false,
    arrow_mode: false,
    ripples: [],
    hud_elapsed: 12.4,
    hud_frame_count: 2,
    hud_draw_active: true,
    hud_freeze_on: false,
    hud_has_strokes: true,
    btn_freeze: zero_rect(),
    btn_clear: zero_rect(),
    btn_done: zero_rect(),
    btn_cancel: zero_rect(),
    option_held: false,
    armed_for_stop: false,
    in_flight_captures: 0,
    freeze_gen: 0UL,
    freeze_pending: false,
    finishing: false,
    dirty_since_last_frame: false,
    last_thumb: None,
    frames: [],
  }

  let overlay = @AppKit.NSPanel::create_overlay(
    screen_frame,
    level=@AppKit.NS_WINDOW_LEVEL_SCREEN_SAVER,
    key_behavior=@AppKit.OverlayKeyBehavior::KeyWhenInteractive,
    ignores_mouse_events=true,
  )
  let overlay_host = @AppKit.NSView::with_frame(screen_frame)
  overlay_host.set_wants_layer(true)
  let frozen_layer = @QuartzCore.CALayer::layer()
  frozen_layer.set_frame(screen_frame)
  frozen_layer.set_contents_scale(2.0)
  frozen_layer.set_z_position(-1.0)
  frozen_layer.set_hidden(true)
  match overlay_host.layer() {
    Some(l) => l.add_sublayer(frozen_layer)
    None => ()
  }
  let canvas = build_canvas_view(sess, screen_frame)
  canvas.set_wants_layer(true)
  overlay_host.add_subview(canvas)
  overlay.as_nswindow().set_content_view(Some(overlay_host))
  sess.overlay_panel = Some(overlay)
  sess.frozen_layer = Some(frozen_layer)
  sess.canvas_view = Some(canvas)
  sess.add_ripple_at(@CoreFoundation.CGPoint::new(120.0, 120.0))

  // Zero-copy Freeze surface binds directly to frozen_layer.contents.
  let freeze_surf = match @IOSurface.IOSurface::create_bgra8(64, 40) {
    Some(s) => s
    None => abort("freeze_surf")
  }
  sess.set_frozen_surface(Some(freeze_surf))
  assert_true(frozen_layer.contents() is Some(_))
  assert_false(frozen_layer.is_hidden())

  // Draw canvas offscreen into a CGBitmapContext via NSGraphicsContext::with_cg_context
  let canvas_bm = match @CoreGraphics.cg_bitmap_context_rgba8(640, 400) {
    Some(c) => c
    None => abort("canvas bitmap")
  }
  canvas_bm.with_raw(fn(raw_ctx) {
    @AppKit.NSGraphicsContext::with_cg_context(raw_ctx, flipped=false, fn() {
      sess.draw_canvas(canvas)
    })
  })

  // Build HUD + aurora glow and draw HUD offscreen
  let hud_w = 436.0
  let hud_h = 40.0
  let gm = hud_glow_margin
  let host_frame = @CoreFoundation.CGRect::new(
    0.0,
    0.0,
    hud_w + 2.0 * gm,
    hud_h + 2.0 * gm,
  )
  let hud_panel = @AppKit.NSPanel::create_overlay(
    host_frame,
    level=@AppKit.NS_WINDOW_LEVEL_SCREEN_SAVER + 1L,
    key_behavior=@AppKit.OverlayKeyBehavior::NeverKey,
    movable_by_background=true,
  )
  let hud_host = @AppKit.NSView::with_frame(host_frame)
  hud_host.set_wants_layer(true)
  assert_true(hud_host.layer() is Some(_))
  let pill = @CoreFoundation.CGRect::new(gm, gm, hud_w, hud_h)
  let (glow, mask) = make_hud_glow(hud_host.bounds(), pill)
  match hud_host.layer() {
    Some(l) => l.add_sublayer(glow.as_calayer())
    None => ()
  }
  let hud = build_hud_view(sess, pill)
  hud_host.add_subview(hud)
  hud_panel.as_nswindow().set_content_view(Some(hud_host))
  sess.hud_panel = Some(hud_panel)
  sess.hud_view = Some(hud)
  sess.hud_glow = Some(glow)
  sess.hud_glow_mask = Some(mask)

  let hud_bm = match @CoreGraphics.cg_bitmap_context_rgba8(436, 40) {
    Some(c) => c
    None => abort("hud bitmap")
  }
  hud_bm.with_raw(fn(raw_ctx) {
    @AppKit.NSGraphicsContext::with_cg_context(raw_ctx, flipped=false, fn() {
      sess.draw_hud(hud)
    })
  })
  assert_false(rect_is_empty(sess.btn_cancel))
  assert_false(rect_is_empty(sess.btn_done))
  assert_false(rect_is_empty(sess.btn_freeze))
  assert_false(rect_is_empty(sess.btn_clear))

  // Composite IOSurface with strokes + click marker -> full Retina CGImage.
  let comp_surf = match @IOSurface.IOSurface::create_bgra8(64, 40) {
    Some(s) => s
    None => abort("comp_surf")
  }
  let comp = match
    sess.composite_surface(
      comp_surf,
      true,
      @CoreFoundation.CGPoint::new(50.0, 50.0),
    ) {
    Some(c) => c
    None => abort("composite_surface")
  }
  let (cw, ch) = comp.with_raw(fn(i) { i.size() })
  assert_eq(cw, 1280)
  assert_eq(ch, 800)
  comp.release()

  // Clear strokes -> composite_surface short-circuits directly to IOSurface size.
  sess.undo_stroke()
  assert_eq(sess.strokes.length(), 1)
  sess.clear_strokes()
  assert_eq(sess.strokes.length(), 0)
  let fast_comp = match sess.composite_surface(comp_surf, false, zero_point()) {
    Some(c) => c
    None => abort("composite_surface fast")
  }
  let (fw, fh) = fast_comp.with_raw(fn(i) { i.size() })
  assert_eq(fw, 64)
  assert_eq(fh, 40)
  fast_comp.release()
  comp_surf.release()

  // Unfreeze clears CALayer.contents and hides frozen_layer.
  sess.set_frozen_surface(None)
  assert_true(frozen_layer.contents() is None)
  assert_true(frozen_layer.is_hidden())

  // Step display frame advances VSync clock & updates dirty HUD second.
  annotate_session_seq.val = 999UL
  sess.step_display_frame(now_media + 0.016)
  assert_true(sess.last_hud_second >= 0)

  sess.teardown()
  assert_true(sess.overlay_panel is None)
  assert_true(sess.frozen_layer is None)
  assert_true(sess.hud_panel is None)
  assert_true(sess.frozen_surface is None)
}
