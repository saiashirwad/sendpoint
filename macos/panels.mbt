///|
let card_panel_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None }

///|
fn make_card_backdrop(
  width : Double,
  height : Double,
  opacity : Double,
) -> @AppKit.NSView {
  let cv = @AppKit.NSView::with_frame(@CoreFoundation.CGRect::new(0.0, 0.0, width, height))
  cv.set_corner_radius(14.0)
  cv.set_background_rgba(0.06, 0.06, 0.06, opacity)
  match cv.layer() {
    Some(layer) => {
      layer.set_corner_curve(
        @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
      )
      layer.set_border_width(0.5)
      layer.set_border_color(
        Some(
          @AppKit.NSColor::color_with_srgb_red(1.0, green=1.0, blue=1.0, alpha=0.16)
          .cg_color(),
        ),
      )
    }
    None => ()
  }
  cv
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
  style_floating_panel(win, width, height, opacity, ignores_mouse=false, movable=true)
  win
}

///|
fn create_readout_panel() -> @AppKit.NSWindow {
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, 320.0, 52.0)
  let style = @AppKit.NSWindowStyleMask::borderless() |
    @AppKit.NSWindowStyleMask::nonactivating_panel()
  let panel = @AppKit.NSPanel::alloc().init_with_content_rect(
    rect,
    style_mask=style,
    backing=@AppKit.NSBackingStoreType::buffered(),
    defer_=false,
  )
  let win = panel.as_nswindow()
  style_floating_panel(win, 320.0, 52.0, 0.94, ignores_mouse=true, movable=false)
  win
}

///|
fn layout_panel(
  win : @AppKit.NSWindow,
  width : Double,
  height : Double,
  opacity : Double,
) -> Unit {
  win.set_content_size(@CoreFoundation.CGSize::new(width, height))
  match win.content_view() {
    Some(cv) => {
      cv.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, width, height))
      cv.set_corner_radius(14.0)
      cv.set_background_rgba(0.06, 0.06, 0.06, opacity)
      match cv.layer() {
        Some(layer) =>
          layer.set_corner_curve(
            @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
          )
        None => ()
      }
      cv.layout_subtree_if_needed()
    }
    None => ()
  }
  win.display_if_needed()
  win.invalidate_shadow()
}

///|
fn point_in_rect(pt : @CoreFoundation.CGPoint, r : @CoreFoundation.CGRect) -> Bool {
  pt.x >= r.origin.x &&
  pt.x <= r.origin.x + r.size.width &&
  pt.y >= r.origin.y &&
  pt.y <= r.origin.y + r.size.height
}

///|
fn bottom_centre_frame(width : Double, height : Double) -> @CoreFoundation.CGRect {
  let mouse = @AppKit.NSEvent::mouse_location()
  let screens = @AppKit.NSScreen::screens()
  let mut target : @AppKit.NSScreen? = None
  for i in 0..<screens.len() {
    let sc_opt : @AppKit.NSScreen? = screens.get_as(i)
    match sc_opt {
      Some(sc) =>
        if point_in_rect(mouse, sc.frame()) {
          target = Some(sc)
          break
        }
      None => ()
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
) -> Unit {
  let frame = bottom_centre_frame(width, height)
  win.set_frame(frame, display=true)
  win.set_alpha_value(1.0)
  if make_key {
    win.make_key_and_order_front()
  } else {
    win.order_front_regardless()
  }
  match win.content_view() {
    Some(cv) => cv.layout_subtree_if_needed()
    None => ()
  }
  win.display_if_needed()
  win.invalidate_shadow()
}

///|
pub struct Panels {
  priv card_win : @AppKit.NSWindow
  priv card_surface : @UiAppKit.AppKitSurface
  priv card_root : @UiNativeReconciler.MountedNativeRoot[Int32, @ui.CardModel, @ui.CardMsg]
  priv readout_win : @AppKit.NSWindow
  priv readout_surface : @UiAppKit.AppKitSurface
  priv readout_root : @UiNativeReconciler.MountedNativeRoot[Int32, @ui.ReadoutModel, @ui.ReadoutMsg]
  priv editors : Map[Int32, NoteEditor]
  priv mut applied_config : @core.Config?
  priv mut card_w : Double
  priv mut card_h : Double
  priv mut card_visible : Bool
  priv mut readout_visible : Bool
  priv mut pulse_timer : @Foundation.NSTimer?
  priv mut pulse_phase : Double
  priv subs : Array[@Objc2Runtime.Subscription]
}

///|
fn card_height_for(config : @core.Config) -> Double {
  let line_h = (config.font_size * 1.45).ceil() + 2.0
  14.0 + config.lines.to_double() * line_h + 8.0 + 24.0 + 10.0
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
  on_edit~ : (String) -> Unit,
  on_commit~ : () -> Unit,
  on_cancel~ : () -> Unit,
) -> Panels {
  @UiAppKit.set_app_appearance(app, Some(true))
  let card_win = create_card_panel(460.0, 148.0, 0.86, on_cancel~)
  let card_surface = @UiAppKit.AppKitSurface::new(card_win)
  let ops = card_surface.host_ops()
  let editors : Map[Int32, NoteEditor] = Map([])
  let last_focus_seq : Ref[Double] = { val: 0.0 }

  card_surface.define_view(
    "note-editor",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(@UiNative.NativeKind::Custom("note-editor"))
        match card_surface.view_of(id) {
          Some(v) =>
            editors[id] = NoteEditor::attach(
              v,
              card_win,
              on_edit~,
              on_commit~,
              on_cancel~,
            )
          None => ()
        }
        id
      },
      set_prop=fn(id, prop) {
        match editors.get(id) {
          Some(ed) => {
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
          }
          None => ()
        }
      },
      measure_leaf=fn(_id, aw, ah) { (aw.unwrap_or(428.0), ah.unwrap_or(68.0)) },
      destroy=fn(id) {
        match editors.get(id) {
          Some(ed) => {
            editors.remove(id)
            ed.destroy()
          }
          None => ()
        }
      },
    ),
  )

  let card_root = @UiNativeReconciler.mount_root(
    card_surface.host_ops(),
    @ui.card_app(on_edit~, on_commit~, on_cancel~),
    (),
  )
  card_root.set_dark_mode(true)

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
      },
    ),
  )

  let readout_win = create_readout_panel()
  let (readout_surface, readout_root) = @UiAppKit.mount_window(
    readout_win,
    @ui.readout_app(),
    (),
  )
  readout_root.set_dark_mode(true)

  {
    card_win,
    card_surface,
    card_root,
    readout_win,
    readout_surface,
    readout_root,
    editors,
    applied_config: None,
    card_w: 460.0,
    card_h: 148.0,
    card_visible: false,
    readout_visible: false,
    pulse_timer: None,
    pulse_phase: 0.0,
    subs,
  }
}

