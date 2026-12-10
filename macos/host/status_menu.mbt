///|
/// Slim escape-hatch menu bar item: active stack switcher, Paste, Undo Paste,
/// and native Settings.

///|
pub struct StatusMenu {
  priv tray : @AppKit.SystemTrayItem
  priv mut shown_key : String
  priv on_event : (@core.Event) -> Unit
  priv on_quit : () -> Unit
}

///|
pub fn StatusMenu::new(
  on_event~ : (@core.Event) -> Unit,
  on_quit~ : () -> Unit,
) -> StatusMenu {
  let tray = @AppKit.SystemTrayItem::new(icon=mark_image(), tooltip="Sendpoint")
  { tray, shown_key: "", on_event, on_quit, }
}

///|
/// The Sendpoint mark for the menu bar: the bracket, pill and sphere of
/// `web/public/icon.svg`, at that file's coordinates (a 200-unit box, y down).
/// It is a template image, so the menu bar tints it for a light or dark bar.
/// A template has one colour: the glass pill is drawn at part strength to stay
/// apart from the graphite bracket, and the sphere is not crimson.
fn mark_image() -> @AppKit.NSImage {
  // The three shapes together span x 45..159.5 and y 40.5..159 in the icon.
  let height = 15.0
  let s = height / 118.5
  let pt = fn(x : Double, y : Double) {
    @CoreFoundation.CGPoint::new((x - 45.0) * s, (y - 40.5) * s)
  }
  // The bracket's outline: each corner is a line to its first point, then a
  // curve round its control point to its second.
  let corners : Array[((Double, Double), (Double, Double), (Double, Double))] = [
    ((98.0, 40.5), (100.0, 40.5), (100.0, 42.5)),
    ((100.0, 54.5), (100.0, 56.5), (98.0, 56.5)),
    ((67.0, 56.5), (61.0, 56.5), (61.0, 62.5)),
    ((61.0, 137.0), (61.0, 143.0), (67.0, 143.0)),
    ((98.0, 143.0), (100.0, 143.0), (100.0, 145.0)),
    ((100.0, 157.0), (100.0, 159.0), (98.0, 159.0)),
    ((58.0, 159.0), (45.0, 159.0), (45.0, 146.0)),
    ((45.0, 53.5), (45.0, 40.5), (58.0, 40.5)),
  ]
  @AppKit.NSImage::image_with_size(
    @CoreFoundation.CGSize::new(114.5 * s, height),
    flipped=true,
    drawing_handler=fn(_rect) {
      @AppKit.NSColor::black_color().set_fill()
      let bracket = @AppKit.NSBezierPath::bezier_path()
      bracket.move_to_point(pt(58.0, 40.5))
      for corner in corners {
        let (from, control, to) = corner
        bracket.line_to_point(pt(from.0, from.1))
        bracket.curve_to_point(
          pt(to.0, to.1),
          control_point=pt(control.0, control.1),
        )
      }
      bracket.close_path()
      bracket.fill()
      let sphere = pt(87.0, 105.4)
      @AppKit.NSBezierPath::bezier_path_with_oval_in_rect(
        @CoreFoundation.CGRect::new(sphere.x, sphere.y, 26.8 * s, 26.8 * s),
      ).fill()
      @AppKit.NSColor::color_with_white(0.0, alpha=0.55).set_fill()
      let pill = pt(87.5, 67.5)
      @AppKit.NSBezierPath::bezier_path_with_rounded_rect(
        @CoreFoundation.CGRect::new(pill.x, pill.y, 72.0 * s, 26.0 * s),
        x_radius=13.0 * s,
        y_radius=13.0 * s,
      ).fill()
      true
    },
  )
}

///|
fn shortcut_key_char(code : Int32) -> String {
  match @core.Key::from_code(code) {
    Some(key) if key.name.length() == 1 => key.name
    _ => ""
  }
}

///|
fn apply_shortcut(item : @AppKit.NSMenuItem, sc_opt : @core.Shortcut?) -> Unit {
  guard sc_opt is Some(sc) else { return }
  let ch = shortcut_key_char(sc.code)
  guard !ch.is_empty() else { return }
  item.set_key_equivalent(ch)
  let mut mask_opt : @Objc2Runtime.Bitflags[@AppKit.NSEventModifierFlags]? = None
  let add_flag = fn(
    flag : @Objc2Runtime.Bitflags[@AppKit.NSEventModifierFlags],
  ) {
    mask_opt = match mask_opt {
      Some(m) => Some(m | flag)
      None => Some(flag)
    }
  }
  if sc.mods.contains(@core.Mods::cmd()) {
    add_flag(@AppKit.NSEventModifierFlags::command())
  }
  if sc.mods.contains(@core.Mods::opt()) {
    add_flag(@AppKit.NSEventModifierFlags::option())
  }
  if sc.mods.contains(@core.Mods::ctrl()) {
    add_flag(@AppKit.NSEventModifierFlags::control())
  }
  if sc.mods.contains(@core.Mods::shift()) {
    add_flag(@AppKit.NSEventModifierFlags::shift())
  }
  if mask_opt is Some(mask) {
    item.set_key_equivalent_modifier_mask(mask)
  }
}

