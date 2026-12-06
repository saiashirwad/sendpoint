///|
/// Live click-through screen annotation, keyframe capture, and contact-sheet
/// export implemented in pure MoonBit on top of `opraying/objc2`
/// (`ScreenCaptureKit`, `AppKit`, `CoreGraphics`, `QuartzCore`, `ImageIO`).

///|
priv struct AnnotateSession {
  seq : UInt64
  display_id : UInt32
  screen_frame : @CoreFoundation.CGRect
  scale : Double
  start_time : Double
  mut last_keyframe_time : Double
  mut overlay_panel : @AppKit.NSPanel?
  mut canvas_view : @AppKit.NSView?
  mut hud_panel : @AppKit.NSPanel?
  mut hud_view : @AppKit.NSView?
  mut hud_glow : @QuartzCore.CAGradientLayer?
  mut hud_glow_mask : @QuartzCore.CAShapeLayer?
  mut hud_voice : Double
  monitors : Array[@Objc2Runtime.Subscription]
  mut tick_timer : @Foundation.NSTimer?
  mut scene_timer : @Foundation.NSTimer?
  // Canvas state
  mut frozen : @Objc2Runtime.CFRetained[@CoreGraphics.CGImage]?
  strokes : Array[Stroke]
  mut active_stroke : Stroke?
  mut drawing : Bool
  mut arrow_mode : Bool
  ripples : Array[ClickRipple]
  // HUD state
  mut hud_elapsed : Double
  mut hud_frame_count : Int32
  mut hud_draw_active : Bool
  mut hud_freeze_on : Bool
  mut hud_has_strokes : Bool
  mut btn_freeze : @CoreFoundation.CGRect
  mut btn_clear : @CoreFoundation.CGRect
  mut btn_done : @CoreFoundation.CGRect
  mut btn_cancel : @CoreFoundation.CGRect
  // Session state
  mut option_held : Bool
  mut armed_for_stop : Bool
  mut in_flight_captures : Int32
  mut freeze_gen : UInt64
  mut freeze_pending : Bool
  mut finishing : Bool
  mut dirty_since_last_frame : Bool
  mut last_thumb : FixedArray[Double]?
  frames : Array[Keyframe]
}

///|
let active_annotate_session : Ref[AnnotateSession?] = { val: None, }

///|
let annotate_session_seq : Ref[UInt64] = { val: 0UL, }

///|
fn zero_rect() -> @CoreFoundation.CGRect {
  @CoreFoundation.CGRect::new(0.0, 0.0, 0.0, 0.0)
}

///|
fn zero_point() -> @CoreFoundation.CGPoint {
  @CoreFoundation.CGPoint::new(0.0, 0.0)
}

///|
fn ensure_attachments_root() -> String? {
  let home = @Foundation.ns_home_directory()
  if home.is_empty() {
    return None
  }
  let out = "\{home}/Library/Caches/Sendpoint/attachments"
  let fm = @Foundation.NSFileManager::default()
  try {
    fm.create_directory_at_path_with_intermediate_directories(out, true)
    Some(out)
  } catch {
    _ => None
  }
}

///|
fn ensure_dir(path : String) -> Bool {
  let fm = @Foundation.NSFileManager::default()
  let (exists, is_dir) = fm.exists_is_directory(path)
  if exists {
    return is_dir
  }
  try {
    fm.create_directory_at_path_with_intermediate_directories(path, true)
    true
  } catch {
    _ => false
  }
}

///|
fn format_timestamp_now() -> String {
  let fmt = @Foundation.NSDateFormatter::new()
  fmt.set_locale(
    @Foundation.NSLocale::locale_with_locale_identifier("en_US_POSIX"),
  )
  fmt.set_date_format("yyyy-MM-dd-HHmmss")
  fmt.string_from_date(@Foundation.NSDate::date())
}

///|
fn AnnotateSession::teardown(self : AnnotateSession) -> Unit {
  match self.tick_timer {
    Some(t) => {
      t.invalidate()
      self.tick_timer = None
    }
    None => ()
  }
  match self.scene_timer {
    Some(t) => {
      t.invalidate()
      self.scene_timer = None
    }
    None => ()
  }
  for sub in self.monitors {
    sub.cancel()
  }
  self.monitors.clear()
  match self.hud_glow {
    Some(gl) => {
      gl.as_calayer().remove_all_animations()
      self.hud_glow = None
    }
    None => ()
  }
  self.hud_glow_mask = None
  match self.hud_panel {
    Some(p) => {
      let win = p.as_nswindow()
      win.set_content_view(None)
      win.order_out()
      win.close()
      self.hud_panel = None
    }
    None => ()
  }
  match self.overlay_panel {
    Some(p) => {
      let win = p.as_nswindow()
      win.set_content_view(None)
      win.order_out()
      win.close()
      self.overlay_panel = None
    }
    None => ()
  }
  self.canvas_view = None
  self.hud_view = None
  match self.frozen {
    Some(img) => {
      img.release()
      self.frozen = None
    }
    None => ()
  }
  for frame in self.frames {
    frame.image.release()
  }
  self.frames.clear()
  self.strokes.clear()
  self.active_stroke = None
  self.drawing = false
  self.ripples.clear()
  self.last_thumb = None
  self.freeze_pending = false
}

///|
fn AnnotateSession::invalidate_canvas(self : AnnotateSession) -> Unit {
  match self.canvas_view {
    Some(v) => v.set_needs_display(true)
    None => ()
  }
}

///|
fn AnnotateSession::invalidate_hud(self : AnnotateSession) -> Unit {
  match self.hud_view {
    Some(v) => v.set_needs_display(true)
    None => ()
  }
}

