///|
/// Slim escape-hatch menu bar item: active stack switcher, Paste, Undo Paste,
/// Settings, and the preferences and history controls the Settings card does
/// not hold.

///|
pub struct StatusMenu {
  priv tray : @AppKit.SystemTrayItem
  priv mut shown_key : String
  /// The submenus' items, kept until the next rebuild.
  priv submenu_subs : Array[@Objc2Runtime.Subscription]
  /// What could not be imported or read at launch.
  priv problems : Array[@store.Problem]
  priv on_event : (@core.Event) -> Unit
  priv on_dialog : (MenuDialog) -> Unit
  priv on_quit : () -> Unit
}

///|
/// A dialog the menu asks for. The app opens it once the menu's own action is
/// over, since the menu may be rebuilt while the dialog is up.
pub(all) enum MenuDialog {
  EditReplacements
  ConfirmDeleteHistory
}

///|
pub fn StatusMenu::new(
  problems~ : Array[@store.Problem],
  on_event~ : (@core.Event) -> Unit,
  on_dialog~ : (MenuDialog) -> Unit,
  on_quit~ : () -> Unit,
) -> StatusMenu {
  let tray = @AppKit.SystemTrayItem::new(title="✎")
  {
    tray,
    shown_key: "",
    submenu_subs: [],
    problems,
    on_event,
    on_dialog,
    on_quit,
  }
}

///|
/// The settings the Settings card has no row for.
pub fn preferences_menu(
  config : @core.Config,
  on_event~ : (@core.Event) -> Unit,
  on_dialog~ : (MenuDialog) -> Unit,
  subs~ : Array[@Objc2Runtime.Subscription],
) -> @AppKit.NSMenu {
  let menu = @AppKit.NSMenu::new_popup()
  add_toggle(
    menu,
    config,
    KeepMicWarm,
    "Keep Microphone Ready Between Takes",
    "Each take then starts with the sound from just before the key went down.",
    on_event~,
    subs~,
  )
  add_toggle(
    menu,
    config,
    RemoveFillers,
    "Remove Filler Words",
    "Leaves um and uh out of English transcripts.",
    on_event~,
    subs~,
  )
  add_toggle(
    menu,
    config,
    BrowserAccessibility,
    "Find Exact Positions in Browsers",
    "Turns on a browser's accessibility mode when it doesn't say where the selected text is.",
    on_event~,
    subs~,
  )
  menu.add_separator()
  subs.push(
    menu.add_action_item("Edit Replacements…", _ => {
      on_dialog(EditReplacements)
    }),
  )
  menu
}

///|
/// Transcription history: whether it is kept, and deleting it.
pub fn history_menu(
  config : @core.Config,
  on_event~ : (@core.Event) -> Unit,
  on_dialog~ : (MenuDialog) -> Unit,
  subs~ : Array[@Objc2Runtime.Subscription],
) -> @AppKit.NSMenu {
  let menu = @AppKit.NSMenu::new_popup()
  add_toggle(
    menu,
    config,
    KeepHistory,
    "Keep Transcription History",
    "Saves the text of everything you speak, dictation included, on this Mac only. Never audio.",
    on_event~,
    subs~,
  )
  menu.add_separator()
  subs.push(
    menu.add_action_item("Delete History…", _ => {
      on_dialog(ConfirmDeleteHistory)
    }),
  )
  menu
}

///|
fn add_toggle(
  menu : @AppKit.NSMenu,
  config : @core.Config,
  toggle : @core.Toggle,
  title : String,
  help : String,
  on_event~ : (@core.Event) -> Unit,
  subs~ : Array[@Objc2Runtime.Subscription],
) -> Unit {
  let on = config.toggle(toggle)
  subs.push(
    menu.add_action_item(
      title,
      _ => on_event(@core.SetToggle(toggle, !on)),
      checked=on,
    ),
  )
  if menu.item_with_title(title) is Some(item) {
    item.set_tool_tip(Some(@Foundation.NSString::of(help)))
  }
}

///|
fn StatusMenu::add_submenu(
  self : StatusMenu,
  title : String,
  submenu : @AppKit.NSMenu,
) -> Unit {
  let item = @AppKit.NSMenuItem::alloc().init_with_title(
    title,
    action=None,
    key_equivalent="",
  )
  item.set_submenu(Some(submenu))
  self.tray.ensure_menu().add_item(item)
}

///|
/// A line the menu only shows.
fn StatusMenu::add_warning(self : StatusMenu, text : String) -> Unit {
  ignore(self.tray.add_menu_item("⚠︎ \{text}", _ => (), enabled=false))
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
  self.tray.set_title(
    if world.storage_problem is Some(_) {
      "\{title} ⚠︎"
    } else {
      title
    },
  )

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
  let config = world.record.config
  key_buf.write_string(
    "|\{config.keep_mic_warm}\{config.remove_fillers}\{config.browser_enhanced_accessibility}\{config.keep_history}|\{world.storage_problem.unwrap_or("")}",
  )
  let next_key = key_buf.to_string()
  guard next_key != self.shown_key else { return }
  self.shown_key = next_key

  self.tray.clear_menu()
  for sub in self.submenu_subs {
    sub.cancel()
  }
  self.submenu_subs.clear()
  let menu = self.tray.ensure_menu()
  menu.set_autoenables_items(false)

  if world.storage_problem is Some(reason) {
    self.add_warning("Not saving: \{reason}")
  }
  for problem in self.problems {
    self.add_warning(problem.notice)
  }
  if world.storage_problem is Some(_) || !self.problems.is_empty() {
    self.tray.add_separator()
  }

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
  self.add_submenu(
    "More Settings",
    preferences_menu(
      config,
      on_event=self.on_event,
      on_dialog=self.on_dialog,
      subs=self.submenu_subs,
    ),
  )
  self.add_submenu(
    "History",
    history_menu(
      config,
      on_event=self.on_event,
      on_dialog=self.on_dialog,
      subs=self.submenu_subs,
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
