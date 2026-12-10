///|
/// Floating Graphite card window hosting `@ui.card_app`.

///|
let card_panel_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
fn configure_floating_window(
  win : @AppKit.NSWindow,
  ignores_mouse~ : Bool = true,
  has_shadow~ : Bool = false,
) -> Unit {
  win.set_level(3L) // NSFloatingWindowLevel
  win.set_collection_behavior(
    @AppKit.NSWindowCollectionBehavior::can_join_all_spaces() |
    @AppKit.NSWindowCollectionBehavior::full_screen_auxiliary(),
  )
  win.set_opaque(false)
  win.set_background_color(@AppKit.NSColor::clear_color())
  win.set_has_shadow(has_shadow)
  win.set_ignores_mouse_events(ignores_mouse)
  win.set_hides_on_deactivate(false)
  win.set_released_when_closed(false)
  win.set_animation_behavior(@AppKit.NSWindowAnimationBehavior::none())
}

///|
fn style_floating_panel(
  win : @AppKit.NSWindow,
  width : Double,
  height : Double,
  live~ : Bool,
) -> (GlassView, @AppKit.NSView) {
  // The card casts its own shadow, which follows it during motion. Ceramic
  // is light: text views, carets and selection follow the light appearance.
  configure_floating_window(win, ignores_mouse=false)
  win.set_movable_by_window_background(true)
  win
  .as_nsappearancecustomization()
  .set_appearance(
    @AppKit.NSAppearance::appearance_named("NSAppearanceNameAqua"),
  )
  // The window is a clear canvas a little larger than the card. The card
  // is drawn inside it: a material backdrop (with its own layer shadow) and
  // a rounded clip view that will hold the UiNative root. Card motion only
  // moves/resizes these layers, never the window, and never re-lays out.
  let content = @AppKit.NSView::with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, width, height),
  )
  content.set_wants_layer(true)
  let backdrop = GlassView::new(live~)
  backdrop.set_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, width, height),
    panel_corner_radius(height),
  )
  let clip = @AppKit.NSView::with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, width, height),
  )
  clip.set_corner_radius(panel_corner_radius(height))
  if clip.layer() is Some(layer) {
    continuous_corners(layer)
  }
  content.add_subview(backdrop.view())
  content.add_subview(clip)
  win.set_view(view=content)
  (backdrop, clip)
}

