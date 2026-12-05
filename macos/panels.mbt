///|
let card_panel_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None }

///|
fn make_card_backdrop(
  width : Double,
  height : Double,
  opacity : Double,
) -> @AppKit.NSView {
  let cv = @AppKit.NSView::with_frame(@CoreFoundation.CGRect::new(0.0, 0.0, width, height))
  cv.set_corner_radius(panel_corner_radius(height))
  set_graphite_background(cv, opacity)
  match cv.layer() {
    Some(layer) => {
      layer.set_corner_curve(
        @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
      )
      // 1px hairline rgba(255,255,255,0.07)
      layer.set_border_width(1.0)
      layer.set_border_color(
        Some(
          @AppKit.NSColor::color_with_srgb_red(1.0, green=1.0, blue=1.0, alpha=0.07)
          .cg_color(),
        ),
      )
    }
    None => ()
  }
  cv
}

///|
/// Graphite panel fill #1C1C1E.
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
  style_floating_panel(win, width, height, opacity, ignores_mouse=false, movable=true)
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
  let next_frame = @CoreFoundation.CGRect::new(next_x, old.origin.y, width, height)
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
  match win.content_view() {
    Some(cv) => {
      cv.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, width, height))
      cv.set_corner_radius(panel_corner_radius(height))
      set_graphite_background(cv, opacity)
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
  priv editors : Map[Int32, NoteEditor]
  priv current_mode : Ref[@core.Mode]
  priv mut panel_key_monitor : @Foundation.NSObject?
  priv mut applied_opacity : Double
  priv mut card_w : Double
  priv mut card_h : Double
  priv mut card_visible : Bool
  priv mut pulse_timer : @Foundation.NSTimer?
  priv mut pulse_phase : Double
  priv subs : Array[@Objc2Runtime.Subscription]
}

///|
/// Short panels (the one-line notice) become a pill; everything else uses the
/// Graphite 14px radius.
fn panel_corner_radius(height : Double) -> Double {
  if height <= 40.0 {
    height / 2.0
  } else {
    14.0
  }
}

///|
/// Panel width per state: the notice hugs its one short line.
fn card_width_for_world(world : @core.World) -> Double {
  match world.mode {
    Notice(_, ..) => 172.0
    _ => world.config.width
  }
}

///|
/// Panel height per state; mirrors the Graphite layout in `ui/card.mbt`
/// (padding 16/13, 12px row gap, 24px footer). Growable rows absorb slack.
fn card_height_for_world(world : @core.World) -> Double {
  match world.mode {
    Notice(_, ..) => return 36.0
    PasteToast(_, ..) => return 50.0
    VoicePreview(_, ..) => return 71.0
    _ => ()
  }
  let pad = 16.0 + 13.0
  let gap = 12.0
  let footer = 24.0
  if world.panel_view == @core.Settings {
    // 4 rows (10 + ~32 text + 10) + 3 hairlines, then the Done row.
    return pad + 4.0 * 52.0 + 3.0 + gap + footer
  }
  let line_h = (world.config.font_size * 22.0 / 15.0).round()
  if world.panel_view == @core.StackDrawer {
    let notes = if world.active >= 0 && world.active < world.stacks.length() {
      world.stacks[world.active]
    } else {
      []
    }
    // title 22, prompt label + field 52, list, then hairline + one-line editor.
    let drawer_h = 22.0 + 14.0 + 52.0 + 14.0 + @ui.drawer_notes_height(notes)
    return pad + drawer_h + gap + (1.0 + 10.0 + line_h) + gap + footer
  }
  let (quote_row, body) = match world.mode {
    Recording(d, ..) | Transcribing(d, ..) =>
      (if d.quote.is_empty() { 0.0 } else { 24.0 + gap }, 64.0)
    Drafting(d) => {
      let row = if !d.quote.is_empty() {
        24.0 + gap
      } else if !d.detached_quote.is_empty() {
        16.0 + gap
      } else {
        0.0
      }
      (row, (world.config.lines.to_double() * line_h).max(64.0))
    }
    _ => (0.0, (world.config.lines.to_double() * line_h).max(64.0))
  }
  pad + quote_row + body + gap + footer
}