///|
fn AnnotateSession::set_frozen_image(
  self : AnnotateSession,
  img : @Objc2Runtime.CFRetained[@CoreGraphics.CGImage]?,
) -> Unit {
  self.frozen = img
  self.invalidate_canvas()
}

///|
fn AnnotateSession::clear_strokes(self : AnnotateSession) -> Unit {
  self.strokes.clear()
  self.active_stroke = None
  self.drawing = false
  self.invalidate_canvas()
}

///|
fn AnnotateSession::undo_stroke(self : AnnotateSession) -> Unit {
  if self.strokes.length() > 0 {
    ignore(self.strokes.pop())
    self.invalidate_canvas()
  }
}

///|
fn AnnotateSession::add_ripple_at(
  self : AnnotateSession,
  pt : @CoreFoundation.CGPoint,
) -> Unit {
  let now = @CoreFoundation.cf_absolute_time_get_current()
  if self.ripples.length() >= 8 {
    ignore(self.ripples.remove(0))
  }
  self.ripples.push({ pt, at: now, })
  self.invalidate_canvas()
}

///|
fn AnnotateSession::push_active_stroke(self : AnnotateSession) -> Unit {
  match self.active_stroke {
    Some(stroke) => {
      self.active_stroke = None
      if stroke.pts.length() > 0 {
        stroke.ended_at = @CoreFoundation.cf_absolute_time_get_current()
        self.strokes.push(stroke)
      }
    }
    None => ()
  }
}

///|
fn AnnotateSession::finish_active_stroke(self : AnnotateSession) -> Unit {
  if !self.drawing {
    return
  }
  self.drawing = false
  self.push_active_stroke()
  self.invalidate_canvas()
  self.on_stroke_end()
}

///|
fn AnnotateSession::sync_interactive_state(self : AnnotateSession) -> Unit {
  let interactive = self.option_held || self.frozen is Some(_)
  match self.overlay_panel {
    Some(panel) => {
      let win = panel.as_nswindow()
      win.set_ignores_mouse_events(!interactive)
      if interactive {
        @AppKit.ns_app().activate_ignoring_other_apps(true)
        win.make_key_and_order_front()
        match self.canvas_view {
          Some(canvas) =>
            ignore(win.make_first_responder(Some(canvas.as_nsresponder())))
          None => ()
        }
      }
    }
    None => ()
  }
  self.hud_draw_active = interactive
  self.hud_freeze_on = self.frozen is Some(_)
  self.hud_has_strokes = self.strokes.length() > 0
  self.invalidate_hud()
  self.invalidate_canvas()
}

///|
fn AnnotateSession::on_stroke_end(self : AnnotateSession) -> Unit {
  self.dirty_since_last_frame = true
  self.sync_interactive_state()
  self.capture_keyframe(
    "marked",
    has_click=false,
    click_pt=zero_point(),
    only_if_scene_chg=false,
    force=true,
    completion=None,
  )
}

///|
fn AnnotateSession::grab_display_frame(
  self : AnnotateSession,
  completion : (@Objc2Runtime.CFRetained[@CoreGraphics.CGImage]?) -> Unit,
) -> Unit {
  let seq = self.seq
  let px_w = (self.screen_frame.size.width * self.scale).round().to_int()
  let px_h = (self.screen_frame.size.height * self.scale).round().to_int()
  @ScreenCaptureKit.sc_capture_display_image(
    display_id=self.display_id,
    width=px_w,
    height=px_h,
    exclude_current_process=true,
    shows_cursor=true,
    fn(img_opt, err_opt) {
      if err_opt is Some(_) || seq != annotate_session_seq.val {
        completion(None)
      } else {
        completion(img_opt)
      }
    },
  )
}

///|
fn AnnotateSession::composite_frame(
  self : AnnotateSession,
  raw : @Objc2Runtime.CFRetained[@CoreGraphics.CGImage],
  has_click : Bool,
  click_pt : @CoreFoundation.CGPoint,
) -> @Objc2Runtime.CFRetained[@CoreGraphics.CGImage] {
  let px_w = (self.screen_frame.size.width * self.scale).round().to_int()
  let px_h = (self.screen_frame.size.height * self.scale).round().to_int()
  if px_w <= 0 || px_h <= 0 {
    return raw
  }
  let ctx = match @CoreGraphics.cg_bitmap_context_rgba8(px_w, px_h) {
    Some(c) => c
    None => return raw
  }
  let out = ctx.with_raw(fn(c) {
    @CoreGraphics.cg_context_scale_ctm(Some(c), self.scale, self.scale)
    @CoreGraphics.cg_context_set_interpolation_quality(
      Some(c),
      @CoreGraphics.CGInterpolationQuality::high(),
    )
    let bounds = @CoreFoundation.CGRect::new(
      0.0,
      0.0,
      self.screen_frame.size.width,
      self.screen_frame.size.height,
    )
    raw.with_raw(fn(raw_img) {
      @CoreGraphics.cg_context_draw_image(Some(c), bounds, Some(raw_img))
    })
    if has_click {
      draw_click_marker(c, click_pt, 0.35, 0.90)
    }
    let now = @CoreFoundation.cf_absolute_time_get_current()
    let is_frozen = self.frozen is Some(_)
    for stroke in self.strokes {
      let alpha = if is_frozen {
        1.0
      } else {
        stroke_alpha(now - stroke.ended_at)
      }
      if alpha > 0.01 {
        draw_stroke(c, stroke, alpha)
      }
    }
    @CoreGraphics.cg_bitmap_to_image(c)
  })
  match out {
    Some(img) => img
    None => raw
  }
}

