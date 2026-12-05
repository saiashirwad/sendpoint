///|
pub struct Panels {
  priv card_win : @AppKit.NSWindow
  priv card_surface : @UiAppKit.AppKitSurface
  priv card_root : @UiNativeReconciler.MountedNativeRoot[Int32, @ui.CardModel, @ui.CardMsg]
  priv readout_win : @AppKit.NSWindow
  priv readout_surface : @UiAppKit.AppKitSurface
  priv readout_root : @UiNativeReconciler.MountedNativeRoot[Int32, @ui.ReadoutModel, @ui.ReadoutMsg]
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
  let card_win = sp_create_card_panel(460.0, 148.0, 0.86)
  let card_surface = @UiAppKit.AppKitSurface::new(card_win)
  let ops = card_surface.host_ops()
  let editors : Map[Int32, Int] = Map([])
  let last_focus_seq : Ref[Double] = { val: 0.0 }

  card_surface.define_view(
    "note-editor",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(@UiNative.NativeKind::Custom("note-editor"))
        match card_surface.view_of(id) {
          Some(v) => {
            let h = sp_attach_note_editor(v)
            if h > 0 {
              editors[id] = h
            }
          }
          None => ()
        }
        id
      },
      set_prop=fn(id, prop) {
        match editors.get(id) {
          Some(h) =>
            match prop {
              Value(s) | CustomProp("value", Str(s)) => sp_editor_set_value(h, s)
              Placeholder(s) | CustomProp("placeholder", Str(s)) =>
                sp_editor_set_placeholder(h, s)
              FontSize(sz) | CustomProp("font_size", Num(sz)) =>
                sp_editor_set_font_size(h, sz)
              CustomProp("editable", Bool(b)) => sp_editor_set_editable(h, b)
              CustomProp("focus_seq", Num(seq)) =>
                if seq > last_focus_seq.val {
                  last_focus_seq.val = seq
                  sp_editor_focus(h)
                }
              _ => ()
            }
          None => ()
        }
      },
      measure_leaf=fn(_id, aw, ah) {
        (aw.unwrap_or(428.0), ah.unwrap_or(68.0))
      },
      destroy=fn(id) {
        match editors.get(id) {
          Some(h) => {
            editors.remove(id)
            sp_editor_destroy(h)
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
      fn(_) { card_root.relayout() },
    ),
  )

  let readout_win = sp_create_readout_panel()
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
      sp_hide_panel(self.card_win)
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
      sp_layout_card_panel(self.card_win, w, h, world.config.opacity)
      self.card_root.relayout()
    }
    self.card_root.send(@ui.CardMsg::SyncWorld(world))
    self.card_root.flush()
    self.card_root.relayout()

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
      sp_present_panel_bottom_centre(self.card_win, self.card_w, self.card_h, true)
      self.card_visible = true
    } else {
      self.card_win.display_if_needed()
    }
  }

  match world.readout {
    None =>
      if self.readout_visible {
        sp_hide_panel(self.readout_win)
        self.readout_visible = false
      }
    Some(_) => {
      self.readout_root.send(@ui.ReadoutMsg::SyncWorld(world))
      self.readout_root.flush()
      let name_len = world.config.names[world.active].length().to_double()
      let rw = (220.0 + name_len * 8.5).max(280.0)
      sp_layout_card_panel(self.readout_win, rw, 52.0, 0.94)
      self.readout_root.relayout()
      sp_present_panel_bottom_centre(self.readout_win, rw, 52.0, false)
      self.readout_visible = true
    }
  }
}

///|
pub fn Panels::flush(self : Panels) -> Unit {
  self.card_root.flush()
  self.card_root.relayout()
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
  for sub in self.subs {
    sub.cancel()
  }
  self.subs.clear()
  sp_hide_panel(self.card_win)
  sp_hide_panel(self.readout_win)
  self.card_root.dispose()
  self.readout_root.dispose()
  self.card_surface.close()
  self.readout_surface.close()
}