///|
/// Drawer text fields render as plain text (no bezel) to match the Graphite
/// spec; their font and ink come from Tailwind classes in `ui/card.mbt`.
fn unbezel_field(cs : @UiAppKit.AppKitSurface, testid : String) -> Bool {
  match cs.node_by_testid(testid) {
    Some(id) =>
      match cs.view_of(id) {
        Some(v) => {
          let tf = @AppKit.NSTextField::from_object(v.as_object())
          tf.set_bezeled(false)
          tf.set_bordered(false)
          tf.set_draws_background(false)
          v.set_focus_ring_type(@AppKit.NSFocusRingType::none())
          true
        }
        None => false
      }
    None => false
  }
}

///|
fn unbezel_drawer_fields(cs : @UiAppKit.AppKitSurface) -> Unit {
  ignore(unbezel_field(cs, "stack-title-input"))
  ignore(unbezel_field(cs, "stack-prompt-input"))
  let mut i = 0
  while unbezel_field(cs, "stack-note-body-" + i.to_string()) {
    i += 1
  }
}

///|
fn flags_to_core_mods(
  flags : @Objc2Runtime.Bitflags[@AppKit.NSEventModifierFlags],
) -> Int {
  let mut m = 0
  if !(flags & @AppKit.NSEventModifierFlags::command()).is_empty() {
    m = m | @core.mod_cmd
  }
  if !(flags & @AppKit.NSEventModifierFlags::shift()).is_empty() {
    m = m | @core.mod_shift
  }
  if !(flags & @AppKit.NSEventModifierFlags::option()).is_empty() {
    m = m | @core.mod_opt
  }
  if !(flags & @AppKit.NSEventModifierFlags::control()).is_empty() {
    m = m | @core.mod_ctrl
  }
  m
}