///|
fn AnnotateSession::record_keyframe(
  self : AnnotateSession,
  comp : @Objc2Runtime.CFRetained[@CoreGraphics.CGImage],
  label : String,
  now : Double,
) -> Unit {
  if self.frames.length() >= max_keyframes {
    return
  }
  self.frames.push({ image: comp, elapsed_sec: now - self.start_time, label, })
  self.last_keyframe_time = now
  self.dirty_since_last_frame = false
  self.hud_frame_count = self.frames.length()
  self.invalidate_hud()
}

///|
fn AnnotateSession::capture_keyframe(
  self : AnnotateSession,
  label : String,
  has_click~ : Bool,
  click_pt~ : @CoreFoundation.CGPoint,
  only_if_scene_chg~ : Bool,
  force~ : Bool,
  completion~ : (() -> Unit)?,
) -> Unit {
  let finish_cb = fn() {
    match completion {
      Some(cb) => cb()
      None => ()
    }
  }
  if self.finishing && !force {
    finish_cb()
    return
  }
  if self.frames.length() >= max_keyframes {
    finish_cb()
    return
  }
  let now = @CoreFoundation.cf_absolute_time_get_current()
  if !force && now - self.last_keyframe_time < min_keyframe_gap_sec {
    finish_cb()
    return
  }
  if self.in_flight_captures > 0 && !force {
    finish_cb()
    return
  }

  // If currently frozen, reuse the frozen frame immediately.
  match self.frozen {
    Some(frozen_img) => {
      let comp = self.composite_frame(frozen_img, has_click, click_pt)
      self.record_keyframe(comp, label, now)
      finish_cb()
      return
    }
    None => ()
  }

  self.in_flight_captures += 1
  self.grab_display_frame(fn(raw_opt) {
    self.in_flight_captures -= 1
    if self.seq != annotate_session_seq.val {
      return
    }
    if !self.finishing || force {
      match raw_opt {
        Some(raw) if self.frames.length() < max_keyframes => {
          let thumb_opt = raw.with_raw(fn(r) { compute_luma_thumb(r) })
          let accept = match (only_if_scene_chg, self.last_thumb, thumb_opt) {
            (true, Some(prev), Some(curr)) =>
              scene_diff(prev, curr) >= scene_diff_threshold
            _ => true
          }
          if accept {
            match thumb_opt {
              Some(curr) => self.last_thumb = Some(curr)
              None => ()
            }
            let comp = self.composite_frame(raw, has_click, click_pt)
            let captured_at = @CoreFoundation.cf_absolute_time_get_current()
            self.record_keyframe(comp, label, captured_at)
          }
        }
        _ => ()
      }
    }
    finish_cb()
  })
}

///|
fn AnnotateSession::clear_active_if_self(self : AnnotateSession) -> Unit {
  match active_annotate_session.val {
    Some(cur) if cur.seq == self.seq => active_annotate_session.val = None
    _ => ()
  }
}

///|
fn AnnotateSession::cancel_session(self : AnnotateSession) -> Unit {
  annotate_session_seq.val = annotate_session_seq.val + 1UL
  self.teardown()
  self.clear_active_if_self()
  push_native_event(6, 0, 0, "")
}

///|
fn AnnotateSession::do_export(self : AnnotateSession) -> Unit {
  if self.seq != annotate_session_seq.val {
    return
  }
  let root = match ensure_attachments_root() {
    Some(r) if self.frames.length() > 0 => r
    _ => {
      self.cancel_session()
      return
    }
  }
  let stamp = format_timestamp_now()

  if self.frames.length() == 1 {
    // Single keyframe -> single crisp PNG path (compatible with ![Annotation](...)).
    let png_path = "\{root}/\{stamp}.png"
    let ok = self.frames[0].image.with_raw(fn(raw) {
      match raw.scaled_to_max_width(1920) {
        Some(scaled) =>
          scaled.with_raw(fn(s) { @ImageIO.cg_image_write_png(s, png_path) })
        None => @ImageIO.cg_image_write_png(raw, png_path)
      }
    })
    annotate_session_seq.val = annotate_session_seq.val + 1UL
    self.teardown()
    self.clear_active_if_self()
    if ok {
      push_native_event(5, 0, 0, png_path)
    } else {
      push_native_event(6, 0, 0, "")
    }
    return
  }

  // Multi-keyframe session -> folder with frame-NN.png + contact-sheet.png + Markdown timeline.
  let fm = @Foundation.NSFileManager::default()
  let mut dir_path = "\{root}/\{stamp}"
  for suffix in 1..<100 {
    if !fm.file_exists_at_path(dir_path) {
      break
    }
    dir_path = "\{root}/\{stamp}-\{suffix}"
  }
  if !ensure_dir(dir_path) {
    self.cancel_session()
    return
  }

  let sheet_path = "\{dir_path}/contact-sheet.png"
  let sheet_ok = match render_contact_sheet(self.frames[:]) {
    Some(sheet) =>
      sheet.with_raw(fn(s) { @ImageIO.cg_image_write_png(s, sheet_path) })
    None => false
  }

  let md = StringBuilder()
  if sheet_ok {
    md.write_string("Contact sheet: \{sheet_path}\n")
  }
  for i, frame in self.frames {
    let fpath = "\{dir_path}/frame-\{format_two_digits(i + 1)}.png"
    let ok = frame.image.with_raw(fn(raw) {
      match raw.scaled_to_max_width(1440) {
        Some(scaled) =>
          scaled.with_raw(fn(s) { @ImageIO.cg_image_write_png(s, fpath) })
        None => @ImageIO.cg_image_write_png(raw, fpath)
      }
    })
    if ok {
      let tstr = format_time(frame.elapsed_sec)
      md.write_string("- #\{i + 1} (\{tstr}) [\{frame.label}] — \{fpath}\n")
    }
  }

  let payload = md.to_string().trim(chars="\n\r").to_owned()
  annotate_session_seq.val = annotate_session_seq.val + 1UL
  self.teardown()
  self.clear_active_if_self()
  if !payload.is_empty() {
    push_native_event(5, 0, 0, payload)
  } else {
    push_native_event(6, 0, 0, "")
  }
}

