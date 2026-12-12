///|
/// AppKit note editor (`NSScrollView` + `NSTextView` + placeholder)
/// mounted as `UiNativeReconciler` custom view `"note-editor"`.

///|
pub struct NoteEditor {
  priv container : @AppKit.NSView
  priv scroll : @AppKit.NSScrollView
  priv text_view : @AppKit.NSTextView
  priv placeholder : @AppKit.NSTextField
  priv suppress_change : Ref[Bool]
  priv mut typing_attrs : @Foundation.NSDictionary
  /// Line box of the text; the placeholder is centred in the first one.
  priv mut line_h : Double
  priv mut font_size : Double
  /// Light or dark: the text, caret and placeholder inks follow it.
  priv mut theme : @ui.Theme
  priv subs : Array[@Objc2Runtime.Subscription]
  priv mut key_monitor : @Foundation.NSObject?
  /// Told the height of the laid-out text whenever it may have changed.
  priv on_height : (Double) -> Unit
}

///|
fn make_typing_attrs(
  size : Double,
  fg : @AppKit.NSColor,
) -> (@AppKit.NSFont, @Foundation.NSDictionary) {
  let font = @AppKit.NSFont::system_font_of_size(size)
  let para = @AppKit.NSMutableParagraphStyle::new()
  let line_h = (size * 22.0 / 15.0).round()
  para.set_minimum_line_height(line_h)
  para.set_maximum_line_height(line_h)
  // The fixed line box puts its spare height above the glyphs; lift them
  // by half of it so a line sits centred in its box.
  let natural = font.ascender() - font.descender() + font.leading()
  let lift = ((line_h - natural) * 0.5).max(0.0)
  let dict = @Foundation.NSMutableDictionary::new()
  let font_k = @AppKit.ns_font_attribute_name().unwrap_or("NSFont")
  let color_k = @AppKit.ns_foreground_color_attribute_name().unwrap_or(
    "NSColor",
  )
  let para_k = @AppKit.ns_paragraph_style_attribute_name().unwrap_or(
    "NSParagraphStyle",
  )
  dict.set_object_for_key(
    font.as_nsobject(),
    @Foundation.NSString::of(font_k).as_nsobject(),
  )
  dict.set_object_for_key(
    fg.as_nsobject(),
    @Foundation.NSString::of(color_k).as_nsobject(),
  )
  dict.set_object_for_key(
    para.as_nsobject(),
    @Foundation.NSString::of(para_k).as_nsobject(),
  )
  dict.set_object_for_key(
    @Foundation.NSNumber::number_with_double(lift).as_nsobject(),
    @Foundation.NSString::of(
      @AppKit.ns_baseline_offset_attribute_name().unwrap_or("NSBaselineOffset"),
    ).as_nsobject(),
  )
  (font, dict.as_nsdictionary())
}

