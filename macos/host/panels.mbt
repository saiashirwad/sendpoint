///|
/// Floating Graphite card window hosting `@ui.card_app`.

///|
fn make_card_backdrop(
  width : Double,
  height : Double,
  opacity : Double,
  offscreen~ : Bool,
) -> (@AppKit.NSView, @AppKit.NSVisualEffectView?, @AppKit.NSView) {
  let bounds = @CoreFoundation.CGRect::new(0.0, 0.0, width, height)
  let radius = panel_corner_radius(height)
  let curve = @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous")
  let sizable = @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
    @AppKit.NSAutoresizingMaskOptions::view_height_sizable()

  // Outer container carries the card drop shadow (masks_to_bounds=false).
  let cv = @AppKit.NSView::with_frame(bounds)
  cv.set_wants_layer(true)
  cv.set_corner_radius(radius, masks_to_bounds=false)
  if cv.layer() is Some(layer) {
    layer.set_corner_curve(curve)
  }

  // On-screen dark frosted glass (`NSVisualEffectView`) behind a Graphite tint.
  let vev : @AppKit.NSVisualEffectView? = if offscreen {
    None
  } else {
    let v = @AppKit.NSVisualEffectView::alloc().init_with_frame(bounds)
    v.set_material(@AppKit.NSVisualEffectMaterial::hud_window())
    v.set_blending_mode(@AppKit.NSVisualEffectBlendingMode::behind_window())
    v.set_state(@AppKit.NSVisualEffectState::active())
    let vv = v.as_nsview()
    vv.set_autoresizing_mask(sizable)
    vv.set_corner_radius(radius, masks_to_bounds=true)
    vv.set_clips_to_bounds(true)
    if vv.layer() is Some(layer) {
      layer.set_corner_curve(curve)
    }
    cv.add_subview(vv)
    Some(v)
  }

  // Graphite wash + subtle glass rim highlight.
  let tint = @AppKit.NSView::with_frame(bounds)
  tint.set_autoresizing_mask(sizable)
  tint.set_corner_radius(radius, masks_to_bounds=true)
  tint.set_clips_to_bounds(true)
  set_graphite_background(tint, opacity, offscreen~)
  if tint.layer() is Some(layer) {
    layer.set_corner_curve(curve)
    layer.set_border_width(1.0)
    layer.set_border_color(
      Some(
        @AppKit.NSColor::color_with_srgb_red(
          1.0,
          green=1.0,
          blue=1.0,
          alpha=if offscreen { 0.07 } else { 0.11 },
        ).cg_color(),
      ),
    )
  }
  cv.add_subview(tint)
  (cv, vev, tint)
}

///|
fn set_graphite_background(
  cv : @AppKit.NSView,
  opacity : Double,
  offscreen~ : Bool,
) -> Unit {
  let alpha = if offscreen { opacity } else { (opacity * 0.74).min(0.92) }
  cv.set_background_rgba(28.0 / 255.0, 28.0 / 255.0, 30.0 / 255.0, alpha)
}

///|
fn style_floating_panel(
  win : @AppKit.NSWindow,
  width : Double,
  height : Double,
  opacity : Double,
  offscreen~ : Bool,
  ignores_mouse~ : Bool,
  movable~ : Bool,
) -> (
  @AppKit.NSView,
  @AppKit.NSVisualEffectView?,
  @AppKit.NSView,
  @AppKit.NSView,
) {
  win.set_level(3L) // NSFloatingWindowLevel
  win.set_collection_behavior(
    @AppKit.NSWindowCollectionBehavior::can_join_all_spaces() |
    @AppKit.NSWindowCollectionBehavior::full_screen_auxiliary(),
  )
  win.set_opaque(false)
  win.set_background_color(@AppKit.NSColor::clear_color())
  // The card backdrop casts its own shadow, which follows it during motion.
  win.set_has_shadow(false)
  win.set_hides_on_deactivate(false)
  win.set_released_when_closed(false)
  win.set_animation_behavior(@AppKit.NSWindowAnimationBehavior::none())
  win.set_movable_by_window_background(false)
  win.set_ignores_mouse_events(ignores_mouse)
  win
  .as_nsappearancecustomization()
  .set_appearance(
    @AppKit.NSAppearance::appearance_named("NSAppearanceNameDarkAqua"),
  )
  // The window is a clear canvas a little larger than the card. The card
  // is drawn inside it: a frosted graphite backdrop (with its own layer
  // shadow) and a rounded clip view that holds the UiNative root. The
  // canvas contentView filters `hitTest:` to `backdrop.frame()` so the
  // transparent margin outside the visible card is 100% click-through and
  // never draggable.
  let (backdrop, vev, tint) = make_card_backdrop(
    width,
    height,
    opacity,
    offscreen~,
  )
  let clip = @AppKit.NSView::with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, width, height),
  )
  clip.set_corner_radius(panel_corner_radius(height))
  if clip.layer() is Some(layer) {
    layer.set_corner_curve(
      @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
    )
  }
  let content = match
    (@AppKit.NSView::subclass_anonymous()
    |> @AppKit.NSView::on_hit_test(fn(me, pt) {
      let loc = match me.superview() {
        Some(sup) => me.convert_point_from_view(pt, view=sup)
        None => pt
      }
      if !point_in_rect(loc, backdrop.frame()) {
        return None
      }
      match clip.hit_test(loc) {
        Some(hit) => Some(hit)
        None => Some(me)
      }
    })
    |> @AppKit.NSResponder::on_mouse_down(fn(me, ev) {
      if !movable {
        return
      }
      let view = @AppKit.NSView::from_object(me.as_object())
      let loc = view.convert_point_from_view(ev.location_in_window())
      if point_in_rect(loc, backdrop.frame()) {
        if view.window() is Some(w) {
          w.perform_window_drag_with_event(ev)
        }
      }
    })).instance_with(fn(obj) {
      Some(
        @AppKit.NSView::from_object(obj)
        .init_with_frame(@CoreFoundation.CGRect::new(0.0, 0.0, width, height))
        .as_object(),
      )
    }) {
    Some(obj) => @AppKit.NSView::from_object(obj)
    None =>
      @AppKit.NSView::with_frame(
        @CoreFoundation.CGRect::new(0.0, 0.0, width, height),
      )
  }
  content.set_wants_layer(true)
  content.add_subview(backdrop)
  content.add_subview(clip)
  win.set_view(view=content)
  (backdrop, vev, tint, clip)
}

///|
fn create_card_panel(
  width : Double,
  height : Double,
  opacity : Double,
  offscreen~ : Bool,
  on_cancel~ : () -> Unit,
) -> (
  @AppKit.NSWindow,
  @AppKit.NSView,
  @AppKit.NSVisualEffectView?,
  @AppKit.NSView,
  @AppKit.NSView,
) {
  let base_decl = match @AppKit.NSPanel::static_class() {
    Some(sc) => @Objc2Runtime.ClassDecl::anonymous(superclass=sc)
    None => @Objc2Runtime.ClassDecl::anonymous()
  }
  let decl = base_decl
    |> @AppKit.NSWindow::on_can_become_key_window(fn(_w) { true })
    |> @AppKit.NSStandardKeyBindingResponding::on_cancel_operation(fn(
      _w,
      _sender,
    ) {
      if ql_is_visible() {
        ql_close_if_open()
      } else {
        on_cancel()
      }
    })
    |> d => {
      d.with_methods(fn(m) {
        m
        .add_bool_id("acceptsPreviewPanelControl:", fn(_me, _panel) { true })
        .add_void_id("beginPreviewPanelControl:", fn(_me, panel_opt) {
          if panel_opt is Some(o) {
            ql_begin_control(@QuickLookUI.QLPreviewPanel::from_object(o))
          }
        })
        .add_void_id("endPreviewPanelControl:", fn(_me, panel_opt) {
          if panel_opt is Some(o) {
            ql_end_control(@QuickLookUI.QLPreviewPanel::from_object(o))
          }
        })
      })
    }
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, width, height)
  let style = @AppKit.NSWindowStyleMask::borderless() |
    @AppKit.NSWindowStyleMask::nonactivating_panel()
  let panel = match
    decl.instance_with(fn(obj) {
      Some(
        @AppKit.NSPanel::from_object(obj)
        .init_with_content_rect(
          rect,
          style_mask=style,
          backing=@AppKit.NSBackingStoreType::buffered(),
          defer_=false,
        )
        .as_object(),
      )
    }) {
    Some(obj) => @AppKit.NSPanel::from_object(obj)
    None =>
      @AppKit.NSPanel::alloc().init_with_content_rect(
        rect,
        style_mask=style,
        backing=@AppKit.NSBackingStoreType::buffered(),
        defer_=false,
      )
  }
  let win = panel.as_nswindow()
  let (backdrop, vev, tint, clip) = style_floating_panel(
    win,
    width,
    height,
    opacity,
    offscreen~,
    ignores_mouse=false,
    movable=true,
  )
  (win, backdrop, vev, tint, clip)
}

///|
fn rect_of(f : @core.PanelFrame) -> @CoreFoundation.CGRect {
  @CoreFoundation.CGRect::new(f.x, f.y, f.w, f.h)
}

///|
fn point_in_rect(
  pt : @CoreFoundation.CGPoint,
  r : @CoreFoundation.CGRect,
) -> Bool {
  pt.x >= r.origin.x &&
  pt.x <= r.origin.x + r.size.width &&
  pt.y >= r.origin.y &&
  pt.y <= r.origin.y + r.size.height
}

///|
fn bottom_centre_frame(
  width : Double,
  height : Double,
) -> @CoreFoundation.CGRect {
  let mouse = @AppKit.NSEvent::mouse_location()
  let screens = @AppKit.NSScreen::screens()
  let mut target : @AppKit.NSScreen? = None
  for i in 0..<screens.len() {
    let sc_opt : @AppKit.NSScreen? = screens.get_as(i)
    if sc_opt is Some(sc) && point_in_rect(mouse, sc.frame()) {
      target = Some(sc)
      break
    }
  }
  let chosen = match target {
    Some(sc) => Some(sc)
    None => @AppKit.NSScreen::main_screen()
  }
  let vf = match chosen {
    Some(sc) => sc.visible_frame()
    None => @CoreFoundation.CGRect::new(0.0, 0.0, 1440.0, 900.0)
  }
  let x = vf.origin.x + (vf.size.width - width) * 0.5
  let y = vf.origin.y + 44.0
  @CoreFoundation.CGRect::new(x, y, width, height)
}

