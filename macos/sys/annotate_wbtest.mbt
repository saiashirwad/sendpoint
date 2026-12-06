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
test "annotate compute_luma_thumb and render_contact_sheet produce valid CGImages" {
  let px = Bytes::make(64 * 36 * 4, b'\x80')
  let img = match @CoreGraphics.CGImage::create_rgba8(64, 36, px) {
    Some(i) => i
    None => abort("create_rgba8")
  }
  let thumb = match img.with_raw(fn(raw) { compute_luma_thumb(raw) }) {
    Some(t) => t
    None => abort("compute_luma_thumb")
  }
  assert_eq(thumb.length(), thumb_pixels)
  assert_true(thumb[0] > 0.45 && thumb[0] < 0.55)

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
test "annotate overlay panels, canvas/HUD views, aurora glow, and offscreen draw lifecycle" {
  ignore(@AppKit.ns_app())
  let screen_frame = @CoreFoundation.CGRect::new(0.0, 0.0, 640.0, 400.0)
  let sess : AnnotateSession = {
    seq: 999UL,
    display_id: 0U,
    screen_frame,
    scale: 2.0,
    start_time: @CoreFoundation.cf_absolute_time_get_current(),
    last_keyframe_time: 0.0,
    overlay_panel: None,
    canvas_view: None,
    hud_panel: None,
    hud_view: None,
    hud_glow: None,
    hud_glow_mask: None,
    hud_voice: 0.0,
    monitors: [],
    tick_timer: None,
    scene_timer: None,
    frozen: None,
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
  let canvas = build_canvas_view(sess, screen_frame)
  overlay.as_nswindow().set_content_view(Some(canvas))
  sess.overlay_panel = Some(overlay)
  sess.canvas_view = Some(canvas)
  sess.add_ripple_at(@CoreFoundation.CGPoint::new(120.0, 120.0))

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

  // Composite frame with strokes + click marker
  let px = Bytes::make(64 * 40 * 4, b'\x40')
  let raw_frame = match @CoreGraphics.CGImage::create_rgba8(64, 40, px) {
    Some(i) => i
    None => abort("raw frame")
  }
  let comp = sess.composite_frame(
    raw_frame,
    true,
    @CoreFoundation.CGPoint::new(50.0, 50.0),
  )
  let (cw, ch) = comp.with_raw(fn(i) { i.size() })
  assert_eq(cw, 1280)
  assert_eq(ch, 800)

  sess.undo_stroke()
  assert_eq(sess.strokes.length(), 1)
  sess.clear_strokes()
  assert_eq(sess.strokes.length(), 0)
  sess.teardown()
  assert_true(sess.overlay_panel is None)
  assert_true(sess.hud_panel is None)
}
