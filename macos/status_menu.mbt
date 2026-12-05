///|
pub struct StatusMenu {
  priv tray : @AppKit.SystemTrayItem
  priv mut shown_key : String
  priv on_select : (Int) -> Unit
  priv on_open : () -> Unit
  priv on_paste : () -> Unit
  priv on_edit_config : () -> Unit
  priv on_quit : () -> Unit
}

///|
pub fn StatusMenu::new(
  on_select~ : (Int) -> Unit,
  on_open~ : () -> Unit,
  on_paste~ : () -> Unit,
  on_edit_config~ : () -> Unit,
  on_quit~ : () -> Unit,
) -> StatusMenu {
  let tray = @AppKit.SystemTrayItem::new(title="✎ 1")
  {
    tray,
    shown_key: "",
    on_select,
    on_open,
    on_paste,
    on_edit_config,
    on_quit,
  }
}

///|
fn shortcut_key_char(code : Int) -> String {
  for i = 0; i < @core.key_codes.length(); i = i + 1 {
    if @core.key_codes[i] == code {
      let name = @core.key_names[i]
      if name.length() == 1 {
        return name
      }
      return ""
    }
  }
  ""
}

///|
fn apply_shortcut(item : @AppKit.NSMenuItem, sc_opt : @core.Shortcut?) -> Unit {
  match sc_opt {
    Some(sc) => {
      let ch = shortcut_key_char(sc.code)
      if !ch.is_empty() {
        item.set_key_equivalent(ch)
        let mut mask_opt : @Objc2Runtime.Bitflags[@AppKit.NSEventModifierFlags]? = None
        let add_flag = fn(flag : @Objc2Runtime.Bitflags[@AppKit.NSEventModifierFlags]) {
          mask_opt = match mask_opt {
            Some(m) => Some(m | flag)
            None => Some(flag)
          }
        }
        if (sc.mods & @core.mod_cmd) != 0 {
          add_flag(@AppKit.NSEventModifierFlags::command())
        }
        if (sc.mods & @core.mod_opt) != 0 {
          add_flag(@AppKit.NSEventModifierFlags::option())
        }
        if (sc.mods & @core.mod_ctrl) != 0 {
          add_flag(@AppKit.NSEventModifierFlags::control())
        }
        if (sc.mods & @core.mod_shift) != 0 {
          add_flag(@AppKit.NSEventModifierFlags::shift())
        }
        match mask_opt {
          Some(mask) => item.set_key_equivalent_modifier_mask(mask)
          None => ()
        }
      }
    }
    None => ()
  }
}

///|
pub fn StatusMenu::render(
  self : StatusMenu,
  world : @core.World,
  key_problems : Array[String],
) -> Unit {
  let active_count = world.stacks[world.active].length()
  self.tray.set_title(
    "✎ " +
    (world.active + 1).to_string() +
    (if active_count > 0 { "·" + active_count.to_string() } else { "" }),
  )

  let ax_trusted = sp_ax_trusted(false)
  let mut key_builder = world.active.to_string() + "|"
  key_builder += (if world.mode == Idle { "idle|" } else { "busy|" })
  key_builder += ax_trusted.to_string() + "|"
  key_builder += world.voice.label() + "|"
  for i = 0; i < world.stacks.length(); i = i + 1 {
    key_builder += world.stacks[i].length().to_string() + ","
  }
  for i = 0; i < world.config.names.length(); i = i + 1 {
    key_builder += world.config.names[i] + ","
  }
  for sc in world.config.keys {
    match sc {
      Some(s) => key_builder += s.code.to_string() + ":" + s.mods.to_string() + ","
      None => key_builder += "none,"
    }
  }
  for p in world.config.problems {
    key_builder += p + ";"
  }
  for p in key_problems {
    key_builder += p + ";"
  }
  if key_builder == self.shown_key {
    return
  }
  self.shown_key = key_builder

  self.tray.clear_menu()
  let menu = self.tray.ensure_menu()
  menu.set_autoenables_items(false)

  let stack1_base = @core.Action::Stack1.index()
  for i = 0; i < @core.stack_count; i = i + 1 {
    let name = world.config.names[i]
    let n = world.stacks[i].length()
    let plural = if n == 1 { "" } else { "s" }
    let title = name + " — " + n.to_string() + " note" + plural
    let idx = i
    let item = self.tray.add_menu_item(
      title,
      fn(_item) { (self.on_select)(idx) },
      checked=i == world.active,
    )
    apply_shortcut(item, world.config.keys[stack1_base + i])
  }

  self.tray.add_separator()

  let active_name = world.config.names[world.active]
  let open_item = self.tray.add_menu_item("Open " + active_name, fn(_item) {
    (self.on_open)()
  })
  apply_shortcut(open_item, world.config.keys[@core.Action::Open.index()])

  let paste_item = self.tray.add_menu_item(
    "Paste " + active_name,
    fn(_item) { (self.on_paste)() },
    enabled=active_count > 0 && world.mode == Idle,
  )
  apply_shortcut(paste_item, world.config.keys[@core.Action::Paste.index()])

  self.tray.add_separator()

  ignore(
    self.tray.add_menu_item(
      "Edit Config…",
      fn(_item) { (self.on_edit_config)() },
      key_equivalent=",",
    ),
  )

  for p in world.config.problems {
    ignore(self.tray.add_menu_item("⚠︎ " + p, fn(_item) { () }, enabled=false))
  }
  for p in key_problems {
    ignore(self.tray.add_menu_item("⚠︎ " + p, fn(_item) { () }, enabled=false))
  }

  if !ax_trusted {
    ignore(
      self.tray.add_menu_item("Grant Accessibility…", fn(_item) {
        sp_open_accessibility_settings()
      }),
    )
  }

  if !world.voice.label().is_empty() {
    ignore(self.tray.add_menu_item(world.voice.label(), fn(_item) { () }, enabled=false))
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