///|
fn AnnotateSession::finish_and_export(self : AnnotateSession) -> Unit {
  if self.finishing || self.seq != annotate_session_seq.val {
    return
  }
  self.finishing = true
  if self.drawing {
    // Commit in-progress stroke without launching a duplicate async capture.
    self.drawing = false
    self.push_active_stroke()
    self.dirty_since_last_frame = true
    self.invalidate_canvas()
  }
  let need_final = self.frames.is_empty() || self.dirty_since_last_frame
  if need_final {
    let lbl = if self.strokes.length() > 0 { "marked" } else { "end" }
    self.capture_keyframe(
      lbl,
      has_click=false,
      click_pt=zero_point(),
      only_if_scene_chg=false,
      force=true,
      completion=Some(fn() { self.do_export() }),
    )
  } else {
    self.do_export()
  }
}

///|
fn AnnotateSession::handle_flags_changed(
  self : AnnotateSession,
  ev : @AppKit.NSEvent,
) -> Unit {
  if self.finishing || self.canvas_view is None {
    return
  }
  let mods = ev.modifier_flags() &
    @AppKit.NSEventModifierFlags::device_independent_flags_mask()
  let opt_held = mods.contains(@AppKit.NSEventModifierFlags::option())
  let other_held = mods.contains(@AppKit.NSEventModifierFlags::command()) ||
    mods.contains(@AppKit.NSEventModifierFlags::control())
  let next_opt = opt_held && !other_held
  if next_opt == self.option_held {
    return
  }
  self.option_held = next_opt
  if !self.option_held && self.drawing {
    self.finish_active_stroke()
  }
  self.sync_interactive_state()
}

///|
fn AnnotateSession::handle_shortcut_key_down(
  self : AnnotateSession,
  down : Bool,
) -> Unit {
  if self.finishing {
    return
  }
  if !down {
    self.armed_for_stop = true
    return
  }
  if self.armed_for_stop ||
    @CoreFoundation.cf_absolute_time_get_current() - self.start_time >= 0.20 {
    self.finish_and_export()
  }
}

///|
fn AnnotateSession::draw_canvas(
  self : AnnotateSession,
  view : @AppKit.NSView,
) -> Unit {
  let ctx = match @AppKit.NSGraphicsContext::current_context() {
    Some(ns_ctx) => ns_ctx.cg_context()
    None => return
  }
  if @Objc2Runtime.cftype_is_null(ctx.as_cftype()) {
    return
  }
  let bounds = view.bounds()
  match self.frozen {
    Some(frozen_img) =>
      frozen_img.with_raw(fn(img) {
        @CoreGraphics.cg_context_draw_image(Some(ctx), bounds, Some(img))
      })
    None => @CoreGraphics.cg_context_clear_rect(Some(ctx), bounds)
  }

  // Subtle coral frame border indicating live recording (brighter when drawing).
  let highlighted = self.option_held || self.frozen is Some(_)
  ctx.with_gstate(fn() {
    @CoreGraphics.cg_context_set_rgb_stroke_color(
      Some(ctx),
      1.0,
      0.27,
      0.23,
      if highlighted {
        0.78
      } else {
        0.42
      },
    )
    @CoreGraphics.cg_context_set_line_width(
      Some(ctx),
      if highlighted {
        4.0
      } else {
        3.0
      },
    )
    @CoreGraphics.cg_context_stroke_rect(Some(ctx), bounds)
  })

  // Active click ripples (fade over 0.45s).
  let now = @CoreFoundation.cf_absolute_time_get_current()
  let mut write_idx = 0
  for i in 0..<self.ripples.length() {
    let rip = self.ripples[i]
    let age = now - rip.at
    if age < 0.45 {
      let prog = age / 0.45
      let alpha = (1.0 - prog) * 0.85
      draw_click_marker(ctx, rip.pt, prog, alpha)
      self.ripples[write_idx] = rip
      write_idx += 1
    }
  }
  while self.ripples.length() > write_idx {
    ignore(self.ripples.pop())
  }

  if self.frozen is Some(_) {
    // While explicitly frozen, keep strokes persistent until unfreeze/Clear.
    for stroke in self.strokes {
      draw_stroke(ctx, stroke, 1.0)
    }
  } else {
    // Live mode: hold lifted strokes for 650ms, then fade smoothly over 650ms.
    let mut keep = 0
    for i in 0..<self.strokes.length() {
      let stroke = self.strokes[i]
      let alpha = stroke_alpha(now - stroke.ended_at)
      if alpha > 0.01 {
        draw_stroke(ctx, stroke, alpha)
        self.strokes[keep] = stroke
        keep += 1
      }
    }
    while self.strokes.length() > keep {
      ignore(self.strokes.pop())
    }
  }
  if self.drawing {
    match self.active_stroke {
      Some(active) => draw_stroke(ctx, active, 1.0)
      None => ()
    }
  }
}