///|
priv struct ThumbEntry {
  container : @AppKit.NSView
  iv : @AppKit.NSImageView
  scrim : @AppKit.NSView
  last_path : Ref[String]
  hovered : Ref[Bool]
  selected : Ref[Bool]
  dimmed : Ref[Bool]
  track_sub : @Objc2Runtime.Subscription
}

///|
priv struct StripFadeEntry {
  sv : @AppKit.NSScrollView
  grad : @QuartzCore.CAGradientLayer
  sub : @Objc2Runtime.Subscription
}

///|
priv enum NotesScrollIntent {
  Idle
  SnapBottom(Int32)
  AnimateBottom(Int32)
  Clamp(Int32)
}

///|
pub struct Panels {
  priv card_win : @AppKit.NSWindow
  priv card_surface : @UiAppKit.AppKitSurface
  priv card_root : @UiNativeReconciler.MountedNativeRoot[
    Int32,
    @ui.CardModel,
    @ui.CardMsg,
  ]
  priv editors : Map[Int32, NoteEditor]
  priv pending_focus : Ref[Bool]
  priv pending_notes_scroll : Ref[NotesScrollIntent]
  priv thumbs : Map[Int32, ThumbEntry]
  priv strip_fades : Map[Int32, StripFadeEntry]
  priv mut preview_note_row : @AppKit.NSView?
  priv mut preview_label_tf : @AppKit.NSTextField?
  priv current_mode : Ref[@core.Mode]
  priv last_world : Ref[@core.World]
  priv emit : (@ui.Out) -> Unit
  priv on_meter_tick : (Double) -> Unit
  priv mut panel_key_monitor : @Foundation.NSObject?
  priv mut global_undo_monitor : @Foundation.NSObject?
  priv mut applied_opacity : Double
  priv mut card_w : Double
  priv mut card_h : Double
  priv mut card_visible : Bool
  priv offscreen : Bool
  priv timers : Timers
  priv mut pulse_phase : Double
  priv subs : Array[@Objc2Runtime.Subscription]
  /// Rounded graphite card body (layer shadow included).
  priv backdrop : @AppKit.NSView
  /// Optional behind-window frosted glass view inside `backdrop`.
  priv backdrop_vev : @AppKit.NSVisualEffectView?
  /// Translucent Graphite wash + rim border inside `backdrop`.
  priv backdrop_tint : @AppKit.NSView
  /// Rounded clip holding the UiNative root; tracks the backdrop.
  priv clip : @AppKit.NSView
  priv root_view : @AppKit.NSView?
  /// Size the UiNative tree is laid out at: the card's target size.
  priv layout_size : Ref[(Double, Double)]
  /// Active-stack note count of the last rendered world.
  priv mut note_count : Int32
  /// Active bottom margin between canvas bottom and card bottom.
  priv mut margin_bottom : Double
  priv mut canvas_w : Double
  priv mut canvas_h : Double
  /// Card rect currently on screen, in canvas coordinates, and its alpha.
  priv mut presented : @core.PanelFrame
  priv mut presented_alpha : Double
  /// Vsync-aligned frame driver (on screen) and a timer fallback (offscreen).
  priv mut display_link : @QuartzCore.CADisplayLink?
  priv mut link_running : Bool
  priv mut fallback_timer : @Foundation.NSTimer?
  priv mut last_tick_s : Double
  priv mut meter_accum_ms : Double
  /// Remaining card tweens; the first one runs from `tween_start_s`.
  priv tweens : Array[@core.Tween]
  priv mut tween_start_s : Double
  /// The running tweens end with the card leaving the screen.
  priv mut tween_exits : Bool
  /// Window is ordered in (true through an exit tween).
  priv mut on_screen : Bool
  priv mut hint_timer : @Foundation.NSTimer?
  /// Last `SetHintsVisible` sent: -1 unknown, 0 hidden, 1 shown.
  priv mut hints_state : Int32
  priv reduce_motion : Ref[Bool]
  priv mut reduce_motion_sent : Bool?
  priv mut unsubscribe_wakeup : () -> Unit
  /// Margin rail beside the selected text (on screen only).
  priv rail : SelectionRail?
  /// Aurora glow behind the recording capsule (on screen only): a flowing
  /// gradient masked by a pill whose soft shadow is the glow.
  priv mut glow_view : @AppKit.NSView?
  priv mut glow : @QuartzCore.CAGradientLayer?
  priv mut glow_mask : @QuartzCore.CAShapeLayer?
  priv mut glow_live : Bool
  /// Eased speech level shared by the glow and the rail halo.
  priv mut voice_level : Double
}

///|
/// Clear space around the capsule the glow may bleed into (inside
/// `canvas_margin`).
let glow_pad : Double = 64.0

///|
/// Clear canvas margin around the card: wide enough that the loudest glow
/// (shadow radius `glow_loud_radius`) fades out fully before the window edge.
let canvas_margin : Double = 72.0

///|
let glow_faint_opacity : Double = 0.42

///|
let glow_faint_radius : Double = 16.0

///|
/// Glow at full voice: a lush, responsive aurora halo around the capsule.
let glow_loud_opacity : Double = 0.90

///|
let glow_loud_radius : Double = 30.0

///|
fn panel_corner_radius(height : Double) -> Double {
  if height <= 44.0 {
    height / 2.0
  } else if height <= 88.0 {
    // Two- and three-line transcript capsule: soft, but no longer a full pill.
    20.0
  } else {
    14.0
  }
}

///|
/// Width of the compact "Pasted N notes  ⌘Z Undo" pill.
let paste_toast_width : Double = 280.0

///|
fn card_width_for_world(world : @core.World) -> Double {
  match world.mode {
    Notice(text, ..) =>
      (text.length().to_double() * 7.5 + 36.0).max(172.0).min(460.0)
    PasteToast(_, ..) => paste_toast_width.min(world.config.width)
    Drafting(_, queue_open=true, view=Capture) => 540.0
    Recording(_, ..) | Transcribing(_, ..) | AnnotateTranscribing(..) =>
      @ui.capsule_width
    VoicePreview(note, ..) => @ui.preview_capsule_size(note).0
    _ => world.config.width
  }
}

///|
/// Only interactive text/settings states steal key focus; passive voice and
/// toast states stay non-activating so the user's reading app keeps focus.
fn mode_needs_key(mode : @core.Mode) -> Bool {
  match mode {
    Drafting(_, ..) | VoiceSetup(_, ..) => true
    Idle
    | Recording(_, ..)
    | Transcribing(_, ..)
    | Annotating(..)
    | AnnotateTranscribing(..)
    | VoicePreview(_, ..)
    | PasteToast(_, ..)
    | Notice(_, ..) => false
  }
}

///|
fn card_height_for_world(world : @core.World) -> Double {
  match world.mode {
    Notice(_, ..) => return 36.0
    PasteToast(_, ..) => return 44.0
    Recording(_, ..) | Transcribing(_, ..) | AnnotateTranscribing(..) =>
      return @ui.capsule_height
    VoicePreview(note, ..) => return @ui.preview_capsule_size(note).1
    _ => ()
  }
  let pad = 16.0 + 13.0
  let gap = 12.0
  let footer = 24.0
  if world.mode.panel_view() == @core.Settings {
    return pad + 6.0 * 52.0 + 5.0 + gap + footer
  }
  let line_h = (world.config.font_size * 22.0 / 15.0).round()
  let (quote_row, body) = match world.mode {
    VoiceSetup(d, ..) =>
      (if d.quote.is_empty() { 0.0 } else { 24.0 + gap }, 64.0)
    Drafting(d, queue_open~, ..) => {
      let row = if !d.quote.is_empty() {
        24.0 + gap
      } else if !d.detached_quote.is_empty() {
        16.0 + gap
      } else {
        0.0
      }
      let q_sec = if queue_open {
        @ui.queue_section_height(world) + gap
      } else {
        0.0
      }
      (row + q_sec, (world.config.lines.to_double() * line_h).max(64.0))
    }
    _ => (0.0, (world.config.lines.to_double() * line_h).max(64.0))
  }
  pad + quote_row + body + gap + footer
}

///|
fn unbezel_field(cs : @UiAppKit.AppKitSurface, testid : String) -> Bool {
  guard cs.node_by_testid(testid) is Some(id) else { return false }
  guard cs.view_of(id) is Some(v) else { return false }
  let tf = @AppKit.NSTextField::from_object(v.as_object())
  tf.set_bezeled(false)
  tf.set_bordered(false)
  tf.set_draws_background(false)
  tf.set_maximum_number_of_lines(0L)
  tf.as_nscontrol().set_uses_single_line_mode(false)
  v.set_focus_ring_type(@AppKit.NSFocusRingType::none())
  true
}

///|
fn unbezel_drawer_fields(cs : @UiAppKit.AppKitSurface) -> Unit {
  let mut i : Int32 = 0
  while unbezel_field(cs, "stack-note-body-\{i}") {
    i += 1
  }
}

///|
fn update_strip_fade(
  sv : @AppKit.NSScrollView,
  grad : @QuartzCore.CAGradientLayer,
) -> Unit {
  let sv_view = sv.as_nsview()
  guard sv_view.ensure_layer() is Some(sv_layer) else { return }
  let sv_sz = sv_view.bounds().size
  if sv_sz.width <= 1.0 || sv_sz.height <= 1.0 {
    return
  }
  let clip_bounds = sv.content_view().as_nsview().bounds()
  let doc_w = match sv.document_view() {
    Some(doc) => doc.frame().size.width
    None => 0.0
  }
  let fade_left = clip_bounds.origin.x > 2.0
  let fade_right = clip_bounds.origin.x + clip_bounds.size.width < doc_w - 2.0
  @QuartzCore.CATransaction::without_actions(fn() {
    if !fade_left && !fade_right {
      sv_layer.set_mask(None)
      return
    }
    let fade_frac = (26.0 / sv_sz.width).min(0.18).max(0.02)
    let left_a = if fade_left { 0.0 } else { 1.0 }
    let right_a = if fade_right { 0.0 } else { 1.0 }
    grad.as_calayer().set_frame_rect(0.0, 0.0, sv_sz.width, sv_sz.height)
    grad.set_start_point(@CoreFoundation.CGPoint::new(0.0, 0.5))
    grad.set_end_point(@CoreFoundation.CGPoint::new(1.0, 0.5))
    grad.set_colors_rgba([
      (1.0, 1.0, 1.0, left_a),
      (1.0, 1.0, 1.0, 1.0),
      (1.0, 1.0, 1.0, 1.0),
      (1.0, 1.0, 1.0, right_a),
    ])
    grad.set_location_stops([0.0, fade_frac, 1.0 - fade_frac, 1.0])
    sv_layer.set_mask(Some(grad.as_calayer()))
  })
}