///|
pub fn NoteEditor::attach(
  container : @AppKit.NSView,
  card_win : @AppKit.NSWindow,
  emit~ : (@ui.Out) -> Unit,
  on_edit~ : (String) -> Unit,
  on_height~ : (Double) -> Unit,
) -> NoteEditor {
  let bounds = container.bounds()
  let w = if bounds.size.width > 0.0 { bounds.size.width } else { 428.0 }
  let h = if bounds.size.height > 0.0 { bounds.size.height } else { 68.0 }

  let sizable_wh = @AppKit.NSAutoresizingMaskOptions::view_width_sizable() |
    @AppKit.NSAutoresizingMaskOptions::view_height_sizable()

  let scroll = @AppKit.NSScrollView::new_with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, w, h),
  )
  scroll.as_nsview().set_autoresizing_mask(sizable_wh)
  scroll.set_has_vertical_scroller(false)
  scroll.set_has_horizontal_scroller(false)
  scroll.set_border_type(@AppKit.NSBorderType::no_border())
  scroll.set_draws_background(false)

  let text_view = @AppKit.NSTextView::new_with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, w, h),
  )
  text_view.set_rich_text(false)
  text_view.set_allows_undo(true)
  text_view.set_draws_background(false)
  text_view.set_text_container_inset(@CoreFoundation.CGSize::new(0.0, 0.0))
  if text_view.text_container() is Some(tc) {
    tc.set_line_fragment_padding(0.0)
    tc.set_width_tracks_text_view(true)
  }
  text_view.as_nstext().set_vertically_resizable(true)
  text_view
  .as_nsview()
  .set_autoresizing_mask(
    @AppKit.NSAutoresizingMaskOptions::view_width_sizable(),
  )

  let (init_font, init_attrs) = make_typing_attrs(
    14.0,
    ink_color(@ui.Theme::Light.inks().primary),
  )
  text_view.as_nstext().set_font(Some(init_font))
  text_view.set_typing_attributes(init_attrs)

  scroll.set_document_view(Some(text_view.as_nsview()))
  container.add_subview(scroll.as_nsview())

  let placeholder = @AppKit.NSTextField::label("Add a note…")
  placeholder.as_nscontrol().set_font(Some(init_font))
  placeholder
  .as_nsview()
  .set_frame(@CoreFoundation.CGRect::new(-2.0, 0.0, w + 2.0, 22.0))
  placeholder
  .as_nsview()
  .set_autoresizing_mask(
    @AppKit.NSAutoresizingMaskOptions::view_width_sizable(),
  )
  text_view.as_nsview().add_subview(placeholder.as_nsview())

  let suppress_change : Ref[Bool] = { val: false, }
  let subs : Array[@Objc2Runtime.Subscription] = []
  subs.push(
    @Foundation.NSNotificationCenter::default_center().on_notification(
      "NSTextDidChangeNotification",
      object=text_view.as_nsobject(),
      fn(_) {
        let cur = text_view.as_nstext().string()
        placeholder.as_nsview().set_hidden(!cur.is_empty())
        // Before `Edit`, so the render it causes sizes the card to the text.
        on_height(text_height(text_view))
        if !suppress_change.val &&
          !text_view.as_nstextinputclient().has_marked_text() {
          on_edit(cur)
        }
      },
    ),
  )

  let key_monitor = @AppKit.NSEvent::add_local_monitor_for_events_matching_mask(
    @AppKit.NSEventMask::key_down(),
    handler=fn(ev) {
      let from_card = match ev.window() {
        Some(w) => w.as_object() == card_win.as_object()
        None => false
      }
      guard from_card || card_win.is_key_window() else { return Some(ev) }
      let code : Int32 = ev.key_code().to_int()
      let flags = ev.modifier_flags() &
        @AppKit.NSEventModifierFlags::device_independent_flags_mask()
      let cmd = @AppKit.NSEventModifierFlags::command()
      let shift = @AppKit.NSEventModifierFlags::shift()
      let any_mod = cmd |
        shift |
        @AppKit.NSEventModifierFlags::option() |
        @AppKit.NSEventModifierFlags::control()
      let is_editor_focused = match card_win.first_responder() {
        Some(fr) => fr.as_object() == text_view.as_object()
        None => false
      }
      if code == @hotkeys.KEY_ESCAPE {
        emit(@ui.Core(@core.Cancel))
        None
      } else if flags == cmd &&
        (
          code == @hotkeys.KEY_1 ||
          code == @hotkeys.KEY_2 ||
          code == @hotkeys.KEY_3 ||
          code == @hotkeys.KEY_4
        ) {
        let idx : Int32 = match code {
          c if c == @hotkeys.KEY_1 => 0
          c if c == @hotkeys.KEY_2 => 1
          c if c == @hotkeys.KEY_3 => 2
          _ => 3
        }
        if @core.StackId::from_int(idx) is Some(id) {
          emit(@ui.Core(@core.Select(id)))
        }
        None
      } else if (
          code == @hotkeys.KEY_RETURN || code == @hotkeys.KEY_KEYPAD_ENTER
        ) &&
        is_editor_focused {
        if flags == shift {
          Some(ev)
        } else if flags == cmd || (flags & any_mod).is_empty() {
          emit(@ui.Core(@core.Commit))
          None
        } else {
          Some(ev)
        }
      } else if code == @hotkeys.KEY_UP && flags == cmd {
        emit(@ui.Core(@core.ToggleDrawer))
        None
      } else if code == @hotkeys.KEY_UP &&
        is_editor_focused &&
        text_view.as_nstext().string().is_empty() &&
        (flags & any_mod).is_empty() {
        emit(@ui.Core(@core.ToggleDrawer))
        None
      } else {
        Some(ev)
      }
    },
  )

  let editor = {
    container,
    scroll,
    text_view,
    placeholder,
    suppress_change,
    typing_attrs: init_attrs,
    line_h: (14.0 * 22.0 / 15.0).round(),
    font_size: 14.0,
    theme: Light,
    subs,
    key_monitor,
    on_height,
  }
  editor.restyle()
  editor
}

///|
/// Height of the text as laid out at the text view's current width.
fn text_height(text_view : @AppKit.NSTextView) -> Double {
  guard text_view.layout_manager() is Some(lm) &&
    text_view.text_container() is Some(tc) else {
    return 0.0
  }
  lm.ensure_layout_for_text_container(tc)
  lm.used_rect_for_text_container(tc).size.height
}