///|
fn create_card_panel(
  width : Double,
  height : Double,
  live~ : Bool,
  on_cancel~ : () -> Unit,
) -> (@AppKit.NSWindow, GlassView, @AppKit.NSView) {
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
  let (backdrop, clip) = style_floating_panel(win, width, height, live~)
  (win, backdrop, clip)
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
/// Visible frame of the screen holding `pt` (the main screen when none does).
fn visible_frame_at(pt : @CoreFoundation.CGPoint) -> @core.PanelFrame {
  let screens = @AppKit.NSScreen::screens()
  let mut target : @AppKit.NSScreen? = None
  for i in 0..<screens.len() {
    let sc_opt : @AppKit.NSScreen? = screens.get_as(i)
    if sc_opt is Some(sc) && point_in_rect(pt, sc.frame()) {
      target = Some(sc)
      break
    }
  }
  let chosen = match target {
    Some(sc) => Some(sc)
    None => @AppKit.NSScreen::main_screen()
  }
  match chosen {
    Some(sc) => {
      let vf = sc.visible_frame()
      { x: vf.origin.x, y: vf.origin.y, w: vf.size.width, h: vf.size.height, }
    }
    None => { x: 0.0, y: 0.0, w: 1440.0, h: 900.0, }
  }
}

///|
/// Visible frames of all connected displays in AppKit screen points (y up).
fn visible_screen_frames() -> Array[@core.PanelFrame] {
  let screens = @AppKit.NSScreen::screens()
  let frames : Array[@core.PanelFrame] = []
  for i in 0..<screens.len() {
    let sc_opt : @AppKit.NSScreen? = screens.get_as(i)
    if sc_opt is Some(sc) {
      let vf = sc.visible_frame()
      frames.push({
        x: vf.origin.x,
        y: vf.origin.y,
        w: vf.size.width,
        h: vf.size.height,
      })
    }
  }
  if frames.is_empty() {
    frames.push({ x: 0.0, y: 0.0, w: 1440.0, h: 900.0, })
  }
  frames
}

///|
/// Whether `last_line` (derived from an element `source_h` tall) is usable for
/// drawing the voice underline: exact geometry always is; approximate geometry
/// must pass `@core.approx_underline_usable`.
fn underline_usable_for(
  last_line : @core.PanelFrame,
  source_h : Double,
  approximate : Bool,
) -> Bool {
  !approximate ||
  @core.approx_underline_usable(
    last_line~,
    source_h~,
    screens=visible_screen_frames(),
  )
}

///|
/// Bottom centre of the screen under the pointer.
fn bottom_centre_frame(width : Double, height : Double) -> @core.PanelFrame {
  let vf = visible_frame_at(@AppKit.NSEvent::mouse_location())
  { x: vf.x + (vf.w - width) * 0.5, y: vf.y + 44.0, w: width, h: height, }
}

///|
/// Height kept clear when choosing below or above a passage: the typing
/// card, so a recording capsule that becomes one never runs off screen.
pub let passage_reserve_h : Double = 170.0

///|
/// Left padding of the text in cards other than the note; the card shifts
/// left by this much so its text starts under the passage's first column.
pub let passage_inset : Double = 18.0

///|
/// How far left of the passage's first column the note starts: just enough
/// to frame the text while staying clear of the bracket 9 pt out.
pub let note_inset : Double = 2.0

///|
/// How often a passage-tied card re-reads where its passage is.
let follow_period_s : Double = 0.25

///|
/// Stand-in passage for apps that report a selection but not where it is:
/// one text line at the pointer, which a mouse selection has just left.
fn pointer_passage() -> @core.PanelFrame {
  let m = @AppKit.NSEvent::mouse_location()
  { x: m.x, y: m.y - 10.0, w: 0.0, h: 20.0, }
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
  priv current_mode : Ref[@core.Mode]
  priv emit : (@ui.Out) -> Unit
  priv on_meter_tick : (Double) -> Unit
  priv mut panel_key_monitor : @Foundation.NSObject?
  priv mut global_undo_monitor : @Foundation.NSObject?
  priv mut global_preview_mouse_monitor : @Foundation.NSObject?
  priv mut card_w : Double
  priv mut card_h : Double
  priv mut card_visible : Bool
  priv offscreen : Bool
  priv timers : Timers
  /// Rounded glass card body (layer shadow included).
  priv backdrop : GlassView
  /// Rounded clip holding the UiNative root; tracks the backdrop.
  priv clip : @AppKit.NSView
  priv root_view : @AppKit.NSView?
  /// Size the UiNative tree is laid out at: the card's target size.
  priv layout_size : Ref[(Double, Double)]
  /// Active-stack note count of the last rendered world.
  priv mut note_count : Int32
  /// Transparent canvas margin around the card (shadow, shake, overshoot).
  priv margin : Double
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
  /// Light or dark: the system appearance, or `theme_override` when set.
  priv mut theme : @ui.Theme?
  /// Offscreen shots only: render in this theme regardless of the system.
  priv mut theme_override : @ui.Theme?
  priv mut unsubscribe_wakeup : () -> Unit
  /// Termination observer ensuring `Panels::close` (and AX restore) runs on quit.
  priv mut terminate_sub : @Objc2Runtime.Subscription?
  /// Margin rail beside the selected text (on screen only).
  priv rail : SelectionRail?
  /// Height of the note editor's laid-out text, as it last reported.
  priv note_text_h : Ref[Double]
  /// The card is the slim note (9 pt corners at every height).
  priv mut note_shape : Bool
  /// Point of the card that holds still on screen: bottom-centre when it
  /// stands alone, a left corner when it is tied to a passage.
  priv mut pin : @core.Pin
  /// What the card is tied to, in AppKit screen points: the selected
  /// passage's bounds (exact or approximate), or a spot at the pointer when
  /// the app reports none.
  priv mut passage : @core.PanelFrame?
  /// How the note is anchored on screen; single source of truth for
  /// `beside_passage` (exact geometry only) and `uses_underline` (exact or
  /// usable approximate geometry).
  priv mut passage_tie : @core.PassageTie
  /// Last world rendered, reused once when a follow poll upgrades approximate
  /// or pointer geometry to exact bounds.
  priv mut last_world : @core.World?
  priv mut follow_timer : @Foundation.NSTimer?
  /// Follow polls still to skip; grows when the app answers slowly.
  priv mut follow_skip : Int32
  /// The voice line under the passage, which stands in for the card while
  /// a passage-tied note records or transcribes.
  priv underline : PassageUnderline
  /// Kept-notes tally on the right edge of the screen (also carries paste undo).
  priv tally : EdgeTally
  /// Offscreen shots only: the staged passage's last line.
  priv mut staged_line : @core.PanelFrame?
  /// Ring around the element a point note is about.
  priv ring : ElementRing
  /// The card's passage is a pointed-at element, not a selection (no rail,
  /// no follow).
  priv mut passage_is_element : Bool
  /// Re-aims a point take at the element under the pointer until the first
  /// word is heard.
  priv mut aim_timer : @Foundation.NSTimer?
  /// The take heard its first word: the element is final.
  priv mut aim_locked : Bool
  /// Pointer (Accessibility coordinates) at the last aim, and how many more
  /// times to retry there while the app answers with nothing better than a
  /// page or window.
  priv mut aim_pointer : (Double, Double)
  priv mut aim_retries : Int32
  /// Watches the selection during a latched stack take, splitting it at each
  /// confirmed change (`@core.SelectionWatch`).
  priv mut reselect_timer : @Foundation.NSTimer?
  /// Watcher ticks to sit out after a slow selection read, as `follow_skip`.
  priv mut reselect_skip : Int32
  priv mut selection_watch : @core.SelectionWatch
}

///|
/// Clear canvas margin around the card: room for its shadow, the shake and
/// a morph's overshoot.
let canvas_margin : Double = 72.0

///|
pub fn panel_corner_radius(height : Double) -> Double {
  if height <= 44.0 {
    height / 2.0
  } else if height <= 88.0 {
    // Two- and three-line transcript capsule: soft, but no longer a full pill.
    20.0
  } else {
    18.0
  }
}

///|
/// Card width for `world` given the tied passage (if any) and its `tie`.
pub fn card_width_for_world(
  world : @core.World,
  passage : @core.PanelFrame?,
  tie : @core.PassageTie,
) -> Double {
  if @ui.shows_note(world, tie.uses_underline()) {
    let passage_w = match passage {
      Some(p) if tie.beside_passage() => Some(p.w)
      _ => None
    }
    return @ui.note_width(passage_w)
  }
  match world.mode {
    Notice(text, ..) =>
      (text.length().to_double() * 7.5 + 36.0).max(172.0).min(460.0)
    Recording(_, ..) | Transcribing(_, ..) => @ui.capsule_width
    VoicePreview(..) if world.preview_note() is Some(note) =>
      @ui.preview_capsule_size(note).0
    _ => @ui.note_max_width
  }
}

///|
/// Only interactive text/settings states steal key focus; passive voice and
/// notice states stay non-activating so the user's reading app keeps focus.
fn mode_needs_key(mode : @core.Mode) -> Bool {
  match mode {
    Drafting(_, ..) | VoiceSetup(_, ..) => true
    Idle
    | Recording(_, ..)
    | Transcribing(_, ..)
    | VoicePreview(..)
    | PasteToast(..)
    | Notice(_, ..) => false
  }
}

///|
/// Card height for `world`; `note_text_h` is the note editor's text height.
pub fn card_height_for_world(
  world : @core.World,
  tie : @core.PassageTie,
  note_text_h : Double,
) -> Double {
  let excerpt = @ui.note_excerpt(world, beside_passage=tie.beside_passage())
    is Some(_)
  if @ui.shows_note(world, tie.uses_underline()) {
    return @ui.note_height(content_h=note_text_h, excerpt~)
  }
  match world.mode {
    Notice(_, ..) => return 36.0
    Recording(_, ..) | Transcribing(_, ..) => return @ui.capsule_height
    VoicePreview(..) if world.preview_note() is Some(note) =>
      return @ui.preview_capsule_size(note).1
    _ => ()
  }
  let pad = 16.0 + 13.0
  let gap = 12.0
  let footer = 24.0
  if world.mode.panel_view() == @core.Settings {
    // One row per shortcut, plus Talk, Second tap, Voice language and
    // Appearance.
    let rows = (@core.Action::all().length() + 4).to_double()
    return pad + rows * 52.0 + rows + gap + footer
  }
  let line_h = @ui.note_line_h
  let (quote_row, body) = match world.mode {
    VoiceSetup(_, ..) => (if excerpt { 24.0 + gap } else { 0.0 }, 64.0)
    _ => (0.0, (@ui.note_max_lines.to_double() * line_h).max(64.0))
  }
  pad + quote_row + body + gap + footer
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
pub fn Panels::new(
  app : @AppKit.NSApplication,
  emit~ : (@ui.Out) -> Unit,
  on_meter_tick~ : (Double) -> Unit = fn(_) { () },
  offscreen~ : Bool = false,
) -> Panels {
  @UiAppKit.set_app_appearance(app, Some(true))
  let (card_win, backdrop, clip) = create_card_panel(
    460.0,
    148.0,
    live=!offscreen,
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
  let last_focus_seq : Ref[Double] = { val: 0.0, }
  let current_mode : Ref[@core.Mode] = { val: @core.Idle, }
  let recording_action : Ref[@core.Action?] = { val: None, }
  let note_text_h : Ref[Double] = { val: 0.0, }
  let on_editor_input : Ref[(String) -> Unit] = {
    val: fn(s) { emit(@ui.Core(@core.Edit(s))) },
  }

  // Keys, wells and the sphere on the card are drawn by the `glass` view.
  register_glass_view(card_surface, live=!offscreen)
  card_surface.define_view(
    "note-editor",
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() {
        let id = (ops.create_node)(@UiNative.NativeKind::Custom("note-editor"))
        if card_surface.view_of(id) is Some(v) {
          editors[id] = NoteEditor::attach(
            v,
            card_win,
            emit~,
            on_edit=fn(s) { (on_editor_input.val)(s) },
            on_height=fn(h) { note_text_h.val = h },
          )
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
          CustomProp("theme", Str(name)) =>
            ed.set_theme(@ui.Theme::from_name(name))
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
    commit=base.commit,
    engine_layout=base.engine_layout,
    viewport_size=fn() {
      let (w, h) = layout_size.val
      let scale = card_win.backing_scale_factor()
      (w, h, if scale > 0.0 { scale } else { 2.0 })
    },
    titlebar_safe_insets=base.titlebar_safe_insets,
    measure_leaf=base.measure_leaf,
    set_frame=base.set_frame,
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
  on_editor_input.val = fn(s) { card_root.send(@ui.CardMsg::EditorInput(s)) }

  let panels : Panels = {
    card_win,
    card_surface,
    card_root,
    editors,
    current_mode,
    emit,
    on_meter_tick,
    panel_key_monitor: None,
    global_undo_monitor: None,
    global_preview_mouse_monitor: None,
    card_w: 460.0,
    card_h: 148.0,
    card_visible: false,
    offscreen,
    timers: Timers::new(),
    backdrop,
    clip,
    root_view,
    layout_size,
    note_count: 0,
    margin: if offscreen {
      0.0
    } else {
      canvas_margin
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
    theme: None,
    theme_override: None,
    unsubscribe_wakeup: fn() {  },
    terminate_sub: None,
    rail: if offscreen {
      None
    } else {
      Some(SelectionRail::new())
    },
    note_text_h,
    note_shape: false,
    pin: BottomCentre,
    passage: None,
    passage_tie: @core.Free,
    last_world: None,
    follow_timer: None,
    follow_skip: 0,
    underline: PassageUnderline::new(Timers::new(), live=!offscreen),
    ring: ElementRing::new(Timers::new(), live=!offscreen),
    passage_is_element: false,
    aim_timer: None,
    aim_locked: false,
    aim_pointer: (-1.0, -1.0),
    aim_retries: 0,
    reselect_timer: None,
    reselect_skip: 0,
    selection_watch: @core.SelectionWatch::new(),
    tally: EdgeTally::new(
      Timers::new(),
      emit~,
      on_end_edit=fn() {
        if !offscreen &&
          card_win.is_visible() &&
          mode_needs_key(current_mode.val) {
          card_win.make_key_and_order_front()
        }
      },
      offscreen~,
    ),
    staged_line: None,
  }
  panels.panel_key_monitor = @AppKit.NSEvent::add_local_monitor_for_events_matching_mask(
    @AppKit.NSEventMask::key_down() |
    @AppKit.NSEventMask::left_mouse_down() |
    @AppKit.NSEventMask::right_mouse_down(),
    handler=fn(ev) {
      let from_card = match ev.window() {
        Some(w) => w.as_object() == card_win.as_object()
        None => false
      }
      let is_left = ev.type_() == @AppKit.NSEventType::left_mouse_down()
      let is_right = ev.type_() == @AppKit.NSEventType::right_mouse_down()
      // A click on the voice tab or capsule ends a note session, keeping its
      // notes. Consumed, so the card never becomes key.
      if is_left &&
        current_mode.val.is_latched_stack_take() &&
        (from_card || panels.underline.owns(ev.window())) {
        emit(@ui.Core(@core.EndSession))
        return None
      }
      if is_left || is_right {
        // Left-clicking inside a transcript preview edits it (consuming the
        // click so the read-only text view does not swallow it). Any click
        // outside the preview surface (including Sendpoint's tally/slips)
        // closes the preview while keeping the note and letting the click pass
        // through unchanged.
        let inside = from_card &&
          point_in_rect(ev.location_in_window(), rect_of(panels.presented))
        if is_left || !inside {
          if panels.handle_preview_click(inside_preview=inside) {
            return None
          }
        }
        return Some(ev)
      }
      let code : Int32 = ev.key_code().to_int()
      let flags = ev.modifier_flags() &
        @AppKit.NSEventModifierFlags::device_independent_flags_mask()
      let cmd = @AppKit.NSEventModifierFlags::command()
      // ⌘Z during PasteToast works even when the card is hidden.
      if current_mode.val is PasteToast(_, ..) &&
        code == @sys.key_z &&
        flags == cmd {
        emit(@ui.Core(@core.UndoPaste))
        return None
      }
      guard from_card || card_win.is_key_window() else { return Some(ev) }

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

      // 2. ⌘, toggles Settings; ⌘L toggles edge-tally slips
      if code == @sys.key_comma && flags == cmd {
        emit(@ui.Core(@core.ToggleSettings))
        return None
      }
      if code == @sys.key_l && flags == cmd {
        emit(@ui.Core(@core.ToggleDrawer))
        return None
      }

      // 3. Return/Esc during VoiceSetup; Space edits a transcript
      match current_mode.val {
        VoiceSetup(_, ..) =>
          if code == @sys.key_return && flags.is_empty() {
            emit(@ui.Core(@core.EditVoiceSetup))
            return None
          } else if code == @sys.key_escape {
            emit(@ui.Core(@core.Cancel))
            return None
          }
        VoicePreview(_, ..) =>
          if code == @sys.key_space && flags.is_empty() {
            emit(@ui.Core(@core.EditVoicePreview))
            return None
          }
        _ => ()
      }

      Some(ev)
    },
  )
  if !offscreen {
    panels.global_undo_monitor = @AppKit.NSEvent::add_global_monitor_for_events_matching_mask(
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
    panels.global_preview_mouse_monitor = @AppKit.NSEvent::add_global_monitor_for_events_matching_mask(
      @AppKit.NSEventMask::left_mouse_down() |
      @AppKit.NSEventMask::right_mouse_down(),
      handler=fn(_ev) {
        ignore(panels.handle_preview_click(inside_preview=false))
      },
    )
  }
  if !offscreen {
    backdrop.set_shadow(true)
  }
  // An AnimValue starting anywhere in the card wakes the frame driver.
  panels.unsubscribe_wakeup = @UiNative.on_animation_wakeup(fn() {
    panels.ensure_frames()
  })
  if !offscreen {
    if @AppKit.ns_application_will_terminate_notification() is Some(name) {
      panels.terminate_sub = Some(
        @Foundation.NSNotificationCenter::default_center().on_notification(
          name,
          fn(_notif) { panels.close() },
        ),
      )
    }
  }
  panels
}

///|
/// Lay the UiNative tree out at the card's target size and re-fit the
/// native custom views (editors).
fn Panels::relayout_content(self : Panels) -> Unit {
  self.card_root.relayout()
  for _, ed in self.editors {
    ed.layout_fill()
  }
}

///|
/// Where the card rests in the canvas: its pinned point a margin in from
/// the canvas edge.
fn Panels::resting_card(self : Panels) -> @core.PanelFrame {
  self.pin.rest(
    canvas_w=self.canvas_w,
    canvas_h=self.canvas_h,
    margin=self.margin,
    w=self.card_w,
    h=self.card_h,
  )
}

///|
/// Present one card sample: backdrop, clip and root move as layers inside
/// the still canvas window (no window resize, no relayout); the root keeps
/// its target-size layout, held at the card's pinned point inside the clip.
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
  @QuartzCore.CATransaction::begin()
  @QuartzCore.CATransaction::set_disable_actions(true)
  let r = rect_of(f)
  let radius = if self.note_shape {
    @ui.note_radius
  } else {
    panel_corner_radius(f.h)
  }
  self.backdrop.set_frame(r, radius)
  self.clip.set_frame(r)
  if self.clip.layer() is Some(layer) {
    layer.set_corner_radius(radius)
  }
  if self.root_view is Some(root) {
    let (w, h) = self.layout_size.val
    let (rx, ry) = match self.pin {
      BottomCentre => ((f.w - w) * 0.5, 0.0)
      TopLeft => (0.0, f.h - h)
      BottomLeft => (0.0, 0.0)
    }
    root.set_frame(@CoreFoundation.CGRect::new(rx, ry, w, h))
  }
  @QuartzCore.CATransaction::commit()
}

///|
/// Resize the canvas window so the card (and anything a tween passes
/// through) fits with margins, keeping the card's pinned point fixed on
/// screen. Only grows while the card is on screen; it is rare and never per
/// frame. Offscreen, the window is exactly the card.
fn Panels::fit_canvas(self : Panels, w : Double, h : Double) -> Unit {
  let need_w = w + 2.0 * self.margin
  let need_h = h + 2.0 * self.margin
  let (cw, ch) = if self.offscreen || !self.on_screen {
    (need_w, need_h)
  } else {
    (need_w.max(self.canvas_w), need_h.max(self.canvas_h))
  }
  if cw == self.canvas_w && ch == self.canvas_h {
    return
  }
  let old = self.card_win.frame()
  let (ox, oy) = self.pin.grow_shift(cw - self.canvas_w, ch - self.canvas_h)
  self.card_win.set_frame(
    @CoreFoundation.CGRect::new(old.origin.x + ox, old.origin.y + oy, cw, ch),
    display=false,
  )
  self.canvas_w = cw
  self.canvas_h = ch
  self.presented = self.presented.offset(-ox, -oy)
  for i, t in self.tweens {
    self.tweens[i] = {
      ..t,
      from: t.from.offset(-ox, -oy),
      to: t.to.offset(-ox, -oy),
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
fn Panels::finish_tweens(self : Panels) -> Unit {
  if self.tween_exits {
    self.tween_exits = false
    self.card_win.order_out()
    self.on_screen = false
    self.apply_card(self.resting_card(), 1.0)
    // The display link rides on the card: a voice line still drawing under
    // its passage moves to the timer.
    self.ensure_frames()
  }
}

///|
fn is_live_voice(mode : @core.Mode) -> Bool {
  mode is (Recording(_, ..) | Transcribing(_, ..))
}

///|
/// Live voice is on screen, as the capsule or as the line under a passage:
/// the meter is polled.
fn Panels::voice_live(self : Panels) -> Bool {
  is_live_voice(self.current_mode.val) &&
  (self.card_visible || self.underline.is_shown())
}

///|
/// Frames are needed while voice is live (meter polling), a card tween runs,
/// or any UiNative animation (AnimValue, layout or style transition) is in
/// flight.
fn Panels::needs_frames(self : Panels) -> Bool {
  self.voice_live() ||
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
  } else if self.link_running {
    // The card is gone: its display link no longer fires.
    if self.display_link is Some(link) {
      link.set_paused(true)
    }
    self.link_running = false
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
  link.set_preferred_frame_rate_range((60.0, 120.0, 120.0))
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
  if self.card_root.has_active_animations() {
    ignore(self.card_root.advance_frame_ms(dt))
    self.card_root.flush()
  }
  if self.voice_live() {
    self.meter_accum_ms += dt
    let period = @core.meter_tick_ms.to_double()
    if self.meter_accum_ms >= period {
      self.meter_accum_ms = (self.meter_accum_ms - period).min(period)
      // The world's meter (and with it the line under a passage) advances
      // through the render this tick causes.
      (self.on_meter_tick)(@sys.sp_speech_level())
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
/// The system appearance: dark when macOS is in Dark Mode. Read from the
/// global `AppleInterfaceStyle` setting, not the app's own appearance, which
/// its panels and status item can skew.
pub fn system_theme() -> @ui.Theme {
  match
    @Foundation.NSUserDefaults::standard_user_defaults().string_for_key(
      "AppleInterfaceStyle",
    ) {
    Some(style) if style.contains("Dark") => Dark
    _ => Light
  }
}

///|
/// The theme for `appearance` (the config's choice): the system's own when it
/// follows the system.
fn theme_for(appearance : @core.Appearance) -> @ui.Theme {
  match appearance {
    System => system_theme()
    Light => Light
    Dark => Dark
  }
}

///|
/// Follow the configured appearance (or the offscreen override): recast
/// every surface when it changes. True when it changed.
fn Panels::sync_theme(self : Panels) -> Bool {
  let appearance = match self.last_world {
    Some(w) => w.record.config.appearance
    None => System
  }
  let theme = self.theme_override.unwrap_or(theme_for(appearance))
  guard self.theme != Some(theme) else { return false }
  self.theme = Some(theme)
  self.backdrop.set_theme(theme)
  self.underline.set_theme(theme)
  self.tally.set_theme(theme)
  self.card_root.send(@ui.CardMsg::SetTheme(theme))
  true
}

///|
/// Check the system appearance between renders (macOS switching to Dark
/// Mode at sunset, say) and redraw when it changed.
pub fn Panels::follow_appearance(self : Panels) -> Unit {
  if self.sync_theme() && self.last_world is Some(world) {
    self.render(world)
  }
}

///|
/// Offscreen shots only: render every surface in `theme`.
pub fn Panels::force_theme(self : Panels, theme : @ui.Theme) -> Unit {
  guard self.offscreen else { return }
  self.theme_override = Some(theme)
  ignore(self.sync_theme())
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
/// Screen frame the resting card belongs in: beside its passage, or at the
/// bottom centre of the screen under the pointer.
fn Panels::card_home(self : Panels) -> @core.PanelFrame {
  match self.passage {
    Some(p) =>
      @core.card_by_passage(
        self.pin,
        p,
        w=self.card_w,
        h=self.card_h,
        inset=if self.note_shape { note_inset } else { passage_inset },
        screen=visible_frame_at(@CoreFoundation.CGPoint::new(p.x, p.y + p.h)),
      )
    None => bottom_centre_frame(self.card_w, self.card_h)
  }
}

///|
/// Canvas origin that puts the resting card at `card_home`.
fn Panels::summon_origin(self : Panels) -> @CoreFoundation.CGPoint {
  let home = self.card_home()
  let rest = self.resting_card()
  @CoreFoundation.CGPoint::new(home.x - rest.x, home.y - rest.y)
}

///|
/// Decide what the card for `mode` is tied to: the selected passage where
/// the app reports its bounds (exact or approximate), the pointer where it
/// reports a selection but no bounds, nothing (bottom centre) when the note
/// has no quote. Only exact geometry sets `beside_passage`; exact and usable
/// approximate geometry set `uses_underline`.
fn Panels::tie_card(self : Panels, world : @core.World) -> Unit {
  if mode_element(world.mode) is Some(anchor) {
    self.tie_element(anchor)
    return
  }
  self.passage_is_element = false
  let has_quote = self.rail is Some(_) && rail_wanted(world)
  let snap = match self.rail {
    Some(rail) if has_quote => rail.snapshot()
    _ => None
  }
  let (bounds, approximate, underline_usable) = match snap {
    Some((b, line, source_h, approximate)) =>
      (Some(b), approximate, underline_usable_for(line, source_h, approximate))
    None => (None, false, false)
  }
  self.passage_tie = @core.PassageTie::classify(
    has_quote~,
    has_geometry=bounds is Some(_),
    approximate~,
    underline_usable~,
  )
  self.passage = match self.passage_tie {
    Exact | Approximate(..) => bounds
    Pointer => Some(pointer_passage())
    Free => None
  }
  self.pin = match self.passage {
    Some(p) =>
      @core.pin_for_passage(
        p,
        reserve_h=passage_reserve_h,
        screen=visible_frame_at(@CoreFoundation.CGPoint::new(p.x, p.y + p.h)),
      )
    None => BottomCentre
  }
}

///|
/// Offscreen shots only (there is no selection to read): render the next
/// cards as if they sat beside a passage `passage_w` wide, or at the pointer
/// with `None`.
pub fn Panels::stage_passage(
  self : Panels,
  passage_w : Double?,
  last_line? : @core.PanelFrame,
  approximate~ : Bool = false,
) -> Unit {
  guard self.offscreen else { return }
  self.passage_tie = @core.PassageTie::classify(
    has_quote=true,
    has_geometry=passage_w is Some(_),
    approximate~,
    underline_usable=last_line is Some(_),
  )
  self.passage = passage_w.map(w => { x: 0.0, y: 0.0, w, h: 20.0, })
  self.staged_line = last_line
}

///|
/// Offscreen shots only: draw `view` under the voice line, at `rect` in
/// screen points (y up), as the page the passage is on.
pub fn Panels::stage_backdrop(
  self : Panels,
  view : @AppKit.NSView,
  rect : @core.PanelFrame,
) -> Unit {
  guard self.offscreen else { return }
  self.underline.stage_backdrop(view, rect)
}

///|
/// Offscreen shots only: write the voice line (over its staged backdrop).
pub fn Panels::capture_underline_png(self : Panels, path : String) -> Bool {
  self.offscreen && self.underline.capture_png(path)
}

///|
/// Opacity of the voice tab's sphere, if the tab is up.
pub fn Panels::voice_dot_opacity(self : Panels) -> Double? {
  self.underline.dot_opacity()
}

///|
/// What the line under the passage shows, if it is up.
pub fn Panels::underline_state(self : Panels) -> @core.Underline? {
  self.underline.state()
}

///|
/// Offscreen shots only: draw `view` under the tally at `rect`, anchored to
/// `screen`'s right edge.
pub fn Panels::stage_tally_backdrop(
  self : Panels,
  view : @AppKit.NSView,
  rect : @core.PanelFrame,
  screen~ : @core.PanelFrame,
) -> Unit {
  guard self.offscreen else { return }
  self.tally.stage_backdrop(view, rect, screen~)
}

///|
/// Offscreen shots only: write the tally overlay (over its staged backdrop).
pub fn Panels::capture_tally_png(self : Panels, path : String) -> Bool {
  self.offscreen && self.tally.capture_png(path)
}

///|
/// What the edge tally shows, if it is up.
pub fn Panels::tally_state(self : Panels) -> @core.Tally? {
  self.tally.state()
}

///|
/// The edge tally is currently visible.
pub fn Panels::tally_shown(self : Panels) -> Bool {
  self.tally.is_shown()
}

///|
/// Exercise the tally's `⌘Z` chip click handler (offscreen smoke checks).
pub fn Panels::click_tally_undo(self : Panels) -> Unit {
  self.tally.trigger_undo()
}

///|
/// Handle a mouse-down while a voice transcript preview may be open: clicking
/// inside edits the transcript (consuming the click), clicking outside closes
/// the preview via `PreviewElapsed` while keeping the note (never consuming
/// the click). Returns `true` only when the click should be consumed.
pub fn Panels::handle_preview_click(
  self : Panels,
  inside_preview~ : Bool,
) -> Bool {
  match @core.preview_click_event(self.current_mode.val, inside_preview~) {
    Some(ev) => {
      (self.emit)(@ui.Core(ev))
      inside_preview
    }
    None => false
  }
}

///|
/// Whether the edge tally's slips panel is currently unfurled.
pub fn Panels::slips_shown(self : Panels) -> Bool {
  self.tally.slips_shown()
}

///|
/// The slips `AppKitSurface`, once created (used by offscreen smoke checks).
pub fn Panels::slips_surface(self : Panels) -> @UiAppKit.AppKitSurface? {
  self.tally.slips_surface()
}

///|
/// Send a `CardMsg` to the slips UI (used by offscreen smoke/shots).
pub fn Panels::send_slips(self : Panels, msg : @ui.CardMsg) -> Unit {
  self.tally.send_slips(msg)
}

///|
/// Flush and relayout the slips UI (used by offscreen smoke/shots).
pub fn Panels::flush_slips(self : Panels) -> Unit {
  self.tally.flush_slips()
}

///|
/// Offscreen shots only: stage slip `idx` as actively being edited in place.
pub fn Panels::stage_editing_slip(self : Panels, idx : Int32?) -> Unit {
  self.tally.stage_editing_slip(idx)
}

///|
/// Screen frame of the tally tab (AppKit points, y up).
pub fn Panels::tally_frame(self : Panels) -> @core.PanelFrame {
  self.tally.tab_frame()
}

///|
/// Screen frame of the slips column (AppKit points, y up).
pub fn Panels::slips_frame(self : Panels) -> @core.PanelFrame {
  self.tally.slips_frame()
}

///|
/// The card is on screen (not hidden behind the line under a passage).
pub fn Panels::card_shown(self : Panels) -> Bool {
  self.card_visible
}

///|
/// The last line of the passage the note is tied to, in AppKit screen
/// points, when the tie uses the voice underline (exact geometry, or usable
/// approximate geometry).
fn Panels::passage_last_line(self : Panels) -> @core.PanelFrame? {
  guard self.passage_tie.uses_underline() else { return None }
  match self.rail {
    Some(rail) => rail.last_line()
    None => self.staged_line
  }
}

///|
/// Show, update or hide the voice tab for `world`, under the passage or, for
/// a take with no passage, floating at the bottom of the screen; true when it
/// stands in for the card.
fn Panels::sync_underline(self : Panels, world : @core.World) -> Bool {
  let anchor : @core.TabAnchor? = if mode_element(world.mode) is Some(el) {
    // Under the pointed-at element, or floating when it is too big.
    let line = if self.offscreen {
      self.staged_line
    } else {
      element_tab_line(el, screens=visible_screen_frames())
    }
    match line {
      Some(l) => Some(Under(l))
      None =>
        if world.mode is (Recording(_, ..) | Transcribing(_, ..)) {
          Some(Floor)
        } else {
          None
        }
    }
  } else if @core.floats_voice_tab(world.mode) {
    Some(Floor)
  } else {
    match self.passage_last_line() {
      Some(line) if rail_wanted(world) => Some(Under(line))
      _ => None
    }
  }
  let under = anchor.bind(a => {
    @core.underline_for(world.mode, world.voice, world.meter).map(u => (u, a))
  })
  match under {
    Some((u, anchor)) => {
      self.underline.set(u, anchor, reduce_motion=self.reduce_motion.val)
      self.underline.set_clickable(world.mode.is_latched_stack_take())
      u.hides_card()
    }
    None => {
      self.underline.hide()
      self.underline.set_clickable(false)
      false
    }
  }
}

///|
/// A passage-tied recording ended in a notice: no pill. The tab shakes and
/// fades with `nothing heard` or the failure notice; the bracket goes with it.
fn Panels::nothing_heard(self : Panels, notice : String) -> Unit {
  self.underline.nothing_heard(notice, reduce_motion=self.reduce_motion.val, fn() {
    if self.current_mode.val is Notice(_, ..) && self.rail is Some(rail) {
      rail.clear()
    }
  })
}

///|
/// Move the canvas so the resting card is back at `card_home`. With
/// `continuous`, the card as presented stays where it is on screen and the
/// next tween carries it home; without, it moves with the canvas at once.
fn Panels::rehome(self : Panels, continuous~ : Bool) -> Unit {
  let o = self.summon_origin()
  let f = self.card_win.frame()
  let dx = o.x - f.origin.x
  let dy = o.y - f.origin.y
  if dx == 0.0 && dy == 0.0 {
    return
  }
  self.card_win.set_frame(
    @CoreFoundation.CGRect::new(o.x, o.y, f.size.width, f.size.height),
    display=false,
  )
  if continuous {
    self.presented = self.presented.offset(-dx, -dy)
  }
}

///|
/// One follow poll: when the passage moved (scrolling, new output) or upgraded
/// from approximate/pointer geometry to exact bounds, the rail and the card
/// move with it.
fn Panels::follow_passage(self : Panels) -> Unit {
  guard self.rail is Some(rail) &&
    self.passage_tie.should_follow(awaiting_exact=rail.awaiting_exact()) &&
    (self.card_visible || self.underline.is_shown()) else {
    return
  }
  if self.follow_skip > 0 {
    self.follow_skip -= 1
    return
  }
  let prev_tie = self.passage_tie
  let t0 = @QuartzCore.ca_current_media_time()
  let moved = rail.refresh()
  let cost = @QuartzCore.ca_current_media_time() - t0
  // Slow apps are asked less often: Accessibility stays under ~5% of the
  // main thread.
  self.follow_skip = @core.follow_skip_ticks(cost, period_s=follow_period_s)
  if moved && rail.snapshot() is Some((b, line, source_h, approximate)) {
    let next_tie = @core.PassageTie::classify(
      has_quote=!(prev_tie is Free),
      has_geometry=true,
      approximate~,
      underline_usable=underline_usable_for(line, source_h, approximate),
    )
    if next_tie != prev_tie {
      // One-time upgrade from approximate or pointer geometry to exact bounds
      // (or approximate usability change while scrolling): re-anchor the note
      // and bracket, then re-render. When the underline is already showing and
      // stays enabled (Approximate(underline=true) -> Exact), render moves the
      // underline directly without flashing the capsule or restarting the
      // waveform.
      let old_pin = self.pin
      self.passage_tie = next_tie
      self.passage = Some(b)
      self.pin = @core.pin_for_passage(
        b,
        reserve_h=passage_reserve_h,
        screen=visible_frame_at(@CoreFoundation.CGPoint::new(b.x, b.y + b.h)),
      )
      if self.pin != old_pin {
        self.apply_card(self.resting_card(), self.presented_alpha)
      }
      self.rehome(continuous=false)
      if self.last_world is Some(w) {
        self.render(w)
      }
      if self.underline.state() is Some(Ended(_)) &&
        self.passage_tie.uses_underline() {
        self.underline.move_to(line, reduce_motion=self.reduce_motion.val)
      }
    } else {
      self.passage = Some(b)
      if self.on_screen {
        self.rehome(continuous=false)
      }
      if self.passage_tie.uses_underline() {
        self.underline.move_to(line, reduce_motion=self.reduce_motion.val)
      }
    }
  } else if !self.passage_tie.should_follow(
      awaiting_exact=rail.awaiting_exact(),
    ) {
    self.sync_follow()
  }
}

///|
/// Run the follow poll while a visible card or voice line tracks passage
/// geometry (exact or approximate), or while pointer fallback awaits exact
/// bounds after enabling `AXEnhancedUserInterface`.
fn Panels::sync_follow(self : Panels) -> Unit {
  let awaiting = match self.rail {
    Some(rail) => rail.awaiting_exact()
    None => false
  }
  let want = self.passage_tie.should_follow(awaiting_exact=awaiting) &&
    !self.passage_is_element &&
    (self.card_visible || self.underline.is_shown()) &&
    !self.offscreen
  if want && self.follow_timer is None {
    self.follow_skip = 0
    self.follow_timer = Some(
      self.timers.every(follow_period_s, fn(_t) { self.follow_passage() }),
    )
  } else if !want && self.follow_timer is Some(t) {
    t.invalidate()
    self.follow_timer = None
  }
}

///|
/// How often a point take re-aims at the element under the pointer.
let aim_period_s : Double = 0.066

///|
/// How often a latched take re-reads the selection for a split.
let reselect_period_s : Double = 0.25

///|
/// Whether the take moved to a new passage between two renders: both
/// recordings, now about the selected text, with a different quote.
fn take_reselected(prev : @core.Mode, next : @core.Mode) -> Bool {
  match (prev, next) {
    (Recording(a, ..), Recording(b, ..)) =>
      a.quote() != b.quote() && !b.pointing()
    _ => false
  }
}

///|
/// Whether a point mark opened a new element part between two renders.
fn take_marked(prev : @core.Mode, next : @core.Mode) -> Bool {
  match (prev, next) {
    (Recording(a, closed=before, ..), Recording(b, closed=after, ..)) =>
      b.pointing() && (after.length() > before.length() || !a.pointing())
    _ => false
  }
}

///|
/// A point mark leaves the last part behind: drop its passage or element so
/// nothing follows it, and aim afresh.
fn Panels::release_part(self : Panels) -> Unit {
  if self.rail is Some(rail) {
    rail.clear()
  }
  self.passage_tie = @core.Free
  self.passage_is_element = false
  self.passage = None
  self.aim_locked = false
  if self.aim_timer is Some(t) {
    t.invalidate()
    self.aim_timer = None
  }
}

///|
/// Re-aims at a pointer that has not moved while the app still answers with
/// only a page or window (a fresh Electron or Chromium tree fills in).
let aim_retries_max : Int32 = 15

///|
/// What the note in `mode` points at (`Off` for every mode without a draft).
pub fn mode_aim(mode : @core.Mode) -> @core.Aim {
  match mode {
    Recording(d, ..)
    | Transcribing(d, ..)
    | Drafting(d, ..)
    | VoiceSetup(d, ..) =>
      match d.target {
        Seeking => Seeking
        Element(el) => On(el)
        Free | Passage(_) => Off
      }
    _ => Off
  }
}

///|
/// The element a point note is about while it is being taken or typed, once
/// one has answered.
pub fn mode_element(mode : @core.Mode) -> @core.ElementAnchor? {
  match mode_aim(mode) {
    On(el) => Some(el)
    Off | Seeking => None
  }
}

///|
/// The take hears a word now: the newest quarter second clears the speech
/// gate (the same test that lights the voice tab's sphere), so older levels
/// in the meter cannot lock the aim before you speak.
fn heard_speech(meter : @core.Meter) -> Bool {
  @core.voice_dot_opacity(meter.levels) >= 1.0
}

///|
fn coarse_anchor(a : @core.ElementAnchor) -> Bool {
  a.role == "page" || a.role == "window"
}

///|
/// What the ring marks: the aim of the take or note, and while a point note's
/// transcript shows, the element it was spoken about (the note above it has
/// no line naming it).
fn ring_aim(world : @core.World) -> @core.Aim {
  match world.mode {
    VoicePreview(..) =>
      match world.preview_note().bind(fn(note) { note.element() }) {
        Some(el) => On(el)
        None => Off
      }
    mode => mode_aim(mode)
  }
}

///|
/// Whether the aim loop hit-tests for `mode`: a point take until its first
/// word locks the element, and a typed point note until its first element
/// answers.
fn Panels::aiming(self : Panels, mode : @core.Mode) -> Bool {
  match mode {
    Recording(d, ..) => d.pointing() && !self.aim_locked
    Drafting(d, ..) | VoiceSetup(d, ..) => d.target is Seeking
    _ => false
  }
}

///|
/// Tie the card to a pointed-at element as to an approximate passage (no
/// rail, no follow).
fn Panels::tie_element(self : Panels, anchor : @core.ElementAnchor) -> Unit {
  let b = element_frame(anchor)
  let line = element_tab_line(anchor, screens=visible_screen_frames())
  self.passage_is_element = true
  self.passage_tie = Approximate(underline=line is Some(_))
  self.passage = Some(b)
  self.pin = @core.pin_for_passage(
    b,
    reserve_h=passage_reserve_h,
    screen=visible_frame_at(@CoreFoundation.CGPoint::new(b.x, b.y + b.h)),
  )
}

///|
/// Ring the element a point note is about (or show the seeking chip at the
/// pointer until one answers; hidden for every other note), lock it once the
/// take hears a word, and run the aim loop until then.
fn Panels::sync_element(self : Panels, world : @core.World) -> Unit {
  match ring_aim(world) {
    On(anchor) => {
      if !self.offscreen {
        self.ring.show(anchor)
        let frame = element_frame(anchor)
        if !self.card_visible && self.passage != Some(frame) {
          // Found or re-aimed while the card is away (a voice take): the
          // card that comes back (the transcript) sits by this element. A
          // card on screen is never moved under the user's typing.
          self.tie_element(anchor)
        }
      }
      if world.mode is Recording(_, ..) &&
        !self.aim_locked &&
        heard_speech(world.meter) {
        self.aim_locked = true
      }
    }
    Seeking =>
      if !self.offscreen {
        self.ring.show_seeking(@AppKit.NSEvent::mouse_location())
      }
    Off => {
      self.ring.hide()
      self.aim_locked = false
    }
  }
  let want = !self.offscreen && self.aiming(world.mode)
  if want && self.aim_timer is None {
    self.aim_pointer = pointer_ax_point()
    self.aim_retries = match mode_aim(world.mode) {
      On(a) if coarse_anchor(a) => aim_retries_max
      _ => 0
    }
    self.aim_timer = Some(
      self.timers.every(aim_period_s, fn(_t) { self.aim() }),
    )
  } else if !want && self.aim_timer is Some(t) {
    t.invalidate()
    self.aim_timer = None
  }
}

///|
/// One aim tick. A seeking note hit-tests every tick until an element
/// answers (and its chip follows the pointer); a note on an element
/// hit-tests again when the pointer moved, or a few more times while the app
/// still answers with only a page or window.
fn Panels::aim(self : Panels) -> Unit {
  let mode = self.current_mode.val
  guard self.aiming(mode) else { return }
  let pt = pointer_ax_point()
  let moved = pt != self.aim_pointer
  self.aim_pointer = pt
  let cur = match mode_aim(mode) {
    Off => return
    Seeking => {
      if moved {
        self.ring.show_seeking(@AppKit.NSEvent::mouse_location())
      }
      None
    }
    On(cur) => {
      if moved {
        self.aim_retries = aim_retries_max
      } else if self.aim_retries <= 0 {
        return
      } else {
        self.aim_retries -= 1
      }
      Some(cur)
    }
  }
  let allow = match self.last_world {
    Some(w) => w.record.config.browser_enhanced_accessibility
    None => true
  }
  guard element_at(pt.0, pt.1, allow_enhanced_ui=allow) is Some(next) else {
    return
  }
  if !coarse_anchor(next) {
    self.aim_retries = 0
  }
  match cur {
    Some(c) if next.frame == c.frame && next.headline() == c.headline() => ()
    _ => (self.emit)(@ui.Core(@core.AimElement(next)))
  }
}

///|
/// Run the selection watcher while a latched stack take can split, modelled
/// on the aim loop: a timer that exists only in that mode.
fn Panels::sync_reselect(self : Panels, world : @core.World) -> Unit {
  let want = !self.offscreen && world.mode.splits_on_selection()
  if want && self.reselect_timer is None {
    // A take about a passage (or nothing) started on that selection. A point
    // take never read one, so its first read is the baseline.
    let seen = match world.mode {
      Recording(d, ..) if !d.pointing() => Some(d.quote())
      _ => None
    }
    self.selection_watch = @core.SelectionWatch::new(seen?)
    self.reselect_skip = 0
    self.reselect_timer = Some(
      self.timers.every(reselect_period_s, fn(_t) { self.reselect() }),
    )
  } else if !want && self.reselect_timer is Some(t) {
    t.invalidate()
    self.reselect_timer = None
  }
}

///|
/// One watcher tick: read the frontmost selection (never our own card) and
/// emit a `Reselect` once two reads agree, dated by the watch to the first.
fn Panels::reselect(self : Panels) -> Unit {
  guard self.current_mode.val.splits_on_selection() else { return }
  guard @sys.sp_frontmost_pid() != @sys.sp_own_pid() else { return }
  if self.reselect_skip > 0 {
    self.reselect_skip -= 1
    return
  }
  let t0 = @QuartzCore.ca_current_media_time()
  let read = @sys.sp_selection_read()
  // Slow apps are asked less often, as the follow poll does.
  self.reselect_skip = @core.follow_skip_ticks(
    @QuartzCore.ca_current_media_time() - t0,
    period_s=reselect_period_s,
  )
  let (watch, ev) = self.selection_watch.read(
    read~,
    frame=@sys.sp_speech_frame_count(),
  )
  self.selection_watch = watch
  if ev is Some(event) {
    (self.emit)(@ui.Core(event))
  }
}

///|
/// Offscreen shots only: ring `frame` (screen points, y up) with `chip`
/// text over `backdrop` on a stand-in `screen`.
pub fn Panels::stage_element_ring(
  self : Panels,
  frame : @core.PanelFrame,
  chip : String,
  screen~ : @core.PanelFrame,
  backdrop? : (@AppKit.NSView, @core.PanelFrame),
) -> Unit {
  guard self.offscreen else { return }
  self.ring.stage(frame, chip, screen~, backdrop?)
}

///|
/// Offscreen shots only: write the ring overlay to a PNG.
pub fn Panels::capture_ring_png(self : Panels, path : String) -> Bool {
  self.offscreen && self.ring.capture_png(path)
}

///|
/// Whether the element ring is up.
pub fn Panels::ring_shown(self : Panels) -> Bool {
  self.ring.is_shown()
}

///|
/// Modes whose card is about the captured selection.
pub fn rail_wanted(world : @core.World) -> Bool {
  match world.mode {
    Recording(d, ..)
    | Transcribing(d, ..)
    | Drafting(d, ..)
    | VoiceSetup(d, ..) => !d.quote().is_empty()
    VoicePreview(..) =>
      world
      .preview_note()
      .map(fn(note) { !note.quote().is_empty() })
      .unwrap_or(false)
    _ => false
  }
}

///|
/// Selection bookkeeping for one render, before the card takes focus:
/// snapshot rects when a note starts, forget them when it ends.
fn Panels::sync_rail(
  self : Panels,
  prev : @core.Mode,
  next : @core.Mode,
  allow_enhanced_ui~ : Bool,
) -> Unit {
  guard self.rail is Some(rail) else { return }
  if @core.mode_ends_note(next) {
    rail.clear()
    return
  }
  if @core.note_starts(prev~, next~) {
    // A point note (seeking or on its element) has no selection to read.
    if mode_aim(next) != Off {
      rail.clear()
    } else {
      rail.capture(allow_enhanced_ui~)
    }
  } else if take_reselected(prev, next) {
    // The take split onto a new passage: snapshot it as a fresh note would.
    rail.capture(allow_enhanced_ui~)
  }
}

///|
pub fn Panels::render(self : Panels, world : @core.World) -> Unit {
  let true_prev_mode = self.current_mode.val
  let prev_world = self.last_world
  let was_visible = self.card_visible
  // Visibility-based previous mode is only for the card's motion (summon vs
  // morph); starting a note and capturing the selection always use
  // `true_prev_mode` so a hidden card/underline never re-triggers capture.
  let was_shown = was_visible || self.underline.is_shown()
  let motion_prev_mode = if was_shown { true_prev_mode } else { @core.Idle }
  let prev_count = self.note_count
  let next_count = world.active_stack().notes.length()
  self.note_count = next_count
  self.current_mode.val = world.mode
  self.last_world = Some(world)
  self.sync_reduce_motion()
  ignore(self.sync_theme())
  self.tally.sync(world, reduce_motion=self.reduce_motion.val)
  if take_marked(true_prev_mode, world.mode) {
    self.release_part()
  }
  self.sync_element(world)
  self.sync_reselect(world)
  if self.underline.is_shown() &&
    world.mode is Notice(notice, ..) &&
    (
      true_prev_mode is (Recording(_, ..) | Transcribing(_, ..)) ||
      self.underline.state() is Some(Ended(_))
    ) {
    if !(self.underline.state() is Some(Ended(_))) {
      self.nothing_heard(notice)
    }
    return
  }
  self.sync_rail(
    true_prev_mode,
    world.mode,
    allow_enhanced_ui=world.record.config.browser_enhanced_accessibility,
  )
  let transition = @core.classify_transition(
    prev=motion_prev_mode,
    next=world.mode,
    prev_count~,
    next_count~,
  )
  // A note that starts (or receives a late fallback quote) picks where it
  // lives. A note starting somewhere other than where the card already is does
  // not morph across the screen: the old card is cut and the new one summoned.
  let mut fresh = !was_visible && !self.on_screen
  let starts_note = @core.note_starts(prev=true_prev_mode, next=world.mode)
  let gained_quote = !prev_world.map(rail_wanted).unwrap_or(false) &&
    rail_wanted(world)
  if !self.offscreen &&
    !@core.mode_hides_card(world.mode) &&
    (
      starts_note ||
      gained_quote ||
      take_reselected(true_prev_mode, world.mode) ||
      (@core.mode_ends_note(world.mode) && !was_shown && !self.on_screen)
    ) {
    let old_pin = self.pin
    self.tie_card(world)
    // A take that split onto a new passage hops without flashing the card:
    // `sync_underline` below re-anchors the same tab, meter and timer.
    if !fresh &&
      !take_reselected(true_prev_mode, world.mode) &&
      !(old_pin is BottomCentre && self.pin is BottomCentre) {
      self.tweens.clear()
      self.tween_exits = false
      self.card_win.order_out()
      self.on_screen = false
      fresh = true
    }
  }
  if @core.mode_ends_note(world.mode) {
    self.passage_tie = @core.Free
    self.passage_is_element = false
  }
  let underline_only = self.sync_underline(world)
  if @core.mode_hides_card(world.mode) || underline_only {
    if was_visible {
      self.card_visible = false
      self.stop_hints()
      self.hide_card(transition)
    }
    self.sync_follow()
    self.ensure_frames()
    return
  }
  let tie = self.passage_tie
  self.card_root.send(@ui.CardMsg::SetPassageTie(tie))
  let note = @ui.shows_note(world, tie.uses_underline())
  self.note_shape = note
  self.backdrop.set_material(@ui.card_material(world))
  let text_h = self.note_text_h.val
  let target_w = card_width_for_world(world, self.passage, tie)
  let target_h = card_height_for_world(world, tie, text_h)
  let geom_changed = target_w != self.card_w || target_h != self.card_h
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
  } else if fresh {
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
  } else if !was_visible || geom_changed || transition is ShakeThenMorph {
    // Morph (also a summon caught mid-exit): retarget from the presented
    // rect toward the new rest at the same pinned point.
    self.fit_canvas(
      target_w.max(self.presented.w) + 24.0,
      target_h.max(self.presented.h) + 24.0,
    )
    if self.passage is Some(_) {
      // A card that grew past the screen edge slides back inside.
      self.rehome(continuous=true)
    }
    let kind : @core.PanelTransition = match transition {
      ShakeThenMorph | Morph => transition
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
    if !was_visible || fresh {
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
  self.sync_follow()
  self.ensure_frames()
  // The editor learns its text height only once it holds the new text (a
  // body set from outside, such as a transcript to edit): size again to it.
  if note &&
    self.note_text_h.val != text_h &&
    card_height_for_world(world, tie, self.note_text_h.val) != target_h {
    self.render(world)
  }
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
pub fn Panels::close(self : Panels) -> Unit {
  if self.terminate_sub is Some(sub) {
    sub.cancel()
    self.terminate_sub = None
  }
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
  if self.global_preview_mouse_monitor is Some(mon) {
    @AppKit.NSEvent::remove_monitor(mon)
    self.global_preview_mouse_monitor = None
  }
  for _, ed in self.editors {
    ed.destroy()
  }
  self.editors.clear()
  self.card_win.order_out()
  if self.rail is Some(rail) {
    rail.close()
  }
  @sys.sp_restore_enhanced_ui()
  self.underline.close()
  self.ring.close()
  if self.aim_timer is Some(t) {
    t.invalidate()
    self.aim_timer = None
  }
  if self.reselect_timer is Some(t) {
    t.invalidate()
    self.reselect_timer = None
  }
  self.tally.close()
  self.card_root.dispose()
  self.card_surface.close()
}