///|
fn sync_filmstrip_scrollers(
  cs : @UiAppKit.AppKitSurface,
  strip_fades : Map[Int32, StripFadeEntry],
) -> Unit {
  if cs.node_by_testid("stack-notes-scroll") is Some(notes_id) {
    if cs.view_of(notes_id) is Some(v) &&
      @AppKit.NSScrollView::cast(v) is Some(sv) {
      sv.set_scroller_style(@AppKit.NSScrollerStyle::overlay())
    }
  }
  let stale : Array[Int32] = []
  for id, _ in strip_fades {
    if cs.view_of(id) is None {
      stale.push(id)
    }
  }
  for id in stale {
    if strip_fades.get(id) is Some(entry) {
      entry.sub.cancel()
      strip_fades.remove(id)
    }
  }
  let mut i : Int32 = 0
  while cs.node_by_testid("stack-note-\{i}") is Some(_) {
    if cs.node_by_testid("stack-note-strip-\{i}") is Some(id) {
      if cs.view_of(id) is Some(v) && @AppKit.NSScrollView::cast(v) is Some(sv) {
        sv.set_scroller_style(@AppKit.NSScrollerStyle::overlay())
        if sv.horizontal_scroller() is Some(hs) {
          hs.as_nsview().set_alpha_value(0.0)
          hs.as_nsview().set_hidden(true)
        }
        match strip_fades.get(id) {
          Some(entry) => update_strip_fade(entry.sv, entry.grad)
          None => {
            let grad = @QuartzCore.CAGradientLayer::layer()
            let clip = sv.content_view()
            let bounds_name = @AppKit.ns_view_bounds_did_change_notification().unwrap_or(
              "NSViewBoundsDidChangeNotification",
            )
            let sub = @Foundation.NSNotificationCenter::default_center().on_notification(
              bounds_name,
              object=clip.as_nsobject(),
              fn(_) { update_strip_fade(sv, grad) },
            )
            strip_fades[id] = { sv, grad, sub, }
            update_strip_fade(sv, grad)
          }
        }
      }
    }
    i += 1
  }
}

///|
fn zoomed_rect(
  w : Double,
  h : Double,
  scale : Double,
) -> @CoreFoundation.CGRect {
  let nw = w * scale
  let nh = h * scale
  @CoreFoundation.CGRect::new((w - nw) * 0.5, (h - nh) * 0.5, nw, nh)
}

///|
fn sync_thumb_visual(entry : ThumbEntry, animated~ : Bool) -> Unit {
  let b = entry.container.bounds()
  let w = b.size.width
  let h = b.size.height
  let hovered = entry.hovered.val
  let selected = entry.selected.val
  let dimmed = entry.dimmed.val
  let scale = if selected && hovered {
    1.07
  } else if hovered {
    1.06
  } else if selected {
    1.04
  } else {
    1.0
  }
  let target_frame = if w > 0.0 && h > 0.0 {
    Some(zoomed_rect(w, h, scale))
  } else {
    None
  }
  let scrim_alpha = if selected { 0.85 } else if hovered { 1.0 } else { 0.0 }
  let iv_alpha = if dimmed && !hovered && !selected { 0.62 } else { 1.0 }
  let border_w = if selected { 2.0 } else { 1.0 }
  let border_a = if selected { 0.92 } else if hovered { 0.42 } else { 0.12 }
  if entry.container.layer() is Some(layer) {
    layer.set_border_width(border_w)
    layer.set_border_color(
      Some(
        @AppKit.NSColor::color_with_srgb_red(
          1.0,
          green=1.0,
          blue=1.0,
          alpha=border_a,
        ).cg_color(),
      ),
    )
  }
  if animated {
    @AppKit.NSAnimationContext::run_animation_group(fn(ctx) {
      ctx.set_duration(0.18)
      ctx.set_timing_function(
        timing_named(@QuartzCore.k_ca_media_timing_function_ease_out()),
      )
      let anim_iv = @AppKit.NSView::from_object(
        entry.iv
        .as_nsview()
        .as_nsanimatablepropertycontainer()
        .animator()
        .as_object(),
      )
      let anim_scrim = @AppKit.NSView::from_object(
        entry.scrim.as_nsanimatablepropertycontainer().animator().as_object(),
      )
      if target_frame is Some(fr) {
        anim_iv.set_frame(fr)
      }
      anim_iv.set_alpha_value(iv_alpha)
      anim_scrim.set_alpha_value(scrim_alpha)
    })
  } else {
    if target_frame is Some(fr) {
      entry.iv.as_nsview().set_frame(fr)
    }
    entry.iv.as_nsview().set_alpha_value(iv_alpha)
    entry.scrim.set_alpha_value(scrim_alpha)
  }
}

///|
fn find_label_textfield(v : @AppKit.NSView) -> @AppKit.NSTextField? {
  if @AppKit.NSTextField::cast(v) is Some(tf) {
    return Some(tf)
  }
  let subs = v.subviews()
  for i in 0..<subs.len() {
    let sub_opt : @AppKit.NSView? = subs.get_as(i)
    if sub_opt is Some(sub) && @AppKit.NSTextField::cast(sub) is Some(tf) {
      return Some(tf)
    }
  }
  None
}

///|
fn flush_pending_notes_scroll(
  cs : @UiAppKit.AppKitSurface,
  pending : Ref[NotesScrollIntent],
  reduce_motion : Bool,
) -> Unit {
  let intent = pending.val
  let expected_count : Int32 = match intent {
    Idle => return
    SnapBottom(n) | AnimateBottom(n) | Clamp(n) => n
  }
  guard cs.node_by_testid("stack-notes-scroll") is Some(scroll_id) else {
    return
  }
  guard cs.view_of(scroll_id) is Some(v) &&
    @AppKit.NSScrollView::cast(v) is Some(sv) else {
    return
  }
  guard sv.document_view() is Some(doc) else { return }
  // Wait until the reconciled tree matches `expected_count` (important during
  // re-entrant flushes triggered by clicking UI controls).
  if expected_count == 0 {
    guard cs.node_by_testid("stack-empty-label") is Some(_) else { return }
  } else {
    guard cs.node_by_testid("stack-note-\{expected_count - 1}") is Some(_) &&
      cs.node_by_testid("stack-note-\{expected_count}") is None else {
      return
    }
  }
  let clip = sv.content_view()
  let clip_h = clip.as_nsview().bounds().size.height
  let doc_h = doc.frame().size.height
  if clip_h <= 0.0 {
    return
  }
  pending.val = Idle
  let max_y = (doc_h - clip_h).max(0.0)
  let cur_y = clip.as_nsview().bounds().origin.y
  match intent {
    Idle => ()
    SnapBottom(_) =>
      if (cur_y - max_y).abs() > 0.5 {
        clip.scroll_to_point(@CoreFoundation.CGPoint::new(0.0, max_y))
        sv.reflect_scrolled_clip_view(clip)
      }
    AnimateBottom(count) => {
      if (cur_y - max_y).abs() > 1.0 {
        if reduce_motion {
          clip.scroll_to_point(@CoreFoundation.CGPoint::new(0.0, max_y))
        } else {
          @AppKit.NSAnimationContext::run_animation_group(fn(ctx) {
            ctx.set_duration(0.22)
            ctx.set_timing_function(
              timing_named(@QuartzCore.k_ca_media_timing_function_ease_out()),
            )
            let anim_clip = @AppKit.NSView::from_object(
              clip
              .as_nsview()
              .as_nsanimatablepropertycontainer()
              .animator()
              .as_object(),
            )
            anim_clip.set_bounds_origin(
              @CoreFoundation.CGPoint::new(0.0, max_y),
            )
          })
        }
        sv.reflect_scrolled_clip_view(clip)
      }
      if !reduce_motion && count > 0 {
        if cs.node_by_testid("stack-note-\{count - 1}") is Some(row_id) &&
          cs.view_of(row_id) is Some(row_v) &&
          row_v.ensure_layer() is Some(layer) {
          fade(layer, 0.0, 1.0, 0.18)
        }
      }
    }
    Clamp(_) =>
      if cur_y > max_y + 0.5 {
        if reduce_motion {
          clip.scroll_to_point(@CoreFoundation.CGPoint::new(0.0, max_y))
        } else {
          @AppKit.NSAnimationContext::run_animation_group(fn(ctx) {
            ctx.set_duration(0.16)
            ctx.set_timing_function(
              timing_named(@QuartzCore.k_ca_media_timing_function_ease_out()),
            )
            let anim_clip = @AppKit.NSView::from_object(
              clip
              .as_nsview()
              .as_nsanimatablepropertycontainer()
              .animator()
              .as_object(),
            )
            anim_clip.set_bounds_origin(
              @CoreFoundation.CGPoint::new(0.0, max_y),
            )
          })
        }
        sv.reflect_scrolled_clip_view(clip)
      }
  }
}

///|
fn flags_to_core_mods(
  flags : @Objc2Runtime.Bitflags[@AppKit.NSEventModifierFlags],
) -> @core.Mods {
  let mut m = @core.Mods::empty()
  if !(flags & @AppKit.NSEventModifierFlags::command()).is_empty() {
    m = m | @core.Mods::cmd()
  }
  if !(flags & @AppKit.NSEventModifierFlags::shift()).is_empty() {
    m = m | @core.Mods::shift()
  }
  if !(flags & @AppKit.NSEventModifierFlags::option()).is_empty() {
    m = m | @core.Mods::opt()
  }
  if !(flags & @AppKit.NSEventModifierFlags::control()).is_empty() {
    m = m | @core.Mods::ctrl()
  }
  m
}

///|
fn triangle_wave_0_to_1(phase : Double) -> Double {
  let frac = phase - phase.floor()
  if frac < 0.5 {
    frac * 2.0
  } else {
    (1.0 - frac) * 2.0
  }
}