///|
fn draw_hud_pill_button(
  rect : @CoreFoundation.CGRect,
  title : String,
  active : Bool,
) -> Unit {
  if active {
    let r = rect.size.height * 0.5
    let p = @AppKit.NSBezierPath::bezier_path_with_rounded_rect(
      rect,
      x_radius=r,
      y_radius=r,
    )
    @AppKit.NSColor::color_with_srgb_red(1.0, green=1.0, blue=1.0, alpha=0.10).set_fill()
    p.fill()
  }
  let fg = if active {
    @AppKit.NSColor::color_with_srgb_red(
      242.0 / 255.0,
      green=242.0 / 255.0,
      blue=240.0 / 255.0,
      alpha=1.0,
    )
  } else {
    @AppKit.NSColor::color_with_srgb_red(
      190.0 / 255.0,
      green=190.0 / 255.0,
      blue=186.0 / 255.0,
      alpha=1.0,
    )
  }
  let attrs = make_text_attrs(
    @AppKit.NSFont::system_font_of_size_weight(
      12.0,
      @AppKit.ns_font_weight_medium(),
    ),
    fg,
  )
  let sz = @AppKit.ns_string_size_with_attributes(title, Some(attrs))
  @AppKit.ns_string_draw_at_point_with_attributes(
    title,
    @CoreFoundation.CGPoint::new(
      rect.origin.x + (rect.size.width - sz.width) * 0.5,
      rect.origin.y + (rect.size.height - sz.height) * 0.5,
    ),
    Some(attrs),
  )
}

///|
fn AnnotateSession::draw_hud(
  self : AnnotateSession,
  view : @AppKit.NSView,
) -> Unit {
  let b = view.bounds()
  let radius = (b.size.height - 1.0) * 0.5
  let bg = @AppKit.NSBezierPath::bezier_path_with_rounded_rect(
    rect_inset(b, 0.5, 0.5),
    x_radius=radius,
    y_radius=radius,
  )
  @AppKit.NSColor::color_with_srgb_red(
    28.0 / 255.0,
    green=28.0 / 255.0,
    blue=30.0 / 255.0,
    alpha=0.96,
  ).set_fill()
  bg.fill()
  @AppKit.NSColor::color_with_srgb_red(1.0, green=1.0, blue=1.0, alpha=0.10).set_stroke()
  bg.set_line_width(1.0)
  bg.stroke()

  // Monospaced timer + frame count
  let tbuf = format_time(self.hud_elapsed)
  let status = if self.hud_frame_count == 1 {
    "\{tbuf} · 1 frame"
  } else {
    "\{tbuf} · \{self.hud_frame_count} frames"
  }
  let status_attrs = make_text_attrs(
    @AppKit.NSFont::monospaced_digit_system_font_of_size(
      12.0,
      weight=@AppKit.ns_font_weight_medium(),
    ),
    @AppKit.NSColor::color_with_srgb_red(
      242.0 / 255.0,
      green=242.0 / 255.0,
      blue=240.0 / 255.0,
      alpha=0.95,
    ),
  )
  let ssz = @AppKit.ns_string_size_with_attributes(status, Some(status_attrs))
  @AppKit.ns_string_draw_at_point_with_attributes(
    status,
    @CoreFoundation.CGPoint::new(20.0, (b.size.height - ssz.height) * 0.5),
    Some(status_attrs),
  )

  // Right-aligned unified Graphite controls
  let bh = 22.0
  let by = (b.size.height - bh) * 0.5
  let mut x = b.size.width - 14.0

  // Quiet × close glyph matching drafting/drawer cards
  x -= 18.0
  self.btn_cancel = @CoreFoundation.CGRect::new(x, by, 18.0, bh)
  let x_attrs = make_text_attrs(
    @AppKit.NSFont::system_font_of_size_weight(
      14.0,
      @AppKit.ns_font_weight_regular(),
    ),
    @AppKit.NSColor::color_with_srgb_red(
      142.0 / 255.0,
      green=142.0 / 255.0,
      blue=147.0 / 255.0,
      alpha=1.0,
    ),
  )
  let xsz = @AppKit.ns_string_size_with_attributes("×", Some(x_attrs))
  @AppKit.ns_string_draw_at_point_with_attributes(
    "×",
    @CoreFoundation.CGPoint::new(
      self.btn_cancel.origin.x + (self.btn_cancel.size.width - xsz.width) * 0.5,
      self.btn_cancel.origin.y +
      (self.btn_cancel.size.height - xsz.height) * 0.5,
    ),
    Some(x_attrs),
  )

  // Keycap + label Done hint ([⇧⌘S] Done)
  x -= 8.0 + 74.0
  self.btn_done = @CoreFoundation.CGRect::new(x, by, 74.0, bh)
  let cap = @CoreFoundation.CGRect::new(x, by + 1.0, 36.0, 20.0)
  let cap_attrs = make_text_attrs(
    @AppKit.NSFont::system_font_of_size_weight(
      11.0,
      @AppKit.ns_font_weight_medium(),
    ),
    @AppKit.NSColor::color_with_srgb_red(
      142.0 / 255.0,
      green=142.0 / 255.0,
      blue=138.0 / 255.0,
      alpha=1.0,
    ),
  )
  let csz = @AppKit.ns_string_size_with_attributes("⇧⌘S", Some(cap_attrs))
  @AppKit.ns_string_draw_at_point_with_attributes(
    "⇧⌘S",
    @CoreFoundation.CGPoint::new(
      cap.origin.x + (cap.size.width - csz.width) * 0.5,
      cap.origin.y + (cap.size.height - csz.height) * 0.5,
    ),
    Some(cap_attrs),
  )
  let done_attrs = make_text_attrs(
    @AppKit.NSFont::system_font_of_size_weight(
      12.0,
      @AppKit.ns_font_weight_medium(),
    ),
    @AppKit.NSColor::color_with_srgb_red(
      242.0 / 255.0,
      green=242.0 / 255.0,
      blue=240.0 / 255.0,
      alpha=0.95,
    ),
  )
  let dsz = @AppKit.ns_string_size_with_attributes("Done", Some(done_attrs))
  @AppKit.ns_string_draw_at_point_with_attributes(
    "Done",
    @CoreFoundation.CGPoint::new(
      cap.origin.x + cap.size.width + 6.0,
      by + (bh - dsz.height) * 0.5,
    ),
    Some(done_attrs),
  )

  // Freeze toggle + ⌥ Draw quasimode indicator
  x -= 14.0 + 60.0
  self.btn_freeze = @CoreFoundation.CGRect::new(x, by, 60.0, bh)
  draw_hud_pill_button(self.btn_freeze, "Freeze", self.hud_freeze_on)

  x -= 2.0 + 64.0
  let draw_hint = @CoreFoundation.CGRect::new(x, by, 64.0, bh)
  draw_hud_pill_button(draw_hint, "⌥ Draw", self.hud_draw_active)

  if self.hud_has_strokes {
    x -= 2.0 + 50.0
    self.btn_clear = @CoreFoundation.CGRect::new(x, by, 50.0, bh)
    draw_hud_pill_button(self.btn_clear, "Clear", false)
  } else {
    self.btn_clear = zero_rect()
  }
}

