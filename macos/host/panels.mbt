///|
/// Floating Graphite card window hosting `@ui.card_app`.

///|
let card_panel_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
fn make_card_backdrop(
  width : Double,
  height : Double,
  opacity : Double,
) -> @AppKit.NSView {
  let cv = @AppKit.NSView::with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, width, height),
  )
  cv.set_corner_radius(panel_corner_radius(height))
  set_graphite_background(cv, opacity)
  if cv.layer() is Some(layer) {
    layer.set_corner_curve(
      @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
    )
    layer.set_border_width(1.0)
    layer.set_border_color(
      Some(
        @AppKit.NSColor::color_with_srgb_red(
          1.0,
          green=1.0,
          blue=1.0,
          alpha=0.07,
        ).cg_color(),
      ),
    )
  }
  cv
}

///|
fn set_graphite_background(cv : @AppKit.NSView, opacity : Double) -> Unit {
  cv.set_background_rgba(28.0 / 255.0, 28.0 / 255.0, 30.0 / 255.0, opacity)
}

///|
fn style_floating_panel(
  win : @AppKit.NSWindow,
  width : Double,
  height : Double,
  opacity : Double,
  ignores_mouse~ : Bool,
  movable~ : Bool,
) -> Unit {
  win.set_level(3L) // NSFloatingWindowLevel
  win.set_collection_behavior(
    @AppKit.NSWindowCollectionBehavior::can_join_all_spaces() |
    @AppKit.NSWindowCollectionBehavior::full_screen_auxiliary(),
  )
  win.set_opaque(false)
  win.set_background_color(@AppKit.NSColor::clear_color())
  win.set_has_shadow(true)
  win.set_hides_on_deactivate(false)
  win.set_released_when_closed(false)
  win.set_animation_behavior(@AppKit.NSWindowAnimationBehavior::none())
  win.set_movable_by_window_background(movable)
  win.set_ignores_mouse_events(ignores_mouse)
  win
  .as_nsappearancecustomization()
  .set_appearance(
    @AppKit.NSAppearance::appearance_named("NSAppearanceNameDarkAqua"),
  )
  win.set_view(view=make_card_backdrop(width, height, opacity))
}

///|
fn create_card_panel(
  width : Double,
  height : Double,
  opacity : Double,
  on_cancel~ : () -> Unit,
) -> @AppKit.NSWindow {
  let decl = match card_panel_decl.val {
    Some(d) => d
    None => {
      let d = @Objc2Runtime.ClassDecl::deriving(
          "SendpointCardPanel_\{@Objc2Runtime.image_id()}",
          @AppKit.NSPanel::static_class(),
        )
        |> @AppKit.NSWindow::on_can_become_key_window(fn(_w) { true })
        |> @AppKit.NSStandardKeyBindingResponding::on_cancel_operation(fn(
          _w,
          _sender,
        ) {
          on_cancel()
        })
      card_panel_decl.val = Some(d)
      d
    }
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
  style_floating_panel(
    win,
    width,
    height,
    opacity,
    ignores_mouse=false,
    movable=true,
  )
  win
}

///|
fn resize_panel_bottom_anchored(
  win : @AppKit.NSWindow,
  width : Double,
  height : Double,
  opacity : Double,
) -> Unit {
  let old = win.frame()
  let next_x = old.origin.x + (old.size.width - width) * 0.5
  let next_frame = @CoreFoundation.CGRect::new(
    next_x,
    old.origin.y,
    width,
    height,
  )
  win.set_frame(next_frame, display=true)
  layout_panel(win, width, height, opacity)
}

///|
fn layout_panel(
  win : @AppKit.NSWindow,
  width : Double,
  height : Double,
  opacity : Double,
) -> Unit {
  win.set_content_size(@CoreFoundation.CGSize::new(width, height))
  if win.content_view() is Some(cv) {
    cv.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, width, height))
    cv.set_corner_radius(panel_corner_radius(height))
    set_graphite_background(cv, opacity)
    if cv.layer() is Some(layer) {
      layer.set_corner_curve(
        @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
      )
    }
    cv.layout_subtree_if_needed()
  }
  win.display_if_needed()
  win.invalidate_shadow()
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
fn present_panel_bottom_centre(
  win : @AppKit.NSWindow,
  width : Double,
  height : Double,
  make_key : Bool,
  offscreen : Bool,
) -> Unit {
  // Offscreen (smoke/film capture): park the window far outside every screen
  // so nothing flashes on the user's display, and never take key/focus.
  let frame = if offscreen {
    @CoreFoundation.CGRect::new(-30000.0, -30000.0, width, height)
  } else {
    bottom_centre_frame(width, height)
  }
  win.set_frame(frame, display=true)
  win.set_alpha_value(1.0)
  if make_key && !offscreen {
    win.make_key_and_order_front()
  } else {
    win.order_front_regardless()
  }
  if win.content_view() is Some(cv) {
    cv.layout_subtree_if_needed()
  }
  win.display_if_needed()
  win.invalidate_shadow()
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
  priv thumbs : Map[Int32, (@AppKit.NSView, @AppKit.NSImageView, Ref[String])]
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
  priv mut pulse_timer : @Foundation.NSTimer?
  priv mut pulse_phase : Double
  priv subs : Array[@Objc2Runtime.Subscription]
}