///|
pub fn Panels::new(
  app : @AppKit.NSApplication,
  emit~ : (@ui.Out) -> Unit,
  on_meter_tick~ : (Double) -> Unit = fn(_) { () },
  offscreen~ : Bool = false,
) -> Panels {
  @UiAppKit.set_app_appearance(app, Some(true))
  let (card_win, backdrop, backdrop_vev, backdrop_tint, clip) = create_card_panel(
    460.0,
    148.0,
    0.86,
    offscreen~,
    on_cancel=fn() { emit(@ui.Core(@core.Cancel)) },
  )
  let card_surface = @UiAppKit.AppKitSurface::new(card_win)
  // Move the UiNative root into the card clip; Panels positions it.
  let root_view = card_surface.view_of(0)
  if root_view is Some(rv) {
    rv.remove_from_superview()
    rv.set_autoresizing_mask(
      @AppKit.NSAutoresizingMaskOptions::view_not_sizable(),
    )
    clip.add_subview(rv)
  }
  let reduce_motion : Ref[Bool] = { val: false, }
  let layout_size : Ref[(Double, Double)] = { val: (460.0, 148.0), }
  let ops = card_surface.host_ops()
  let editors : Map[Int32, NoteEditor] = Map([])
  let thumbs : Map[Int32, ThumbEntry] = Map([])
  let strip_fades : Map[Int32, StripFadeEntry] = Map([])
  let last_focus_seq : Ref[Double] = { val: 0.0, }
  let pending_focus : Ref[Bool] = { val: false, }
  let pending_notes_scroll : Ref[NotesScrollIntent] = { val: Idle, }
  let current_mode : Ref[@core.Mode] = { val: @core.Idle, }
  let last_world : Ref[@core.World] = { val: @core.World::default(), }
  let recording_action : Ref[@core.Action?] = { val: None, }

  card_surface.define_view(
    "note-editor",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(@UiNative.NativeKind::Custom("note-editor"))
        if card_surface.view_of(id) is Some(v) {
          editors[id] = NoteEditor::attach(v, card_win, emit~)
        }
        id
      },
      set_prop=fn(id, prop) {
        guard editors.get(id) is Some(ed) else { return }
        ed.layout_fill()
        match prop {
          Value(s) | CustomProp("value", Str(s)) => ed.set_value(s)
          Placeholder(s) | CustomProp("placeholder", Str(s)) =>
            ed.set_placeholder(s)
          FontSize(sz) | CustomProp("font_size", Num(sz)) =>
            ed.set_font_size(sz)
          CustomProp("editable", Bool(b)) => ed.set_editable(b)
          CustomProp("focus_seq", Num(seq)) =>
            if seq > last_focus_seq.val {
              last_focus_seq.val = seq
              if ed.is_in_window(card_win) {
                pending_focus.val = false
                ed.focus(card_win)
              } else {
                pending_focus.val = true
              }
            }
          _ => ()
        }
      },
      measure_leaf=fn(_id, aw, ah) { (aw.unwrap_or(428.0), ah.unwrap_or(68.0)) },
      destroy=fn(id) {
        if editors.get(id) is Some(ed) {
          editors.remove(id)
          ed.destroy()
        }
      },
    ),
  )

  card_surface.define_view(
    "attachment-thumb",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(
          @UiNative.NativeKind::Custom("attachment-thumb"),
        )
        if card_surface.view_of(id) is Some(container) {
          container.set_clips_to_bounds(true)
          container.set_corner_radius(6.0, masks_to_bounds=true)
          container.set_background_rgba(
            20.0 / 255.0,
            20.0 / 255.0,
            22.0 / 255.0,
            1.0,
          )
          if container.layer() is Some(layer) {
            layer.set_masks_to_bounds(true)
            layer.set_border_width(1.0)
            layer.set_border_color(
              Some(
                @AppKit.NSColor::color_with_srgb_red(
                  1.0,
                  green=1.0,
                  blue=1.0,
                  alpha=0.12,
                ).cg_color(),
              ),
            )
          }
          let iv = @AppKit.NSImageView::alloc().init_with_frame(
            container.bounds(),
          )
          iv.as_nsview().set_wants_layer(true)
          iv.set_image_scaling(
            @AppKit.NSImageScaling::scale_axes_independently(),
          )
          container.add_subview(iv.as_nsview())

          let sizable = @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
            @AppKit.NSAutoresizingMaskOptions::view_height_sizable()
          let scrim = @AppKit.NSView::with_frame(container.bounds())
          scrim.set_autoresizing_mask(sizable)
          scrim.set_wants_layer(true)
          scrim.set_background_rgba(1.0, 1.0, 1.0, 0.09)
          scrim.set_alpha_value(0.0)
          container.add_subview(scrim)

          let hovered : Ref[Bool] = { val: false, }
          let selected : Ref[Bool] = { val: false, }
          let dimmed : Ref[Bool] = { val: false, }
          let entry_ref : Ref[ThumbEntry?] = { val: None, }
          let track_sub = container.on_mouse_tracking(
            on_entered=fn(_) {
              hovered.val = true
              if entry_ref.val is Some(e) {
                sync_thumb_visual(e, animated=true)
              }
              @AppKit.NSCursor::pointing_hand_cursor().set()
            },
            on_exited=fn(_) {
              hovered.val = false
              if entry_ref.val is Some(e) {
                sync_thumb_visual(e, animated=true)
              }
              @AppKit.NSCursor::arrow_cursor().set()
            },
            on_cursor_update=fn(_) {
              @AppKit.NSCursor::pointing_hand_cursor().set()
            },
          )
          let entry : ThumbEntry = {
            container,
            iv,
            scrim,
            last_path: { val: "", },
            hovered,
            selected,
            dimmed,
            track_sub,
          }
          entry_ref.val = Some(entry)
          thumbs[id] = entry
        }
        id
      },
      set_prop=fn(id, prop) {
        guard thumbs.get(id) is Some(entry) else { return }
        let b = entry.container.bounds()
        if b.size.width > 0.0 && b.size.height > 0.0 {
          entry.scrim.set_frame(b)
          sync_thumb_visual(entry, animated=false)
        }
        match prop {
          CustomProp("path", Str(path)) =>
            if path != entry.last_path.val {
              entry.last_path.val = path
              let img = @AppKit.NSImage::init_with_contents_of_file(
                @AppKit.NSImage::alloc(),
                path,
              )
              match img {
                Some(_) => {
                  entry.iv.set_image_scaling(
                    @AppKit.NSImageScaling::scale_axes_independently(),
                  )
                  entry.iv.set_content_tint_color(None)
                  entry.iv.set_image(img)
                }
                None =>
                  match
                    @AppKit.NSImage::image_with_system_symbol_name("photo") {
                    Some(sym) => {
                      sym.set_template(true)
                      entry.iv.set_image_scaling(
                        @AppKit.NSImageScaling::scale_none(),
                      )
                      entry.iv.set_content_tint_color(
                        Some(
                          @AppKit.NSColor::color_with_srgb_red(
                            1.0,
                            green=1.0,
                            blue=1.0,
                            alpha=0.28,
                          ),
                        ),
                      )
                      entry.iv.set_image(Some(sym))
                    }
                    None => entry.iv.set_image(None)
                  }
              }
            }
          _ => ()
        }
      },
      measure_leaf=fn(_id, aw, ah) { (aw.unwrap_or(110.0), ah.unwrap_or(62.0)) },
      destroy=fn(id) {
        if thumbs.get(id) is Some(entry) {
          thumbs.remove(id)
          entry.track_sub.cancel()
          entry.scrim.remove_from_superview()
          entry.iv.as_nsview().remove_from_superview()
        }
      },
    ),
  )

  // The tree is laid out at the card's target size (not the canvas window),
  // and its animation frames come from Panels' display link instead of the
  // surface's fixed-step 16.7ms timer.
  let base = card_surface.host_ops()
  let root_ops = @UiNativeReconciler.HostOps::make(
    root_node=base.root_node,
    create_node=base.create_node,
    insert_before=base.insert_before,
    detach_node=base.detach_node,
    destroy_node=base.destroy_node,
    set_prop=base.set_prop,
    set_listener=base.set_listener,
    run_host_effect=base.run_host_effect,
    set_window_title=base.set_window_title,
    schedule_flush?=base.schedule_flush,
    commit=fn() {
      (base.commit)()
      unbezel_drawer_fields(card_surface)
      sync_filmstrip_scrollers(card_surface, strip_fades)
      flush_pending_notes_scroll(
        card_surface,
        pending_notes_scroll,
        reduce_motion.val,
      )
    },
    engine_layout=base.engine_layout,
    viewport_size=fn() {
      let (w, h) = layout_size.val
      let scale = card_win.backing_scale_factor()
      (w, h, if scale > 0.0 { scale } else { 2.0 })
    },
    titlebar_safe_insets=base.titlebar_safe_insets,
    measure_leaf=base.measure_leaf,
    set_frame=fn(id, x, y, w, h) {
      (base.set_frame)(id, x, y, w, h)
      if thumbs.get(id) is Some(entry) {
        entry.scrim.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
        sync_thumb_visual(entry, animated=false)
      } else if editors.get(id) is Some(ed) {
        ed.layout_fill()
      } else if strip_fades.get(id) is Some(entry) {
        update_strip_fade(entry.sv, entry.grad)
      }
    },
    set_scroll_content_size=base.set_scroll_content_size,
    set_scroll_offset=base.set_scroll_offset,
    bring_to_front=base.bring_to_front,
    set_popover_frame=base.set_popover_frame,
    apply_visuals=base.apply_visuals,
    set_tracked_states=base.set_tracked_states,
    custom_views=base.custom_views,
  )
  let card_root = @UiNativeReconciler.mount_root(
    root_ops,
    @ui.card_app(emit=fn(out) {
      match out {
        RecordingShortcut(act) => recording_action.val = act
        other => emit(other)
      }
    }),
    (),
  )
  card_root.set_dark_mode(true)

  let panel_key_monitor = @AppKit.NSEvent::add_local_monitor_for_events_matching_mask(
    @AppKit.NSEventMask::key_down(),
    handler=fn(ev) {
      let from_card = match ev.window() {
        Some(w) => w.as_object() == card_win.as_object()
        None => false
      }
      guard from_card || card_win.is_key_window() else { return Some(ev) }
      let code : Int32 = ev.key_code().to_int()
      let flags = ev.modifier_flags() &
        @AppKit.NSEventModifierFlags::device_independent_flags_mask()
      let cmd = @AppKit.NSEventModifierFlags::command()

      // 1. Shortcut recorder capture mode
      if recording_action.val is Some(act) {
        if code == @sys.key_escape {
          recording_action.val = None
          card_root.send(@ui.CardMsg::ClearRecordShortcut)
          card_root.flush()
          return None
        }
        if code == @sys.key_delete && flags.is_empty() {
          recording_action.val = None
          card_root.send(@ui.CardMsg::ClearRecordShortcut)
          emit(@ui.Core(@core.SetShortcut(act, None)))
          return None
        }
        let mods = flags_to_core_mods(flags)
        if mods.has_primary() && @core.Key::from_code(code) is Some(_) {
          recording_action.val = None
          card_root.send(@ui.CardMsg::ClearRecordShortcut)
          emit(@ui.Core(@core.SetShortcut(act, Some({ code, mods, }))))
          return None
        }
        return None
      }

      // 2. ⌘, toggles Settings; ⌘L toggles Queue Drawer
      if code == @sys.key_comma && flags == cmd {
        emit(@ui.Core(@core.ToggleSettings))
        return None
      }
      if code == @sys.key_l && flags == cmd {
        emit(@ui.Core(@core.ToggleDrawer))
        return None
      }

      // 3. Return/Esc during VoiceSetup; ⌘Z during PasteToast
      match current_mode.val {
        VoiceSetup(_, ..) =>
          if code == @sys.key_return && flags.is_empty() {
            emit(@ui.Core(@core.EditVoiceSetup))
            return None
          } else if code == @sys.key_escape {
            emit(@ui.Core(@core.Cancel))
            return None
          }
        PasteToast(_, ..) =>
          if code == @sys.key_z && flags == cmd {
            emit(@ui.Core(@core.UndoPaste))
            return None
          }
        _ => ()
      }

      Some(ev)
    },
  )

  let global_undo_monitor = if offscreen {
    None
  } else {
    @AppKit.NSEvent::add_global_monitor_for_events_matching_mask(
      @AppKit.NSEventMask::key_down(),
      handler=fn(ev) {
        if current_mode.val is PasteToast(_, ..) {
          let code : Int32 = ev.key_code().to_int()
          let flags = ev.modifier_flags() &
            @AppKit.NSEventModifierFlags::device_independent_flags_mask()
          if code == @sys.key_z &&
            flags == @AppKit.NSEventModifierFlags::command() {
            emit(@ui.Core(@core.UndoPaste))
          }
        }
      },
    )
  }

  let panels : Panels = {
    card_win,
    card_surface,
    card_root,
    editors,
    pending_focus,
    pending_notes_scroll,
    thumbs,
    strip_fades,
    preview_note_row: None,
    preview_label_tf: None,
    current_mode,
    last_world,
    emit,
    on_meter_tick,
    panel_key_monitor,
    global_undo_monitor,
    applied_opacity: -1.0,
    card_w: 460.0,
    card_h: 148.0,
    card_visible: false,
    offscreen,
    timers: Timers::new(),
    pulse_phase: 0.0,
    subs: [],
    backdrop,
    backdrop_vev,
    backdrop_tint,
    clip,
    root_view,
    layout_size,
    note_count: 0,
    margin_bottom: if offscreen {
      0.0
    } else {
      40.0
    },
    canvas_w: 460.0,
    canvas_h: 148.0,
    presented: { x: 0.0, y: 0.0, w: 460.0, h: 148.0, },
    presented_alpha: 1.0,
    display_link: None,
    link_running: false,
    fallback_timer: None,
    last_tick_s: 0.0,
    meter_accum_ms: 0.0,
    tweens: [],
    tween_start_s: 0.0,
    tween_exits: false,
    on_screen: false,
    hint_timer: None,
    hints_state: -1,
    reduce_motion,
    reduce_motion_sent: None,
    unsubscribe_wakeup: fn() {  },
    rail: if offscreen {
      None
    } else {
      Some(SelectionRail::new(Timers::new()))
    },
    glow_view: None,
    glow: None,
    glow_mask: None,
    glow_live: false,
    voice_level: 0.0,
  }
  if !offscreen {
    backdrop
    .layer()
    .unwrap()
    .set_shadow(a=1.0, opacity=0.38, offset_x=0.0, offset_y=-8.0, radius=18.0)
  }
  if !offscreen {
    panels.make_glow()
  }
  // An AnimValue starting anywhere in the card wakes the frame driver.
  panels.unsubscribe_wakeup = @UiNative.on_animation_wakeup(fn() {
    panels.ensure_frames()
  })
  panels
}