///|
fn build_canvas_view(
  sess : AnnotateSession,
  frame : @CoreFoundation.CGRect,
) -> @AppKit.NSView {
  let decl = @AppKit.NSView::subclass_anonymous()
    |> @AppKit.NSResponder::on_accepts_first_responder(fn(_me) { true })
    |> @AppKit.NSView::on_accepts_first_mouse(fn(_me, _ev) { true })
    |> @AppKit.NSResponder::on_mouse_down(fn(me, ev) {
      if sess.seq != annotate_session_seq.val || sess.finishing {
        return
      }
      let view = @AppKit.NSView::from_object(me.as_object())
      let pt = view.convert_point_from_view(ev.location_in_window())
      let shift_held = ev
        .modifier_flags()
        .contains(@AppKit.NSEventModifierFlags::shift())
      let kind : StrokeKind = if sess.arrow_mode || shift_held {
        Arrow
      } else {
        Pen
      }
      sess.active_stroke = Some({ kind, pts: [pt], ended_at: 0.0, })
      sess.drawing = true
      view.set_needs_display(true)
    })
    |> @AppKit.NSResponder::on_mouse_dragged(fn(me, ev) {
      if sess.seq != annotate_session_seq.val || sess.finishing || !sess.drawing {
        return
      }
      let view = @AppKit.NSView::from_object(me.as_object())
      let pt = view.convert_point_from_view(ev.location_in_window())
      match sess.active_stroke {
        Some(active) => {
          match active.kind {
            Arrow =>
              if active.pts.length() <= 1 {
                active.pts.push(pt)
              } else {
                active.pts[active.pts.length() - 1] = pt
              }
            Pen => {
              let n = active.pts.length()
              if n > 0 {
                let prev = active.pts[n - 1]
                if @math.hypot(pt.x - prev.x, pt.y - prev.y) < 1.5 {
                  return
                }
              }
              active.pts.push(pt)
            }
          }
          view.set_needs_display(true)
        }
        None => ()
      }
    })
    |> @AppKit.NSResponder::on_mouse_up(fn(_me, _ev) {
      if sess.seq != annotate_session_seq.val || sess.finishing || !sess.drawing {
        return
      }
      sess.drawing = false
      sess.push_active_stroke()
      sess.invalidate_canvas()
      sess.on_stroke_end()
    })
    |> @AppKit.NSResponder::on_key_down(fn(_me, ev) {
      if sess.seq != annotate_session_seq.val || sess.finishing {
        return
      }
      let code = ev.key_code().to_int()
      let flags = ev.modifier_flags() &
        @AppKit.NSEventModifierFlags::device_independent_flags_mask()
      if code == key_escape {
        // Esc exits Freeze back to live click-through, or cancels
        if sess.frozen is Some(_) {
          sess.freeze_gen += 1UL
          sess.freeze_pending = false
          sess.set_frozen_image(None)
          sess.sync_interactive_state()
        } else {
          sess.cancel_session()
        }
        return
      }
      if code == key_return || code == key_kp_enter {
        // Return finishes & saves
        sess.finish_and_export()
        return
      }
      if code == key_z &&
        flags.contains(@AppKit.NSEventModifierFlags::command()) {
        sess.undo_stroke()
        return
      }
      if code == 0 && flags.bits() == 0L {
        sess.arrow_mode = !sess.arrow_mode
        sess.invalidate_canvas()
        return
      }
      if code == key_c && flags.bits() == 0L {
        sess.clear_strokes()
        return
      }
    })
    |> @AppKit.NSView::on_draw_rect(fn(me, _dirty) { sess.draw_canvas(me) })
  match
    decl.instance_with(fn(o) {
      Some(@AppKit.NSView::from_object(o).init_with_frame(frame).as_object())
    }) {
    Some(obj) => @AppKit.NSView::from_object(obj)
    None => @AppKit.NSView::with_frame(frame)
  }
}