///|
pub fn StatusMenu::render(self : StatusMenu, world : @core.World) -> Unit {
  let active_stack = world.active_stack()
  let active_count = active_stack.notes.length()
  let mut multi_stack = world.active != @core.StackId::first()
  if !multi_stack {
    for id in @core.StackId::all() {
      if id != @core.StackId::first() && !world.stack(id).notes.is_empty() {
        multi_stack = true
        break
      }
    }
  }
  // Beside the mark: the note count, with the queue number before it once
  // more than the first queue is in use.
  let title = if multi_stack {
    let count_suffix = if active_count > 0 { "·\{active_count}" } else { "" }
    "\{world.active.index() + 1}\{count_suffix}"
  } else if active_count > 0 {
    "\{active_count}"
  } else {
    ""
  }
  self.tray.set_title(title)
  if self.tray.button() is Some(button) {
    button
    .as_nsbutton()
    .set_image_position(
      if title.is_empty() {
        @AppKit.NSCellImagePosition::image_only()
      } else {
        @AppKit.NSCellImagePosition::image_leading()
      },
    )
  }

  let ax_trusted = @sys.sp_ax_trusted(false)
  let has_undo = world.undo is Some(_)
  let key_buf = StringBuilder()
  let mode_tag = if world.mode == Idle { "idle" } else { "busy" }
  key_buf.write_string(
    "\{world.active.index()}|\{mode_tag}|\{ax_trusted}|\{has_undo}|\{world.voice.label()}|",
  )
  for id in @core.StackId::all() {
    let s = world.stack(id)
    key_buf.write_string("\{s.notes.length()},")
  }
  for sc in world.record.config.keys {
    match sc {
      Some(s) => key_buf.write_string("\{s.code}:\{s.mods.bits()},")
      None => key_buf.write_string("none,")
    }
  }
  let next_key = key_buf.to_string()
  guard next_key != self.shown_key else { return }
  self.shown_key = next_key

  self.tray.clear_menu()
  let menu = self.tray.ensure_menu()
  menu.set_autoenables_items(false)

  let review_label = if active_count == 1 {
    "Review 1 note…"
  } else if active_count > 1 {
    "Review \{active_count} notes…"
  } else {
    "Open Queue…"
  }
  ignore(
    self.tray.add_menu_item(
      review_label,
      fn(_item) { (self.on_event)(@core.ToggleDrawer) },
      enabled=world.mode == Idle,
    ),
  )

  let paste_item = self.tray.add_menu_item(
    "Paste \{world.active.name()}",
    fn(_item) {
      (self.on_event)(
        @core.Paste(target_editable=@sys.sp_ax_is_editable_focused()),
      )
    },
    enabled=active_count > 0 && world.mode == Idle,
  )
  apply_shortcut(paste_item, world.record.config.key(Paste))

  if world.undo is Some(undo) {
    let undo_label = if undo.cleared {
      "Undo Last Clear"
    } else {
      "Undo Last Paste"
    }
    ignore(
      self.tray.add_menu_item(undo_label, fn(_item) {
        (self.on_event)(@core.UndoPaste)
      }),
    )
  }

  if multi_stack {
    self.tray.add_separator()
    for id in @core.StackId::all() {
      let stack = world.stack(id)
      let n = stack.notes.length()
      if id == world.active || n > 0 {
        let plural = if n == 1 { "" } else { "s" }
        ignore(
          self.tray.add_menu_item(
            "\{id.name()} — \{n} note\{plural}",
            fn(_item) { (self.on_event)(@core.Select(id)) },
            checked=id == world.active,
          ),
        )
      }
    }
  }

  self.tray.add_separator()

  ignore(
    self.tray.add_menu_item(
      "Settings…",
      fn(_item) { (self.on_event)(@core.ToggleSettings) },
      key_equivalent=",",
    ),
  )

  if !ax_trusted {
    ignore(
      self.tray.add_menu_item("Grant Accessibility…", fn(_item) {
        open_accessibility_settings()
      }),
    )
  }

  self.tray.add_separator()

  ignore(
    self.tray.add_menu_item(
      "Quit Sendpoint",
      fn(_item) { (self.on_quit)() },
      key_equivalent="q",
    ),
  )
}