///|
/// Lay the UiNative tree out at the card's target size and re-fit the
/// native custom views (editors, thumbnails).
fn Panels::relayout_content(self : Panels) -> Unit {
  unbezel_drawer_fields(self.card_surface)
  self.card_root.relayout()
  for _, ed in self.editors {
    ed.layout_fill()
    if self.pending_focus.val && ed.is_in_window(self.card_win) {
      self.pending_focus.val = false
      ed.focus(self.card_win)
    }
  }
  for _, entry in self.thumbs {
    let b = entry.container.bounds()
    if b.size.width > 0.0 && b.size.height > 0.0 {
      entry.scrim.set_frame(b)
      sync_thumb_visual(entry, animated=false)
    }
  }
  sync_filmstrip_scrollers(self.card_surface, self.strip_fades)
  flush_pending_notes_scroll(
    self.card_surface,
    self.pending_notes_scroll,
    self.reduce_motion.val,
  )
}

///|
/// Transparent canvas margins `(side, bottom, top)` around the visible card.
/// Full 72px margins are only allocated while the recording aurora glow is
/// live; normal cards use tight shadow margins (only 14px above the top edge).
fn Panels::canvas_margins(self : Panels) -> (Double, Double, Double) {
  if self.offscreen {
    (0.0, 0.0, 0.0)
  } else if self.glow_live {
    (canvas_margin, canvas_margin, canvas_margin)
  } else {
    (32.0, 40.0, 14.0)
  }
}

///|
/// Where the card rests in the canvas: bottom-centred above `margin_bottom`.
fn Panels::resting_card(self : Panels) -> @core.PanelFrame {
  {
    x: (self.canvas_w - self.card_w) * 0.5,
    y: self.margin_bottom,
    w: self.card_w,
    h: self.card_h,
  }
}

///|
/// Present one card sample: backdrop, clip and root move as layers inside
/// the still canvas window (no window resize, no relayout); the root keeps
/// its target-size layout, bottom-anchored and centred in the clip.
fn Panels::apply_card(
  self : Panels,
  f : @core.PanelFrame,
  alpha : Double,
) -> Unit {
  self.presented = f
  if alpha != self.presented_alpha {
    self.presented_alpha = alpha
    self.card_win.set_alpha_value(alpha)
  }
  @QuartzCore.CATransaction::without_actions(fn() {
    let r = rect_of(f)
    let radius = panel_corner_radius(f.h)
    self.backdrop.set_frame(r)
    self.clip.set_frame(r)
    if self.backdrop.layer() is Some(layer) {
      layer.set_corner_radius(radius)
      if !self.offscreen {
        let shape_rect = @CoreFoundation.CGRect::new(0.0, 0.0, f.w, f.h)
        match
          @CoreGraphics.cg_path_create_with_rounded_rect(
            shape_rect,
            radius,
            radius,
            None,
          ) {
          Some(path) => path.with_raw(p => layer.set_shadow_path(Some(p)))
          None => ()
        }
      }
    }
    if self.backdrop_vev is Some(vev) {
      if vev.as_nsview().layer() is Some(layer) {
        layer.set_corner_radius(radius)
      }
    }
    if self.backdrop_tint.layer() is Some(layer) {
      layer.set_corner_radius(radius)
    }
    if self.clip.layer() is Some(layer) {
      layer.set_corner_radius(radius)
    }
    self.place_glow(f, radius)
    if self.root_view is Some(root) {
      let (w, h) = self.layout_size.val
      root.set_frame(@CoreFoundation.CGRect::new((f.w - w) * 0.5, 0.0, w, h))
    }
  })
}

///|
/// Resize the canvas window so the card (and anything a tween passes
/// through) fits with margins, keeping the card's bottom-centre fixed on
/// screen. Only grows while the card is on screen; it is rare and never per
/// frame. Offscreen, the window is exactly the card.
fn Panels::fit_canvas(self : Panels, w : Double, h : Double) -> Unit {
  let (mx, mb, mt) = self.canvas_margins()
  let need_w = w + 2.0 * mx
  let need_h = h + mb + mt
  let (cw, ch, next_mb) = if self.offscreen || !self.on_screen {
    (need_w, need_h, mb)
  } else {
    let target_mb = mb.max(self.margin_bottom)
    (
      need_w.max(self.canvas_w),
      (h + target_mb + mt).max(self.canvas_h),
      target_mb,
    )
  }
  if cw == self.canvas_w && ch == self.canvas_h && next_mb == self.margin_bottom {
    return
  }
  let old = self.card_win.frame()
  let dx = (cw - self.canvas_w) * 0.5
  let dy = next_mb - self.margin_bottom
  self.card_win.set_frame(
    @CoreFoundation.CGRect::new(old.origin.x - dx, old.origin.y - dy, cw, ch),
    display=false,
  )
  self.canvas_w = cw
  self.canvas_h = ch
  self.margin_bottom = next_mb
  self.presented = self.presented.offset(dx, dy)
  for i, t in self.tweens {
    self.tweens[i] = {
      ..t,
      from: t.from.offset(dx, dy),
      to: t.to.offset(dx, dy),
    }
  }
}

///|
/// Start (or retarget) the card motion for `transition` toward `target`,
/// always from the presented rect and alpha so nothing jumps.
fn Panels::start_transition(
  self : Panels,
  transition : @core.PanelTransition,
  target : @core.PanelFrame,
) -> Unit {
  let plan = @core.plan_transition(
    transition,
    current=self.presented,
    current_alpha=self.presented_alpha,
    target~,
    reduce_motion=self.reduce_motion.val,
  )
  self.tweens.clear()
  self.tweens.push_iter(plan.iter())
  self.tween_start_s = @QuartzCore.ca_current_media_time()
  self.tween_exits = transition is (Dismiss | CollapseToDeck)
  if plan.is_empty() {
    self.finish_tweens()
    return
  }
  let (f, a) = plan[0].sample(0.0)
  self.apply_card(f, a)
  self.ensure_frames()
}