///|
fn Panels::stop_pulse(self : Panels) -> Unit {
  match self.pulse_timer {
    Some(t) => {
      t.invalidate()
      self.pulse_timer = None
    }
    None => ()
  }
}

///|
pub fn Panels::render(self : Panels, world : @core.World) -> Unit {
  if world.mode == Idle {
    if self.card_visible {
      self.card_win.order_out()
      self.card_visible = false
    }
    self.stop_pulse()
  } else {
    if self.applied_config != Some(world.config) {
      let w = world.config.width
      let h = card_height_for(world.config)
      self.card_w = w
      self.card_h = h
      self.applied_config = Some(world.config)
      layout_panel(self.card_win, w, h, world.config.opacity)
      self.card_root.relayout()
    }
    self.card_root.send(@ui.CardMsg::SyncWorld(world))
    self.card_root.flush()
    self.card_root.relayout()
    for _, ed in self.editors {
      ed.layout_fill()
    }

    let animating = match world.mode {
      Recording(_, ..) | Transcribing(_, ..) => true
      _ => false
    }
    if animating && self.pulse_timer is None {
      let t = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
        0.033,
        true,
        block=fn(_t) {
          self.pulse_phase += 0.03
          let p = 0.92 + 0.20 * triangle_wave_0_to_1(self.pulse_phase)
          let loudness = sp_speech_level()
          self.card_root.send(@ui.CardMsg::SetLoudness(loudness))
          self.card_root.send(@ui.CardMsg::PulseTick(p))
          ignore(self.card_root.advance_frame_ms(33.0))
          self.card_root.flush()
        },
      )
      @Foundation.NSRunLoop::main_run_loop().add_timer(
        t,
        for_mode="kCFRunLoopCommonModes",
      )
      self.pulse_timer = Some(t)
    } else if !animating {
      self.stop_pulse()
    }

    if !self.card_visible {
      present_panel_bottom_centre(self.card_win, self.card_w, self.card_h, true)
      self.card_visible = true
    } else {
      self.card_win.display_if_needed()
    }
  }

  match world.readout {
    None =>
      if self.readout_visible {
        self.readout_win.order_out()
        self.readout_visible = false
      }
    Some(_) => {
      self.readout_root.send(@ui.ReadoutMsg::SyncWorld(world))
      self.readout_root.flush()
      let name_len = world.config.names[world.active].length().to_double()
      let rw = (220.0 + name_len * 8.5).max(280.0)
      layout_panel(self.readout_win, rw, 52.0, 0.94)
      self.readout_root.relayout()
      present_panel_bottom_centre(self.readout_win, rw, 52.0, false)
      self.readout_visible = true
    }
  }
}

///|
pub fn Panels::flush(self : Panels) -> Unit {
  self.card_root.flush()
  self.card_root.relayout()
  for _, ed in self.editors {
    ed.layout_fill()
  }
  self.readout_root.flush()
  self.readout_root.relayout()
}

///|
pub fn Panels::card_surface(self : Panels) -> @UiAppKit.AppKitSurface {
  self.card_surface
}

///|
pub fn Panels::readout_surface(self : Panels) -> @UiAppKit.AppKitSurface {
  self.readout_surface
}

///|
pub fn Panels::card_window(self : Panels) -> @AppKit.NSWindow {
  self.card_win
}

///|
pub fn Panels::readout_window(self : Panels) -> @AppKit.NSWindow {
  self.readout_win
}

///|
pub fn Panels::close(self : Panels) -> Unit {
  self.stop_pulse()
  for _, ed in self.editors {
    ed.destroy()
  }
  self.editors.clear()
  for sub in self.subs {
    sub.cancel()
  }
  self.subs.clear()
  self.card_win.order_out()
  self.readout_win.order_out()
  self.card_root.dispose()
  self.readout_root.dispose()
  self.card_surface.close()
  self.readout_surface.close()
}