///|
fn is_known_key_code(code : Int) -> Bool {
  for kc in @core.key_codes {
    if kc == code {
      return true
    }
  }
  false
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
  on_select_stack~ : (Int) -> Unit = fn(_) { () },
  on_detach_excerpt~ : () -> Unit = fn() { () },
  on_reattach_excerpt~ : () -> Unit = fn() { () },
  on_toggle_voice~ : () -> Unit = fn() { () },
  on_toggle_drawer~ : () -> Unit = fn() { () },
  on_toggle_settings~ : () -> Unit = fn() { () },
  on_rename_stack~ : (String) -> Unit = fn(_) { () },
  on_set_prompt~ : (String) -> Unit = fn(_) { () },
  on_edit_note~ : (Int, String) -> Unit = fn(_, _) { () },
  on_delete_note~ : (Int) -> Unit = fn(_) { () },
  on_edit_voice_preview~ : () -> Unit = fn() { () },
  on_undo_paste~ : () -> Unit = fn() { () },
  on_set_shortcut~ : (@core.Action, @core.Shortcut?) -> Unit = fn(_, _) { () },
  on_set_voice_model~ : (String) -> Unit = fn(_) { () },
) -> Panels {
  @UiAppKit.set_app_appearance(app, Some(true))
  let card_win = create_card_panel(460.0, 148.0, 0.86, on_cancel~)
  let card_surface = @UiAppKit.AppKitSurface::new(card_win)
  let ops = card_surface.host_ops()
  let editors : Map[Int32, NoteEditor] = Map([])
  let last_focus_seq : Ref[Double] = { val: 0.0 }
  let current_mode : Ref[@core.Mode] = { val: @core.Idle }
  let recording_action : Ref[@core.Action?] = { val: None }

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
              on_select_stack~,
              on_toggle_drawer~,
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
    @ui.card_app(
      on_edit~,
      on_commit~,
      on_cancel~,
      on_select_stack~,
      on_detach_excerpt~,
      on_reattach_excerpt~,
      on_toggle_voice~,
      on_toggle_drawer~,
      on_toggle_settings~,
      on_rename_stack~,
      on_set_prompt~,
      on_edit_note~,
      on_delete_note~,
      on_edit_voice_preview~,
      on_undo_paste~,
      on_recording_shortcut=fn(act) { recording_action.val = act },
      on_set_voice_model~,
    ),
    (),
  )
  card_root.set_dark_mode(true)

  // Panel-level key monitor for Settings chord recorder, ⌘,, Space on VoicePreview, and ⌘Z on PasteToast
  let panel_key_monitor = @AppKit.NSEvent::add_local_monitor_for_events_matching_mask(
    @AppKit.NSEventMask::key_down(),
    handler=fn(ev) {
      let from_card = match ev.window() {
        Some(w) => w.as_object() == card_win.as_object()
        None => false
      }
      if !from_card && !card_win.is_key_window() {
        return Some(ev)
      }
      let code = ev.key_code().to_int()
      let flags = ev.modifier_flags() &
        @AppKit.NSEventModifierFlags::device_independent_flags_mask()
      let cmd = @AppKit.NSEventModifierFlags::command()

      // 1. Shortcut recorder capture mode
      match recording_action.val {
        Some(act) => {
          if code == 53 {
            recording_action.val = None
            card_root.send(@ui.CardMsg::ClearRecordShortcut)
            card_root.flush()
            return None
          }
          if code == 51 && flags.is_empty() {
            recording_action.val = None
            card_root.send(@ui.CardMsg::ClearRecordShortcut)
            on_set_shortcut(act, None)
            return None
          }
          let mods = flags_to_core_mods(flags)
          if (mods & (@core.mod_cmd | @core.mod_opt | @core.mod_ctrl)) != 0 &&
            is_known_key_code(code) {
            recording_action.val = None
            card_root.send(@ui.CardMsg::ClearRecordShortcut)
            on_set_shortcut(act, Some({ code, mods }))
            return None
          }
          return None
        }
        None => ()
      }

      // 2. ⌘, toggles Settings
      if code == 43 && flags == cmd {
        on_toggle_settings()
        return None
      }

      // 3. Space during VoicePreview jumps into inline edit
      match current_mode.val {
        VoicePreview(_, ..) =>
          if code == 49 && flags.is_empty() {
            on_edit_voice_preview()
            return None
          } else if code == 53 {
            on_cancel()
            return None
          }
        PasteToast(_, ..) =>
          if code == 6 && flags == cmd {
            on_undo_paste()
            return None
          } else if code == 53 {
            on_cancel()
            return None
          }
        _ => ()
      }

      Some(ev)
    },
  )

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

  {
    card_win,
    card_surface,
    card_root,
    editors,
    current_mode,
    panel_key_monitor,
    applied_opacity: -1.0,
    card_w: 460.0,
    card_h: 148.0,
    card_visible: false,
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
  self.current_mode.val = world.mode
  if world.mode == Idle {
    if self.card_visible {
      self.card_win.order_out()
      self.card_visible = false
    }
    self.stop_pulse()
  } else {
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
        resize_panel_bottom_anchored(self.card_win, target_w, target_h, target_opacity)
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
}

///|
pub fn Panels::flush(self : Panels) -> Unit {
  self.card_root.flush()
  unbezel_drawer_fields(self.card_surface)
  self.card_root.relayout()
  for _, ed in self.editors {
    ed.layout_fill()
  }
}

///|
/// Sends a message straight to the card (used by the UI smoke screenshots).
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
  match self.panel_key_monitor {
    Some(mon) => {
      @AppKit.NSEvent::remove_monitor(mon)
      self.panel_key_monitor = None
    }
    None => ()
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