///|
fn panel_corner_radius(height : Double) -> Double {
  if height <= 40.0 {
    height / 2.0
  } else {
    14.0
  }
}

///|
fn card_width_for_world(world : @core.World) -> Double {
  match world.mode {
    Notice(text, ..) =>
      (text.length().to_double() * 7.5 + 36.0).max(172.0).min(460.0)
    Drafting(_, queue_open=true, view=Capture) => 540.0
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
    PasteToast(_, ..) => return 50.0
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
    VoiceSetup(d, ..) | Recording(d, ..) | Transcribing(d, ..) =>
      (if d.quote.is_empty() { 0.0 } else { 24.0 + gap }, 64.0)
    VoicePreview(note, ..) => {
      let q_h = if note.quote.is_empty() { 0.0 } else { 24.0 + gap }
      let f_h = if note.frames.is_empty() { 0.0 } else { 52.0 }
      (q_h, 64.0 + f_h)
    }
    AnnotateTranscribing(..) => (0.0, 64.0)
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
  let card_win = create_card_panel(460.0, 148.0, 0.86, on_cancel=fn() {
    emit(@ui.Core(@core.Cancel))
  })
  let card_surface = @UiAppKit.AppKitSurface::new(card_win)
  let ops = card_surface.host_ops()
  let editors : Map[Int32, NoteEditor] = Map([])
  let thumbs : Map[Int32, (@AppKit.NSView, @AppKit.NSImageView, Ref[String])] = Map([],
  )
  let last_focus_seq : Ref[Double] = { val: 0.0, }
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
              ed.focus(card_win)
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
          let iv = @AppKit.NSImageView::alloc().init_with_frame(
            @CoreFoundation.CGRect::new(0.0, 0.0, 106.0, 66.0),
          )
          let sizable = @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
            @AppKit.NSAutoresizingMaskOptions::view_height_sizable()
          iv.as_nsview().set_autoresizing_mask(sizable)
          iv.set_image_scaling(
            @AppKit.NSImageScaling::scale_axes_independently(),
          )
          iv.as_nsview().set_corner_radius(6.0)
          iv
          .as_nsview()
          .set_background_rgba(20.0 / 255.0, 20.0 / 255.0, 22.0 / 255.0, 1.0)
          if iv.as_nsview().layer() is Some(layer) {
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
          container.add_subview(iv.as_nsview())
          thumbs[id] = (container, iv, { val: "", })
        }
        id
      },
      set_prop=fn(id, prop) {
        guard thumbs.get(id) is Some((container, iv, last_path)) else { return }
        let b = container.bounds()
        if b.size.width > 0.0 && b.size.height > 0.0 {
          iv.as_nsview().set_frame(b)
        }
        match prop {
          CustomProp("path", Str(path)) =>
            if path != last_path.val {
              last_path.val = path
              let img = @AppKit.NSImage::init_with_contents_of_file(
                @AppKit.NSImage::alloc(),
                path,
              )
              iv.set_image(img)
            }
          _ => ()
        }
      },
      measure_leaf=fn(_id, aw, ah) { (aw.unwrap_or(106.0), ah.unwrap_or(66.0)) },
      destroy=fn(id) {
        if thumbs.get(id) is Some((_, iv, _)) {
          thumbs.remove(id)
          iv.as_nsview().remove_from_superview()
        }
      },
    ),
  )

  let card_root = @UiNativeReconciler.mount_root(
    card_surface.host_ops(),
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

  let subs : Array[@Objc2Runtime.Subscription] = []
  subs.push(
    @Foundation.NSNotificationCenter::default_center().on_notification(
      "NSWindowDidResizeNotification",
      object=card_win.as_nsobject(),
      fn(_) {
        card_root.relayout()
        for _, ed in editors {
          ed.layout_fill()
        }
        for _, pair in thumbs {
          let (c, iv, _) = pair
          let b = c.bounds()
          if b.size.width > 0.0 && b.size.height > 0.0 {
            iv.as_nsview().set_frame(b)
          }
        }
      },
    ),
  )

  {
    card_win,
    card_surface,
    card_root,
    editors,
    thumbs,
    current_mode,
    last_world,
    emit,
    on_meter_tick,
    panel_key_monitor,
    global_undo_monitor,
    applied_opacity: -1.0,
    card_w: 480.0,
    card_h: 148.0,
    card_visible: false,
    offscreen,
    timers: Timers::new(),
    pulse_timer: None,
    pulse_phase: 0.0,
    subs,
  }
}