///|
fn NoteEditor::sync_height(self : NoteEditor, max_h : Double) -> Unit {
  let th = text_height(self.text_view)
  if th <= max_h + 1.0 {
    self.text_view
    .as_nsview()
    .scroll_point(@CoreFoundation.CGPoint::new(0.0, 0.0))
  }
  (self.on_height)(th)
}

///|
pub fn NoteEditor::layout_fill(self : NoteEditor) -> Unit {
  let b = self.container.bounds()
  let w = b.size.width
  let h = b.size.height
  self.scroll.as_nsview().set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
  let ph_fit = self.placeholder
    .as_nscontrol()
    .size_that_fits(@CoreFoundation.CGSize::new(w.max(1.0), 1000.0))
  let ph_h = if ph_fit.height > 0.0 { ph_fit.height.ceil() } else { 20.0 }
  self.placeholder
  .as_nsview()
  .set_frame(
    @CoreFoundation.CGRect::new(
      -2.0,
      ((self.line_h - ph_h) * 0.5).max(0.0).round(),
      w + 2.0,
      ph_h,
    ),
  )
  self.sync_height(h)
}

///|
pub fn NoteEditor::set_value(self : NoteEditor, value : String) -> Unit {
  self.placeholder.as_nsview().set_hidden(!value.is_empty())
  if self.text_view.as_nstextinputclient().has_marked_text() ||
    self.text_view.as_nstext().string() == value {
    return
  }
  self.suppress_change.val = true
  let as_str = @Foundation.NSAttributedString::alloc().init_with_string_attributes(
    value,
    attrs=self.typing_attrs,
  )
  match self.text_view.text_storage() {
    Some(ts) => ts.as_nsmutableattributedstring().set_attributed_string(as_str)
    None => self.text_view.as_nstext().set_string(value)
  }
  self.text_view.set_typing_attributes(self.typing_attrs)
  self.suppress_change.val = false
  self.sync_height(self.container.bounds().size.height)
}

///|
pub fn NoteEditor::set_placeholder(self : NoteEditor, text : String) -> Unit {
  self.placeholder.set_text(text)
  self.layout_fill()
}

///|
pub fn NoteEditor::set_font_size(self : NoteEditor, size : Double) -> Unit {
  self.font_size = size
  self.restyle()
}

///|
/// Recolour the text, caret and placeholder for `theme`.
pub fn NoteEditor::set_theme(self : NoteEditor, theme : @ui.Theme) -> Unit {
  self.theme = theme
  self.restyle()
}

///|
/// Apply the font size and the theme's inks to the text, caret and
/// placeholder.
fn NoteEditor::restyle(self : NoteEditor) -> Unit {
  let size = self.font_size
  let k = self.theme.inks()
  let fg = ink_color(k.primary)
  let (font, attrs) = make_typing_attrs(size, fg)
  self.typing_attrs = attrs
  self.line_h = (size * 22.0 / 15.0).round()
  self.text_view.set_insertion_point_color(fg)
  self.text_view.as_nstext().set_text_color(Some(fg))
  self.placeholder.set_text_color(Some(ink_color(k.tertiary)))
  self.text_view.as_nstext().set_font(Some(font))
  self.text_view.set_typing_attributes(attrs)
  let len = self.text_view.as_nstext().string().length().to_uint64()
  if self.text_view.text_storage() is Some(ts) {
    ts
    .as_nsmutableattributedstring()
    .set_attributes(Some(attrs), range=@Foundation.NSRange::new(0UL, len))
  }
  self.placeholder.as_nscontrol().set_font(Some(font))
  self.layout_fill()
}

///|
pub fn NoteEditor::set_editable(self : NoteEditor, editable : Bool) -> Unit {
  self.text_view.as_nstext().set_editable(editable)
}

///|
pub fn NoteEditor::focus(self : NoteEditor, win : @AppKit.NSWindow) -> Unit {
  ignore(win.make_first_responder(Some(self.text_view.as_nsresponder())))
}

///|
pub fn NoteEditor::destroy(self : NoteEditor) -> Unit {
  if self.key_monitor is Some(mon) {
    @AppKit.NSEvent::remove_monitor(mon)
    self.key_monitor = None
  }
  for sub in self.subs {
    sub.cancel()
  }
  self.subs.clear()
  self.placeholder.as_nsview().remove_from_superview()
  self.scroll.as_nsview().remove_from_superview()
}
