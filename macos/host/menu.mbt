///|
/// NSMenu construction helpers for the app's Edit menu.

///|
fn menu_item(
  menu : @AppKit.NSMenu,
  title : String,
  action : Bytes,
  key : String,
) -> Unit {
  ignore(
    menu.add_item_with_title(
      title,
      action=Some(@Objc2Runtime.sel_register(action)),
      key_equivalent=key,
    ),
  )
}

///|
pub fn setup_edit_menu(app : @AppKit.NSApplication) -> Unit {
  let menu_bar = @AppKit.NSMenu::new()

  let app_item = @AppKit.NSMenuItem::alloc().init_with_title(
    "",
    action=None,
    key_equivalent="",
  )
  let app_menu = @AppKit.NSMenu::new_with_title("Sendpoint")
  menu_item(app_menu, "Quit Sendpoint", b"terminate:", "q")
  app_item.set_submenu(Some(app_menu))
  menu_bar.add_item(app_item)

  let edit_item = @AppKit.NSMenuItem::alloc().init_with_title(
    "Edit",
    action=None,
    key_equivalent="",
  )
  let edit_menu = @AppKit.NSMenu::new_with_title("Edit")
  menu_item(edit_menu, "Undo", b"undo:", "z")
  menu_item(edit_menu, "Cut", b"cut:", "x")
  menu_item(edit_menu, "Copy", b"copy:", "c")
  menu_item(edit_menu, "Paste", b"paste:", "v")
  menu_item(edit_menu, "Select All", b"selectAll:", "a")
  edit_item.set_submenu(Some(edit_menu))
  menu_bar.add_item(edit_item)

  app.set_main_menu(Some(menu_bar))
}