///|
fn Panels::stop_pulse(self : Panels) -> Unit {
  if self.pulse_timer is Some(t) {
    t.invalidate()
    self.pulse_timer = None
  }
}

///|
pub fn Panels::render(self : Panels, world : @core.World) -> Unit {
  ignore(self.emit)
  self.current_mode.val = world.mode
  self.last_world.val = world
  if world.mode == Idle || world.mode is Annotating(..) {
    if self.card_visible {
      self.card_win.order_out()
      self.card_visible = false
    }
    self.stop_pulse()
    return
  }
  let target_w = card_width_for_world(world)
  let target_h = card_height_for_world(world)
  let target_opacity = world.config.opacity
  let geom_changed = target_w != self.card_w ||
    target_h != self.card_h ||
    target_opacity != self.applied_opacity
  if geom_changed {
    self.card_w = target_w
    self.card_h = target_h
    self.applied_opacity = target_opacity
    if self.card_visible {
      resize_panel_bottom_anchored(
        self.card_win,
        target_w,
        target_h,
        target_opacity,
      )
    } else {
      layout_panel(self.card_win, target_w, target_h, target_opacity)
    }
  }
  self.card_root.send(@ui.CardMsg::SyncWorld(world))
  self.card_root.flush()
  unbezel_drawer_fields(self.card_surface)
  self.card_root.relayout()
  for _, ed in self.editors {
    ed.layout_fill()
  }
  for _, pair in self.thumbs {
    let (c, iv, _) = pair
    let b = c.bounds()
    if b.size.width > 0.0 && b.size.height > 0.0 {
      iv.as_nsview().set_frame(b)
    }
  }

  let animating = match world.mode {
    Recording(_, ..) | Transcribing(_, ..) | AnnotateTranscribing(..) => true
    _ => false
  }
  if animating && self.pulse_timer is None {
    let t = self.timers.every(0.033, fn(_t) {
      self.pulse_phase += 0.03
      let p = 0.92 + 0.20 * triangle_wave_0_to_1(self.pulse_phase)
      let loudness = @sys.sp_speech_level()
      (self.on_meter_tick)(loudness)
      self.card_root.send(@ui.CardMsg::SetLoudness(loudness))
      self.card_root.send(@ui.CardMsg::PulseTick(p))
      ignore(self.card_root.advance_frame_ms(33.0))
      self.card_root.flush()
    })
    self.pulse_timer = Some(t)
  } else if !animating {
    self.stop_pulse()
  }

  let needs_key = mode_needs_key(world.mode)
  if !self.card_visible {
    present_panel_bottom_centre(
      self.card_win,
      self.card_w,
      self.card_h,
      needs_key,
      self.offscreen,
    )
    self.card_visible = true
  } else {
    if needs_key && !self.offscreen && !self.card_win.is_key_window() {
      self.card_win.make_key_and_order_front()
    }
    self.card_win.display_if_needed()
  }
}

///|
pub fn Panels::flush(self : Panels) -> Unit {
  self.card_root.flush()
  unbezel_drawer_fields(self.card_surface)
  self.card_root.relayout()
  for _, ed in self.editors {
    ed.layout_fill()
  }
  for _, pair in self.thumbs {
    let (c, iv, _) = pair
    let b = c.bounds()
    if b.size.width > 0.0 && b.size.height > 0.0 {
      iv.as_nsview().set_frame(b)
    }
  }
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
pub fn Panels::close(self : Panels) -> Unit {
  self.stop_pulse()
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
  for sub in self.subs {
    sub.cancel()
  }
  self.subs.clear()
  self.card_win.order_out()
  self.card_root.dispose()
  self.card_surface.close()
}