///|
/// Sample the running tweens at absolute time `now_s` (the display link's
/// target presentation time), so pacing never depends on callback jitter.
fn Panels::step_tweens(self : Panels, now_s : Double) -> Unit {
  while !self.tweens.is_empty() {
    let t = self.tweens[0]
    let elapsed = (now_s - self.tween_start_s) * 1000.0
    if elapsed < t.duration_ms {
      let (f, a) = t.sample(elapsed.max(0.0))
      self.apply_card(f, a)
      return
    }
    if self.tweens.length() > 1 {
      self.tween_start_s += t.duration_ms / 1000.0
      ignore(self.tweens.remove(0))
      continue
    }
    let (f, a) = t.sample(t.duration_ms)
    self.apply_card(f, a)
    self.tweens.clear()
    self.finish_tweens()
  }
}

///|
fn Panels::shrink_canvas_to_resting(self : Panels) -> Unit {
  if self.offscreen || !self.on_screen {
    return
  }
  let (mx, mb, mt) = self.canvas_margins()
  let need_w = self.card_w + 2.0 * mx
  let need_h = self.card_h + mb + mt
  if self.canvas_w <= need_w &&
    self.canvas_h <= need_h &&
    self.margin_bottom == mb {
    return
  }
  let old = self.card_win.frame()
  let dx = (need_w - self.canvas_w) * 0.5
  let dy = mb - self.margin_bottom
  self.card_win.set_frame(
    @CoreFoundation.CGRect::new(
      old.origin.x - dx,
      old.origin.y - dy,
      need_w,
      need_h,
    ),
    display=false,
  )
  self.canvas_w = need_w
  self.canvas_h = need_h
  self.margin_bottom = mb
  self.apply_card(self.resting_card(), self.presented_alpha)
}

///|
fn Panels::finish_tweens(self : Panels) -> Unit {
  if self.tween_exits {
    self.tween_exits = false
    self.card_win.order_out()
    self.on_screen = false
    self.apply_card(self.resting_card(), 1.0)
  } else {
    self.shrink_canvas_to_resting()
  }
}

///|
fn is_live_voice(mode : @core.Mode) -> Bool {
  mode is (Recording(_, ..) | Transcribing(_, ..) | AnnotateTranscribing(..))
}

///|
/// Frames are needed while voice is live (meter polling + pulse), a card
/// tween runs, or any UiNative animation (AnimValue, layout or style
/// transition) is in flight.
fn Panels::needs_frames(self : Panels) -> Bool {
  (self.card_visible && is_live_voice(self.current_mode.val)) ||
  !self.tweens.is_empty() ||
  self.card_root.has_active_animations()
}

///|
/// Run the frame driver if anything needs frames: a display link on the
/// card view while on screen (vsync-aligned, up to 120Hz), otherwise a
/// timer (offscreen or hidden). Both pass real timestamps to `tick`.
fn Panels::ensure_frames(self : Panels) -> Unit {
  if !self.needs_frames() {
    return
  }
  let use_link = !self.offscreen && self.on_screen
  if use_link {
    if self.fallback_timer is Some(t) {
      t.invalidate()
      self.fallback_timer = None
    }
    if self.link_running {
      return
    }
    self.last_tick_s = @QuartzCore.ca_current_media_time()
    match self.display_link {
      Some(link) => link.set_paused(false)
      None => self.display_link = self.make_display_link()
    }
    self.link_running = self.display_link is Some(_)
    if self.link_running {
      return
    }
  }
  if self.fallback_timer is None {
    self.last_tick_s = @QuartzCore.ca_current_media_time()
    self.fallback_timer = Some(
      self.timers.every(1.0 / 120.0, fn(_t) {
        self.tick(@QuartzCore.ca_current_media_time())
      }),
    )
  }
}

///|
fn Panels::make_display_link(self : Panels) -> @QuartzCore.CADisplayLink? {
  guard self.card_win.content_view() is Some(view) else { return None }
  let target = @Objc2Runtime.ClassDecl::anonymous()
    .action("sendpointFrame:", fn(_me, sender) {
      let ts = match sender {
        Some(obj) =>
          @QuartzCore.CADisplayLink::from_object(obj).target_timestamp()
        None => @QuartzCore.ca_current_media_time()
      }
      self.tick(ts)
    })
    .instance()
  guard target is Some(obj) else { return None }
  let link = view.display_link_with_target(
    @Foundation.NSObject::from_object(obj),
    selector=@Objc2Runtime.sel_register(b"sendpointFrame:"),
  )
  let max_fps = match self.card_win.screen() {
    Some(sc) => {
      let m = sc.maximum_frames_per_second()
      if m > 60L {
        m.to_double()
      } else {
        60.0
      }
    }
    None => 120.0
  }
  if max_fps > 60.0 {
    link.set_preferred_frame_rate_range((60.0, max_fps, max_fps))
  } else {
    link.set_preferred_frame_rate_range((30.0, max_fps, max_fps))
  }
  link.add_to_run_loop(
    @Foundation.NSRunLoop::main_run_loop(),
    for_mode=@Foundation.NSRunLoop::common_modes().unwrap_or(
      @Foundation.NSString::of("kCFRunLoopCommonModes"),
    ),
  )
  Some(link)
}

///|
fn Panels::stop_frames(self : Panels) -> Unit {
  if self.display_link is Some(link) && self.link_running {
    link.set_paused(true)
  }
  self.link_running = false
  if self.fallback_timer is Some(t) {
    t.invalidate()
    self.fallback_timer = None
  }
}

///|
/// One frame at presentation time `now_s`: card tweens by absolute time,
/// UiNative animations by the real elapsed time, meter polling every
/// `meter_tick_ms` of real time.
fn Panels::tick(self : Panels, now_s : Double) -> Unit {
  let dt = ((now_s - self.last_tick_s) * 1000.0).max(0.0).min(50.0)
  self.last_tick_s = now_s
  self.step_tweens(now_s)
  if self.card_visible && is_live_voice(self.current_mode.val) {
    self.step_voice_glow(dt)
  }
  if self.card_root.has_active_animations() {
    ignore(self.card_root.advance_frame_ms(dt))
    self.card_root.flush()
  }
  if self.card_visible && is_live_voice(self.current_mode.val) {
    self.meter_accum_ms += dt
    let period = @core.meter_tick_ms.to_double()
    if self.meter_accum_ms >= period {
      self.meter_accum_ms = (self.meter_accum_ms - period).min(period)
      self.pulse_phase += 0.03
      let p = 0.92 + 0.20 * triangle_wave_0_to_1(self.pulse_phase)
      let loudness = @sys.sp_speech_level()
      (self.on_meter_tick)(loudness)
      self.card_root.send(@ui.CardMsg::SetLoudness(loudness))
      self.card_root.send(@ui.CardMsg::PulseTick(p))
      self.card_root.flush()
    }
  }
  if !self.needs_frames() {
    self.stop_frames()
  }
}

///|
/// The card's rect on screen.
fn Panels::card_screen_rect(self : Panels) -> @CoreFoundation.CGRect {
  let o = self.card_win.frame().origin
  @CoreFoundation.CGRect::new(
    o.x + self.presented.x,
    o.y + self.presented.y,
    self.presented.w,
    self.presented.h,
  )
}

///|
/// Hints show while ⌘ is held or the pointer is over the card.
fn Panels::poll_hints(self : Panels) -> Unit {
  let flags = @AppKit.NSEvent::modifier_flags_cls()
  let cmd = !(flags & @AppKit.NSEventModifierFlags::command()).is_empty()
  let over = point_in_rect(
    @AppKit.NSEvent::mouse_location(),
    self.card_screen_rect(),
  )
  let state = if cmd || over { 1 } else { 0 }
  if state != self.hints_state {
    self.hints_state = state
    self.card_root.send(@ui.CardMsg::SetHintsVisible(state == 1))
    self.card_root.flush()
    self.ensure_frames()
  }
}

///|
fn Panels::start_hints(self : Panels) -> Unit {
  if self.offscreen || self.hint_timer is Some(_) {
    return
  }
  self.hint_timer = Some(self.timers.every(0.1, fn(_t) { self.poll_hints() }))
  self.poll_hints()
}

///|
fn Panels::stop_hints(self : Panels) -> Unit {
  if self.hint_timer is Some(t) {
    t.invalidate()
    self.hint_timer = None
  }
  self.hints_state = -1
}

///|
/// Read macOS "Reduce motion" and tell the UI when it changes.
fn Panels::sync_reduce_motion(self : Panels) -> Unit {
  let v = @AppKit.NSWorkspace::shared_workspace().accessibility_display_should_reduce_motion()
  self.reduce_motion.val = v
  if self.reduce_motion_sent != Some(v) {
    self.reduce_motion_sent = Some(v)
    self.card_root.send(@ui.CardMsg::SetReduceMotion(v))
  }
}

///|
/// Close the card: fade and drop (Dismiss) or collapse to a thin edge after
/// a save (CollapseToDeck), then order out. Offscreen closes instantly.
fn Panels::hide_card(self : Panels, transition : @core.PanelTransition) -> Unit {
  if self.offscreen {
    self.card_win.order_out()
    self.on_screen = false
    return
  }
  let kind : @core.PanelTransition = if transition is CollapseToDeck {
    CollapseToDeck
  } else {
    Dismiss
  }
  self.start_transition(kind, self.presented)
}

///|
/// Canvas origin that puts the card at the bottom centre of the screen
/// under the pointer.
fn Panels::summon_origin(self : Panels) -> @CoreFoundation.CGPoint {
  let card = bottom_centre_frame(self.card_w, self.card_h)
  @CoreFoundation.CGPoint::new(
    card.origin.x - (self.canvas_w - self.card_w) * 0.5,
    card.origin.y - self.margin_bottom,
  )
}