///|
fn build_hud_view(
  sess : AnnotateSession,
  frame : @CoreFoundation.CGRect,
) -> @AppKit.NSView {
  let decl = @AppKit.NSView::subclass_anonymous()
    |> @AppKit.NSView::on_accepts_first_mouse(fn(_me, _ev) { true })
    |> @AppKit.NSView::on_draw_rect(fn(me, _dirty) { sess.draw_hud(me) })
    |> @AppKit.NSResponder::on_mouse_down(fn(me, ev) {
      if sess.seq != annotate_session_seq.val || sess.finishing {
        return
      }
      let view = @AppKit.NSView::from_object(me.as_object())
      let pt = view.convert_point_from_view(ev.location_in_window())
      if rect_contains(sess.btn_done, pt) {
        sess.finish_and_export()
      } else if rect_contains(sess.btn_cancel, pt) {
        sess.cancel_session()
      } else if rect_contains(sess.btn_freeze, pt) {
        sess.freeze_gen += 1UL
        if sess.frozen is Some(_) {
          sess.freeze_pending = false
          sess.set_frozen_image(None)
          sess.sync_interactive_state()
        } else if !sess.freeze_pending {
          let gen = sess.freeze_gen
          sess.freeze_pending = true
          sess.grab_display_frame(fn(raw_opt) {
            if sess.seq != annotate_session_seq.val {
              return
            }
            if sess.freeze_gen == gen {
              sess.freeze_pending = false
            }
            match raw_opt {
              Some(raw) if !sess.finishing &&
                sess.freeze_gen == gen &&
                sess.canvas_view is Some(_) => {
                sess.set_frozen_image(Some(raw))
                sess.sync_interactive_state()
              }
              _ => ()
            }
          })
        }
      } else if !rect_is_empty(sess.btn_clear) &&
        rect_contains(sess.btn_clear, pt) {
        sess.clear_strokes()
        sess.sync_interactive_state()
      }
    })
  match
    decl.instance_with(fn(o) {
      Some(@AppKit.NSView::from_object(o).init_with_frame(frame).as_object())
    }) {
    Some(obj) => @AppKit.NSView::from_object(obj)
    None => @AppKit.NSView::with_frame(frame)
  }
}

