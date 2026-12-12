///|
/// Native alerts the menu bar opens. Only a click on a menu item gets here, so
/// these may take focus; they give it back when they close.

///|
/// Show `alert` and say whether its first button was chosen.
fn run_alert(alert : @AppKit.NSAlert, focus? : @AppKit.NSView) -> Bool {
  let front = @AppKit.NSWorkspace::shared_workspace().frontmost_application()
  @AppKit.ns_app().activate_ignoring_other_apps(true)
  if focus is Some(view) {
    alert.window().set_initial_first_responder(Some(view))
  }
  let first_button = 1000L // NSAlertFirstButtonReturn
  let chosen = alert.run_modal() == first_button
  if front is Some(app) && app.process_identifier() != @sys.sp_own_pid() {
    ignore(
      app.activate_with_options(
        @AppKit.NSApplicationActivationOptions::activate_ignoring_other_apps(),
      ),
    )
  }
  chosen
}

///|
pub fn confirm_delete_history() -> Bool {
  let alert = @AppKit.NSAlert::new()
  alert.set_message_text("Delete all transcription history?")
  alert.set_informative_text(
    "Every kept transcription and the record of what happened to your notes will be erased. Notes still in your queues and your settings stay. This can't be undone.",
  )
  let delete = alert.add_button_with_title("Delete History")
  delete.set_has_destructive_action(true)
  // Return must not erase anything; only a click does.
  delete.set_key_equivalent("")
  ignore(alert.add_button_with_title("Cancel"))
  run_alert(alert)
}

///|
/// The replacements editor: its alert, and the text view holding one
/// replacement per line. `problem` is what was wrong with the last attempt.
pub fn replacements_alert(
  text : String,
  problem~ : String?,
) -> (@AppKit.NSAlert, @AppKit.NSTextView) {
  let alert = @AppKit.NSAlert::new()
  alert.set_message_text("Replacements")
  let help = "One per line: what the transcript says = what to write instead. Whole words only, ignoring case. Put quotes around a phrase that has = in it."
  alert.set_informative_text(
    match problem {
      Some(problem) => "\{problem}\n\n\{help}"
      None => help
    },
  )
  let frame = @CoreFoundation.CGRect::new(0.0, 0.0, 380.0, 160.0)
  let scroll = @AppKit.NSScrollView::new_with_frame(frame)
  scroll.set_has_vertical_scroller(true)
  scroll.set_border_type(@AppKit.NSBorderType::bezel_border())
  let text_view = @AppKit.NSTextView::new_with_frame(frame)
  text_view.set_rich_text(false)
  text_view.set_allows_undo(true)
  // Straight quotes and exact words: this text is parsed.
  text_view.set_automatic_quote_substitution_enabled(false)
  text_view.set_automatic_dash_substitution_enabled(false)
  text_view.set_automatic_text_replacement_enabled(false)
  text_view.set_automatic_spelling_correction_enabled(false)
  text_view.as_nstext().set_vertically_resizable(true)
  text_view
  .as_nstext()
  .set_font(
    Some(@AppKit.NSFont::monospaced_system_font_of_size(12.0, weight=0.0)),
  )
  text_view.as_nstext().set_string(text)
  scroll.set_document_view(Some(text_view.as_nsview()))
  alert.set_accessory_view(Some(scroll.as_nsview()))
  ignore(alert.add_button_with_title("Save"))
  ignore(alert.add_button_with_title("Cancel"))
  (alert, text_view)
}

///|
/// Let the user edit the replacements. `None` when they cancelled. Text with
/// a mistake comes back with the reason, never dropped.
pub fn edit_replacements(
  current : FixedArray[(String, String)],
) -> FixedArray[(String, String)]? {
  let mut text = @core.replacements_text(current)
  let mut problem : String? = None
  for ;; {
    let (alert, text_view) = replacements_alert(text, problem~)
    guard run_alert(alert, focus=text_view.as_nsview()) else { return None }
    text = text_view.as_nstext().string()
    match @core.parse_replacements(text) {
      Ok(replacements) => return Some(replacements)
      Err(reason) => problem = Some(reason)
    }
  }
}