///|
/// Build the glow layers below the backdrop (hidden until a capsule shows).
fn Panels::make_glow(self : Panels) -> Unit {
  guard self.card_win.content_view() is Some(content) else { return }
  let view = @AppKit.NSView::with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, 10.0, 10.0),
  )
  view.set_wants_layer(true)
  content.add_subview_positioned(
    view,
    @AppKit.NSWindowOrderingMode::below(),
    relative_to=self.backdrop,
  )
  guard view.ensure_layer() is Some(host) else { return }
  let g = aurora_gradient(vertical=false, flowing=false)
  g.as_calayer().set_opacity(0.0)
  let mask = @QuartzCore.CAShapeLayer::layer()
  mask.set_fill_color(Some(hex_cg_color("#FFFFFF")))
  mask
  .as_calayer()
  .set_shadow(
    r=1.0,
    g=1.0,
    b=1.0,
    a=1.0,
    opacity=1.0,
    offset_x=0.0,
    offset_y=0.0,
    radius=glow_faint_radius,
  )
  g.as_calayer().set_mask(Some(mask.as_calayer()))
  host.add_sublayer(g.as_calayer())
  view.set_hidden(true)
  self.glow_view = Some(view)
  self.glow = Some(g)
  self.glow_mask = Some(mask)
}

///|
/// Keep the glow around the presented card rect (called inside
/// `apply_card`'s action-free transaction).
fn Panels::place_glow(
  self : Panels,
  f : @core.PanelFrame,
  radius : Double,
) -> Unit {
  guard self.glow_view is Some(view) &&
    self.glow is Some(g) &&
    self.glow_mask is Some(mask) else {
    return
  }
  view.set_frame(
    @CoreFoundation.CGRect::new(
      f.x - glow_pad,
      f.y - glow_pad,
      f.w + 2.0 * glow_pad,
      f.h + 2.0 * glow_pad,
    ),
  )
  let bounds = @CoreFoundation.CGRect::new(
    0.0,
    0.0,
    f.w + 2.0 * glow_pad,
    f.h + 2.0 * glow_pad,
  )
  g.as_calayer().set_frame(bounds)
  mask.as_calayer().set_frame(bounds)
  let pill = @CoreFoundation.CGRect::new(glow_pad, glow_pad, f.w, f.h)
  set_rounded_path(mask, pill, radius)
  match
    @CoreGraphics.cg_path_create_with_rounded_rect(
      pill,
      radius.min(f.h * 0.5),
      radius.min(f.h * 0.5),
      None,
    ) {
    Some(path) => path.with_raw(p => mask.as_calayer().set_shadow_path(Some(p)))
    None => ()
  }
}

///|
/// Glow on (faint, flowing) for the capsule modes (recording, transcribing
/// and the transcript capsule), off otherwise; fades.
fn Panels::sync_glow(self : Panels, on : Bool) -> Unit {
  guard self.glow is Some(g) && self.glow_mask is Some(mask) else { return }
  if on == self.glow_live {
    return
  }
  self.glow_live = on
  let layer = g.as_calayer()
  if on {
    if self.glow_view is Some(v) {
      v.set_hidden(false)
    }
    if !self.offscreen && self.backdrop.layer() is Some(bl) {
      bl.set_shadow_opacity(0.14)
    }
    layer.remove_animation_for_key(ns_str("flow"))
    if !self.reduce_motion.val {
      add_flow(g, flow_from, flow_to, aurora_flow_s, "flow")
    }
    without_actions(fn() {
      mask.as_calayer().set_shadow_radius(glow_faint_radius)
    })
    fade(layer, layer.opacity(), glow_faint_opacity, 0.25)
  } else {
    if !self.offscreen && self.backdrop.layer() is Some(bl) {
      bl.set_shadow_opacity(0.38)
    }
    fade(layer, layer.opacity(), 0.0, 0.2)
    if self.glow_view is Some(v) {
      self.timers.after(0.22, fn() { if !self.glow_live { v.set_hidden(true) } })
    }
  }
}

///|
/// One frame of glow and rail halo from the eased speech level.
fn Panels::step_voice_glow(self : Panels, dt_ms : Double) -> Unit {
  let recording = self.current_mode.val is Recording(_, ..)
  let target = if recording {
    latest_voice_level(self.last_world.val)
  } else {
    0.0
  }
  self.voice_level = @core.ease_toward(self.voice_level, target, dt_ms)
  let l = self.voice_level
  if self.glow_live && !self.reduce_motion.val {
    if self.glow is Some(g) && self.glow_mask is Some(mask) {
      without_actions(fn() {
        g
        .as_calayer()
        .set_opacity(@core.lerp(glow_faint_opacity, glow_loud_opacity, l))
        mask
        .as_calayer()
        .set_shadow_radius(@core.lerp(glow_faint_radius, glow_loud_radius, l))
      })
    }
  }
  if self.rail is Some(rail) {
    rail.set_halo(
      if recording {
        @core.lerp(0.12, 0.5, l)
      } else {
        rail_calm_halo
      },
    )
  }
}

///|
/// Gated speech level (0 in silence) from the newest meter reading.
fn latest_voice_level(world : @core.World) -> Double {
  let levels = world.meter.levels
  if levels.is_empty() {
    0.0
  } else {
    @core.speech_amp(@core.gate_level(levels[levels.length() - 1]))
  }
}

///|
/// Modes whose card is about the captured selection (the rail stays).
fn rail_wanted(mode : @core.Mode) -> Bool {
  match mode {
    Recording(d, ..)
    | Transcribing(d, ..)
    | Drafting(d, ..)
    | VoiceSetup(d, ..) => !d.quote.is_empty()
    VoicePreview(note, ..) => !note.quote.is_empty()
    _ => false
  }
}

///|
/// Modes that end a note (or are not one): the rail's snapshot is dropped.
fn rail_ends(mode : @core.Mode) -> Bool {
  mode is (Idle | PasteToast(_, ..) | Notice(_, ..) | Annotating(..))
}

///|
/// Selection rail bookkeeping for one render, before the card takes focus:
/// snapshot rects when a note starts, show while it is about a quote.
fn Panels::sync_rail(
  self : Panels,
  prev : @core.Mode,
  next : @core.Mode,
) -> Unit {
  guard self.rail is Some(rail) else { return }
  if rail_ends(next) {
    rail.clear()
    return
  }
  if rail_ends(prev) {
    rail.capture()
  }
  rail.set_visible(rail_wanted(next), self.reduce_motion.val)
  if !(next is Recording(_, ..)) {
    rail.set_halo(rail_calm_halo)
  }
}

///|
pub fn Panels::render(self : Panels, world : @core.World) -> Unit {
  ignore(self.emit)
  let was_visible = self.card_visible
  let prev_mode = if was_visible { self.current_mode.val } else { @core.Idle }
  let prev_open = prev_mode.is_queue_open()
  let next_open = world.mode.is_queue_open()
  let prev_active = self.last_world.val.active
  let next_active = world.active
  let prev_count = self.note_count
  let next_count = world.active_stack().notes.length()
  if !next_open {
    self.pending_notes_scroll.val = Idle
  } else if !prev_open || prev_active != next_active {
    self.pending_notes_scroll.val = SnapBottom(next_count)
  } else if next_count > prev_count {
    self.pending_notes_scroll.val = AnimateBottom(next_count)
  } else if next_count < prev_count {
    self.pending_notes_scroll.val = Clamp(next_count)
  }
  self.note_count = next_count
  self.current_mode.val = world.mode
  self.last_world.val = world
  self.sync_reduce_motion()
  self.sync_rail(prev_mode, world.mode)
  self.sync_glow(
    !@core.mode_hides_card(world.mode) &&
    (is_live_voice(world.mode) || world.mode is VoicePreview(_, ..)),
  )
  let transition = @core.classify_transition(
    prev=prev_mode,
    next=world.mode,
    prev_count~,
    next_count~,
  )
  if @core.mode_hides_card(world.mode) {
    if was_visible {
      ql_close_if_open()
      self.card_visible = false
      self.stop_hints()
      self.hide_card(transition)
    }
    return
  }
  let target_w = card_width_for_world(world)
  let target_h = card_height_for_world(world)
  let target_opacity = world.config.opacity
  let geom_changed = target_w != self.card_w || target_h != self.card_h
  if target_opacity != self.applied_opacity {
    self.applied_opacity = target_opacity
    set_graphite_background(
      self.backdrop_tint,
      target_opacity,
      offscreen=self.offscreen,
    )
  }
  self.card_w = target_w
  self.card_h = target_h
  // Content is laid out once, at the target size, before any motion.
  self.layout_size.val = (target_w, target_h)
  let mut pending : (@core.PanelTransition, @core.PanelFrame)? = None
  if self.offscreen {
    // Screenshots/film: the window is exactly the card, final geometry.
    self.fit_canvas(target_w, target_h)
    if !was_visible {
      self.card_win.set_frame(
        @CoreFoundation.CGRect::new(-30000.0, -30000.0, target_w, target_h),
        display=true,
      )
    }
    self.apply_card(self.resting_card(), 1.0)
  } else if !was_visible && !self.on_screen {
    // Summon: size and place the canvas while hidden, then rise in.
    self.fit_canvas(target_w, target_h)
    let origin = self.summon_origin()
    self.card_win.set_frame(
      @CoreFoundation.CGRect::new(
        origin.x,
        origin.y,
        self.canvas_w,
        self.canvas_h,
      ),
      display=false,
    )
    self.presented_alpha = 0.0
    self.card_win.set_alpha_value(0.0)
    pending = Some((Summon, self.resting_card()))
  } else if !was_visible ||
    geom_changed ||
    transition is (ShakeThenMorph | SpringMorph) {
    // Morph (also a summon caught mid-exit): retarget from the presented
    // rect toward the new bottom-centred rest.
    self.fit_canvas(
      target_w.max(self.presented.w) + 24.0,
      target_h.max(self.presented.h) + 24.0,
    )
    let kind : @core.PanelTransition = match transition {
      ShakeThenMorph | SpringMorph | Morph => transition
      _ => Morph
    }
    pending = Some((kind, self.resting_card()))
  }
  self.card_root.send(@ui.CardMsg::SyncWorld(world))
  self.card_root.flush()
  self.settle_offscreen()
  self.relayout_content()

  let needs_key = mode_needs_key(world.mode)
  if self.offscreen {
    if !was_visible {
      self.card_win.order_front_regardless()
      self.card_visible = true
      self.on_screen = true
    }
    self.card_win.display_if_needed()
  } else {
    if pending is Some((kind, target)) {
      self.start_transition(kind, target)
    } else if self.tweens.is_empty() {
      self.apply_card(self.resting_card(), self.presented_alpha)
    }
    if !was_visible {
      self.card_visible = true
      if needs_key {
        self.card_win.make_key_and_order_front()
      } else if !self.on_screen {
        self.card_win.order_front_regardless()
      }
      self.on_screen = true
    } else if needs_key && !self.card_win.is_key_window() {
      self.card_win.make_key_and_order_front()
    }
    self.start_hints()
  }
  self.ensure_frames()
}

