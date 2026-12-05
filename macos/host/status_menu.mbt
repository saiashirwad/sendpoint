///|
/// Slim escape-hatch menu bar item: active stack switcher, Paste, Undo Paste,
/// Open .md in Finder, and native Settings.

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
  let tray = @AppKit.SystemTrayItem::new(title="✎")
  { tray, shown_key: "", on_event, on_quit, }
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
  let title = if multi_stack {
    let count_suffix = if active_count > 0 { "·\{active_count}" } else { "" }
    "✎ \{world.active.index() + 1}\{count_suffix}"
  } else if active_count > 0 {
    "✎ \{active_count}"
  } else {
    "✎"
  }
  self.tray.set_title(title)

  let ax_trusted = @sys.sp_ax_trusted(false)
  let has_undo = world.paste_archive is Some(_)
  let key_buf = StringBuilder()
  let mode_tag = if world.mode == Idle { "idle" } else { "busy" }
  key_buf.write_string(
    "\{world.active.index()}|\{mode_tag}|\{ax_trusted}|\{has_undo}|\{world.voice.label()}|",
  )
  for id in @core.StackId::all() {
    let s = world.stack(id)
    key_buf.write_string("\{s.name}:\{s.notes.length()},")
  }
  for sc in world.config.keys {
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
    "Paste \{active_stack.name}",
    fn(_item) {
      (self.on_event)(
        @core.Paste(target_editable=@sys.sp_ax_is_editable_focused()),
      )
    },
    enabled=active_count > 0 && world.mode == Idle,
  )
  apply_shortcut(paste_item, world.config.keys[@core.Action::Paste.index()])

  let annotate_item = self.tray.add_menu_item(
    "Annotate Screen",
    fn(_item) { (self.on_event)(@core.AnnotateStart) },
    enabled=world.mode == Idle,
  )
  apply_shortcut(
    annotate_item,
    world.config.keys[@core.Action::Annotate.index()],
  )

  if world.paste_archive is Some(archive) {
    let undo_label = if archive.cleared {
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
            "\{stack.name} — \{n} note\{plural}",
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