///|
fn annotate_begin_impl() -> Unit {
  @Dispatch.DispatchQueue::async_main(fn() {
    match active_annotate_session.val {
      Some(prev) => {
        prev.teardown()
        active_annotate_session.val = None
      }
      None => ()
    }
    annotate_session_seq.val = annotate_session_seq.val + 1UL
    let seq = annotate_session_seq.val

    if !@CoreGraphics.cg_preflight_screen_capture_access() {
      ignore(@CoreGraphics.cg_request_screen_capture_access())
      push_native_event(7, 0, 0, "Enable Screen Recording in Settings")
      return
    }

    let screen = match @AppKit.NSScreen::screen_for_mouse() {
      Some(s) => s
      None => {
        push_native_event(7, 0, 0, "No active display")
        return
      }
    }

    let screen_frame = screen.frame()
    let raw_scale = screen.backing_scale_factor()
    let scale = if raw_scale > 0.0 { raw_scale } else { 2.0 }
    let display_id = screen.display_id().unwrap_or(0U)
    let start_time = @CoreFoundation.cf_absolute_time_get_current()

    let sess : AnnotateSession = {
      seq,
      display_id,
      screen_frame,
      scale,
      start_time,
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
      strokes: [],
      active_stroke: None,
      drawing: false,
      arrow_mode: false,
      ripples: [],
      hud_elapsed: 0.0,
      hud_frame_count: 0,
      hud_draw_active: false,
      hud_freeze_on: false,
      hud_has_strokes: false,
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

    // 1. Fullscreen transparent click-through overlay
    let overlay = @AppKit.NSPanel::create_overlay(
      screen_frame,
      level=@AppKit.NS_WINDOW_LEVEL_SCREEN_SAVER,
      key_behavior=@AppKit.OverlayKeyBehavior::KeyWhenInteractive,
      ignores_mouse_events=true,
      movable_by_background=false,
      all_spaces=true,
      has_shadow=false,
    )
    let local_bounds = @CoreFoundation.CGRect::new(
      0.0,
      0.0,
      screen_frame.size.width,
      screen_frame.size.height,
    )
    let canvas = build_canvas_view(sess, local_bounds)
    let overlay_win = overlay.as_nswindow()
    overlay_win.set_content_view(Some(canvas))
    sess.overlay_panel = Some(overlay)
    sess.canvas_view = Some(canvas)
    overlay_win.set_frame_display_animate(screen_frame, true, false)
    overlay_win.order_front_regardless()

    // 2. Floating non-activating HUD pill at bottom-center
    let hud_w = 436.0
    let hud_h = 40.0
    let gm = hud_glow_margin
    let vf = screen.visible_frame()
    let hud_frame = @CoreFoundation.CGRect::new(
      vf.origin.x + (vf.size.width - hud_w) * 0.5 - gm,
      vf.origin.y + 32.0 - gm,
      hud_w + 2.0 * gm,
      hud_h + 2.0 * gm,
    )
    let hud_panel = @AppKit.NSPanel::create_overlay(
      hud_frame,
      level=@AppKit.NS_WINDOW_LEVEL_SCREEN_SAVER + 1L,
      key_behavior=@AppKit.OverlayKeyBehavior::NeverKey,
      ignores_mouse_events=false,
      movable_by_background=true,
      all_spaces=true,
      has_shadow=false,
    )
    let host_frame = @CoreFoundation.CGRect::new(
      0.0,
      0.0,
      hud_w + 2.0 * gm,
      hud_h + 2.0 * gm,
    )
    let hud_host = @AppKit.NSView::with_frame(host_frame)
    hud_host.set_wants_layer(true)
    let pill = @CoreFoundation.CGRect::new(gm, gm, hud_w, hud_h)
    let (glow, glow_mask) = make_hud_glow(hud_host.bounds(), pill)
    match hud_host.layer() {
      Some(host_layer) => host_layer.add_sublayer(glow.as_calayer())
      None => ()
    }
    let hud = build_hud_view(sess, pill)
    hud_host.add_subview(hud)
    let hud_win = hud_panel.as_nswindow()
    hud_win.set_content_view(Some(hud_host))
    sess.hud_panel = Some(hud_panel)
    sess.hud_view = Some(hud)
    sess.hud_glow = Some(glow)
    sess.hud_glow_mask = Some(glow_mask)
    hud_win.set_frame_display_animate(hud_frame, true, false)
    hud_win.order_front_regardless()

    // 3. Global & local NSEvent monitors (RAII Subscriptions)
    sess.monitors.push(
      @AppKit.NSEvent::on_global_events(
        @AppKit.NSEventMask::left_mouse_down(),
        fn(_ev) {
          if seq != annotate_session_seq.val || sess.finishing {
            return
          }
          let m = @AppKit.NSEvent::mouse_location()
          if !rect_contains(sess.screen_frame, m) {
            return
          }
          match sess.hud_panel {
            Some(hp) => {
              let pill_rect = rect_inset(
                hp.as_nswindow().frame(),
                hud_glow_margin,
                hud_glow_margin,
              )
              if rect_contains(pill_rect, m) {
                return
              }
            }
            None => ()
          }
          let local_pt = @CoreFoundation.CGPoint::new(
            m.x - sess.screen_frame.origin.x,
            m.y - sess.screen_frame.origin.y,
          )
          sess.add_ripple_at(local_pt)
          sess.dirty_since_last_frame = true
          // Wait 120ms so the clicked UI reacts before grabbing the frame.
          @Dispatch.DispatchQueue::after_ms_main(120L, fn() {
            if seq != annotate_session_seq.val || sess.finishing {
              return
            }
            sess.capture_keyframe(
              "clicked",
              has_click=true,
              click_pt=local_pt,
              only_if_scene_chg=false,
              force=false,
              completion=None,
            )
          })
        },
      ),
    )

    sess.monitors.push(
      @AppKit.NSEvent::on_global_events(@AppKit.NSEventMask::flags_changed(), fn(
        ev,
      ) {
        if seq == annotate_session_seq.val {
          sess.handle_flags_changed(ev)
        }
      }),
    )
    sess.monitors.push(
      @AppKit.NSEvent::on_local_events(@AppKit.NSEventMask::flags_changed(), fn(
        ev,
      ) {
        if seq == annotate_session_seq.val {
          sess.handle_flags_changed(ev)
        }
        Some(ev)
      }),
    )
    sess.monitors.push(
      @AppKit.NSEvent::on_global_events(@AppKit.NSEventMask::key_down(), fn(
        ev,
      ) {
        if seq == annotate_session_seq.val &&
          !sess.finishing &&
          ev.key_code().to_int() == key_escape {
          sess.cancel_session()
        }
      }),
    )
    sess.monitors.push(
      @AppKit.NSEvent::on_local_events(@AppKit.NSEventMask::key_down(), fn(ev) {
        if seq == annotate_session_seq.val &&
          ev.key_code().to_int() == key_escape {
          if !sess.finishing {
            if sess.frozen is Some(_) {
              sess.freeze_gen += 1UL
              sess.freeze_pending = false
              sess.set_frozen_image(None)
              sess.sync_interactive_state()
            } else {
              sess.cancel_session()
            }
          }
          return None
        }
        Some(ev)
      }),
    )

    // 4. 40 Hz UI tick (ink fade + ripple fade + HUD timer + aurora glow)
    sess.tick_timer = Some(
      @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
        0.025,
        true,
        block=fn(_t) {
          if seq != annotate_session_seq.val || sess.hud_view is None {
            return
          }
          sess.hud_elapsed = @CoreFoundation.cf_absolute_time_get_current() -
            sess.start_time
          let fading_ink = sess.strokes.length() > 0 && sess.frozen is None
          if fading_ink || sess.ripples.length() > 0 {
            sess.invalidate_canvas()
          }
          sess.hud_has_strokes = sess.strokes.length() > 0
          sess.invalidate_hud()
          match (sess.hud_glow, sess.hud_glow_mask) {
            (Some(gl), Some(mask)) => {
              let target = hud_voice_amp(sp_speech_level())
              let tau = if target > sess.hud_voice { 60.0 } else { 180.0 }
              sess.hud_voice += (target - sess.hud_voice) *
                (1.0 - @math.exp(-25.0 / tau))
              let l = sess.hud_voice
              @QuartzCore.CATransaction::without_actions(fn() {
                gl.as_calayer().set_opacity(0.18 + (0.55 - 0.18) * l)
                mask.as_calayer().set_shadow_radius(12.0 + (26.0 - 12.0) * l)
              })
            }
            _ => ()
          }
        },
      ),
    )

    // 0.85s scene-change poll
    sess.scene_timer = Some(
      @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
        0.85,
        true,
        block=fn(_t) {
          if seq != annotate_session_seq.val || sess.finishing {
            return
          }
          sess.capture_keyframe(
            "scene change",
            has_click=false,
            click_pt=zero_point(),
            only_if_scene_chg=true,
            force=false,
            completion=None,
          )
        },
      ),
    )

    active_annotate_session.val = Some(sess)

    // Capture initial [start] keyframe immediately.
    sess.capture_keyframe(
      "start",
      has_click=false,
      click_pt=zero_point(),
      only_if_scene_chg=false,
      force=true,
      completion=None,
    )
  })
}

///|
fn annotate_key_impl(down : Bool) -> Unit {
  @Dispatch.DispatchQueue::async_main(fn() {
    match active_annotate_session.val {
      Some(sess) => sess.handle_shortcut_key_down(down)
      None => ()
    }
  })
}

///|
fn annotate_end_impl() -> Unit {
  @Dispatch.DispatchQueue::async_main(fn() {
    annotate_session_seq.val = annotate_session_seq.val + 1UL
    match active_annotate_session.val {
      Some(sess) => {
        sess.teardown()
        active_annotate_session.val = None
      }
      None => ()
    }
  })
}