///|
/// Offscreen (shots/film) only: run every pending UiNative animation to its
/// end so captures are deterministic instead of catching an entrance mid-way.
fn Panels::settle_offscreen(self : Panels) -> Unit {
  if !self.offscreen {
    return
  }
  let mut frames = 0
  while self.card_root.has_active_animations() && frames < 240 {
    ignore(self.card_root.advance_frame_ms(1000.0 / 60.0))
    frames += 1
  }
  if frames > 0 {
    self.card_root.flush()
  }
}

///|
pub fn Panels::flush(self : Panels) -> Unit {
  self.card_root.flush()
  self.settle_offscreen()
  self.relayout_content()
  self.ensure_frames()
}

///|
/// Average cost in ms of (one card motion frame, one UiNative relayout at an
/// intermediate size, one window resize + shadow invalidation) over `frames` samples of a 260ms morph on the
/// current card. Used by the
/// smoke runner to check motion frames stay far below a 120Hz budget.
pub fn Panels::measure_motion_cost(
  self : Panels,
  frames~ : Int32 = 120,
) -> (Double, Double, Double) {
  let rest = self.resting_card()
  let small = rest.bottom_anchored(rest.w * 0.6, rest.h * 0.5)
  let tween : @core.Tween = {
    from: small,
    to: rest,
    from_alpha: 1.0,
    to_alpha: 1.0,
    duration_ms: 260.0,
    curve: EaseOut,
    shake: false,
  }
  let t0 = @QuartzCore.ca_current_media_time()
  for i in 0..<frames {
    let (f, a) = tween.sample(260.0 * i.to_double() / frames.to_double())
    self.apply_card(f, a)
    @QuartzCore.CATransaction::flush()
  }
  // The old approach: re-lay out the tree at every intermediate size.
  let t1 = @QuartzCore.ca_current_media_time()
  for i in 0..<frames {
    let (f, _) = tween.sample(260.0 * i.to_double() / frames.to_double())
    self.layout_size.val = (f.w, f.h)
    self.relayout_content()
    @QuartzCore.CATransaction::flush()
  }
  let t2 = @QuartzCore.ca_current_media_time()
  // The old window path: resize the window itself every frame.
  let origin = self.card_win.frame().origin
  for i in 0..<frames {
    let (f, _) = tween.sample(260.0 * i.to_double() / frames.to_double())
    self.card_win.set_frame(
      @CoreFoundation.CGRect::new(origin.x, origin.y, f.w, f.h),
      display=true,
    )
    self.card_win.invalidate_shadow()
    @QuartzCore.CATransaction::flush()
  }
  let t3 = @QuartzCore.ca_current_media_time()
  self.card_win.set_frame(
    @CoreFoundation.CGRect::new(
      origin.x,
      origin.y,
      self.canvas_w,
      self.canvas_h,
    ),
    display=true,
  )
  self.layout_size.val = (rest.w, rest.h)
  self.relayout_content()
  self.apply_card(rest, 1.0)
  let n = frames.to_double()
  ((t1 - t0) * 1000.0 / n, (t2 - t1) * 1000.0 / n, (t3 - t2) * 1000.0 / n)
}

///|
pub fn Panels::send_card(self : Panels, msg : @ui.CardMsg) -> Unit {
  self.card_root.send(msg)
}

///|
pub fn Panels::card_surface(self : Panels) -> @UiAppKit.AppKitSurface {
  self.card_surface
}

///|
pub fn Panels::card_window(self : Panels) -> @AppKit.NSWindow {
  self.card_win
}

///|
fn Panels::center_filmstrip_tile(
  self : Panels,
  note_idx : Int32,
  frame_idx : Int32,
) -> Unit {
  guard self.card_surface.node_by_testid("stack-note-strip-\{note_idx}")
    is Some(strip_id) else {
    return
  }
  guard self.card_surface.view_of(strip_id) is Some(sv_view) &&
    @AppKit.NSScrollView::cast(sv_view) is Some(sv) else {
    return
  }
  guard sv.document_view() is Some(doc) else { return }
  let clip = sv.content_view()
  let clip_w = clip.as_nsview().bounds().size.width
  let doc_w = doc.frame().size.width
  if clip_w <= 0.0 || doc_w <= clip_w {
    return
  }
  let tile_w = 110.0
  let gap = 8.0
  let tile_mid_x = frame_idx.to_double() * (tile_w + gap) + tile_w * 0.5
  let max_x = (doc_w - clip_w).max(0.0)
  let target_x = (tile_mid_x - clip_w * 0.5).max(0.0).min(max_x)
  let cur_x = clip.as_nsview().bounds().origin.x
  if (cur_x - target_x).abs() < 1.0 {
    return
  }
  @AppKit.NSAnimationContext::run_animation_group(fn(ctx) {
    ctx.set_duration(0.24)
    ctx.set_timing_function(
      timing_named(@QuartzCore.k_ca_media_timing_function_ease_in_ease_out()),
    )
    let anim_clip = @AppKit.NSView::from_object(
      clip.as_nsview().as_nsanimatablepropertycontainer().animator().as_object(),
    )
    anim_clip.set_bounds_origin(@CoreFoundation.CGPoint::new(target_x, 0.0))
  })
  sv.reflect_scrolled_clip_view(clip)
  if self.strip_fades.get(strip_id) is Some(entry) {
    update_strip_fade(entry.sv, entry.grad)
  }
}

///|
fn Panels::apply_preview_selection(self : Panels, path_opt : String?) -> Unit {
  if self.preview_note_row is Some(prev_row) {
    prev_row.set_background_rgba(0.0, 0.0, 0.0, 0.0)
    self.preview_note_row = None
  }
  if self.preview_label_tf is Some(prev_tf) {
    prev_tf.set_text_color(
      Some(
        @AppKit.NSColor::color_with_srgb_red(
          142.0 / 255.0,
          green=142.0 / 255.0,
          blue=147.0 / 255.0,
          alpha=1.0,
        ),
      ),
    )
    self.preview_label_tf = None
  }

  let mut target_note : Int32 = -1
  let mut target_frame : Int32 = -1
  if path_opt is Some(path) {
    let notes = self.last_world.val.active_stack().notes
    for ni, note in notes {
      for fi, f in note.frames {
        if f.path == path {
          target_note = ni
          target_frame = fi
          break
        }
      }
      if target_note >= 0 {
        break
      }
    }
  }

  let mut selected_thumb_id : Int32 = -1
  let sibling_thumb_ids : Map[Int32, Bool] = Map([])
  if target_note >= 0 {
    let notes = self.last_world.val.active_stack().notes
    let n_frames = notes[target_note].frames.length()
    for fi in 0..<n_frames {
      if self.card_surface.node_by_testid(
          "stack-note-thumb-\{target_note}-\{fi}",
        )
        is Some(tid) {
        if fi == target_frame {
          selected_thumb_id = tid
        } else {
          sibling_thumb_ids[tid] = true
        }
      }
    }
  }

  for id, entry in self.thumbs {
    let next_sel = id == selected_thumb_id
    let next_dim = sibling_thumb_ids.contains(id)
    if entry.selected.val != next_sel || entry.dimmed.val != next_dim {
      entry.selected.val = next_sel
      entry.dimmed.val = next_dim
      sync_thumb_visual(entry, animated=true)
    }
  }

  if target_note >= 0 && target_frame >= 0 {
    if self.card_surface.node_by_testid("stack-note-\{target_note}")
      is Some(row_id) &&
      self.card_surface.view_of(row_id) is Some(row_v) {
      row_v.set_corner_radius(8.0, masks_to_bounds=true)
      row_v.set_background_rgba(1.0, 1.0, 1.0, 0.055)
      self.preview_note_row = Some(row_v)
    }
    if self.card_surface.node_by_testid(
        "stack-note-frame-label-\{target_note}-\{target_frame}",
      )
      is Some(lbl_id) &&
      self.card_surface.view_of(lbl_id) is Some(lbl_v) &&
      find_label_textfield(lbl_v) is Some(tf) {
      tf.set_text_color(
        Some(
          @AppKit.NSColor::color_with_srgb_red(
            242.0 / 255.0,
            green=242.0 / 255.0,
            blue=240.0 / 255.0,
            alpha=1.0,
          ),
        ),
      )
      self.preview_label_tf = Some(tf)
    }
    self.center_filmstrip_tile(target_note, target_frame)
  }
}

///|
fn Panels::preview_attachment(self : Panels, path : String) -> Bool {
  if self.offscreen || path.is_empty() {
    return false
  }
  let on_select = fn(p : String?) { self.apply_preview_selection(p) }
  for note in self.last_world.val.active_stack().notes {
    let mut found : Int32 = -1
    for i, f in note.frames {
      if f.path == path {
        found = i
        break
      }
    }
    if found >= 0 {
      let paths = note.frames.map(fn(f) { f.path })
      return ql_show_paths(self.card_win, paths, found, on_select~)
    }
  }
  ql_show_paths(self.card_win, [path], 0, on_select~)
}

///|
pub fn Panels::close(self : Panels) -> Unit {
  ql_close_if_open()
  self.stop_frames()
  if self.display_link is Some(link) {
    link.invalidate()
    self.display_link = None
  }
  (self.unsubscribe_wakeup)()
  self.stop_hints()
  self.tweens.clear()
  self.timers.invalidate_all()
  if self.panel_key_monitor is Some(mon) {
    @AppKit.NSEvent::remove_monitor(mon)
    self.panel_key_monitor = None
  }
  if self.global_undo_monitor is Some(mon) {
    @AppKit.NSEvent::remove_monitor(mon)
    self.global_undo_monitor = None
  }
  for _, ed in self.editors {
    ed.destroy()
  }
  self.editors.clear()
  for _, entry in self.thumbs {
    entry.track_sub.cancel()
  }
  self.thumbs.clear()
  for _, entry in self.strip_fades {
    entry.sub.cancel()
  }
  self.strip_fades.clear()
  for sub in self.subs {
    sub.cancel()
  }
  self.subs.clear()
  self.card_win.order_out()
  if self.rail is Some(rail) {
    rail.close()
  }
  self.card_root.dispose()
  self.card_surface.close()
}
