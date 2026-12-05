///|
/// Pure MoonBit AppKit note editor (`NSScrollView` + `NSTextView` + placeholder)
/// mounted as `UiNativeReconciler` custom view `"note-editor"`.

///|
pub struct NoteEditor {
  priv container : @AppKit.NSView
  priv scroll : @AppKit.NSScrollView
  priv text_view : @AppKit.NSTextView
  priv placeholder : @AppKit.NSTextField
  priv suppress_change : Ref[Bool]
  priv mut typing_attrs : @Foundation.NSDictionary
  priv subs : Array[@Objc2Runtime.Subscription]
  priv mut key_monitor : @Foundation.NSObject?
}

///|
fn ink_primary_color() -> @AppKit.NSColor {
  @AppKit.NSColor::color_with_srgb_red(
    242.0 / 255.0,
    green=242.0 / 255.0,
    blue=240.0 / 255.0,
    alpha=1.0,
  )
}

///|
fn make_typing_attrs(
  size : Double,
) -> (@AppKit.NSFont, @Foundation.NSDictionary) {
  // Graphite: SF Pro 15/22 in primary ink #F2F2F0.
  let font = @AppKit.NSFont::system_font_of_size(size)
  let para = @AppKit.NSMutableParagraphStyle::new()
  let line_h = (size * 22.0 / 15.0).round()
  para.set_minimum_line_height(line_h)
  para.set_maximum_line_height(line_h)
  let fg = ink_primary_color()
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
  (font, dict.as_nsdictionary())
}

///|
pub fn NoteEditor::attach(
  container : @AppKit.NSView,
  card_win : @AppKit.NSWindow,
  on_edit~ : (String) -> Unit,
  on_commit~ : () -> Unit,
  on_cancel~ : () -> Unit,
  on_select_stack~ : (Int32) -> Unit = fn(_) { () },
  on_toggle_drawer~ : () -> Unit = fn() { () },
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
  text_view.set_insertion_point_color(ink_primary_color())
  text_view.set_text_container_inset(@CoreFoundation.CGSize::new(0.0, 0.0))
  match text_view.text_container() {
    Some(tc) => {
      tc.set_line_fragment_padding(0.0)
      tc.set_width_tracks_text_view(true)
    }
    None => ()
  }
  text_view.as_nstext().set_vertically_resizable(true)
  text_view
  .as_nsview()
  .set_autoresizing_mask(
    @AppKit.NSAutoresizingMaskOptions::view_width_sizable(),
  )

  let (init_font, init_attrs) = make_typing_attrs(14.0)
  text_view.as_nstext().set_font(Some(init_font))
  text_view.as_nstext().set_text_color(Some(ink_primary_color()))
  text_view.set_typing_attributes(init_attrs)

  scroll.set_document_view(Some(text_view.as_nsview()))
  container.add_subview(scroll.as_nsview())

  let placeholder = @AppKit.NSTextField::label("Add a note…")
  placeholder.as_nscontrol().set_font(Some(init_font))
  // Tertiary ink #8E8E8A
  placeholder.set_text_color(
    Some(
      @AppKit.NSColor::color_with_srgb_red(
        142.0 / 255.0,
        green=142.0 / 255.0,
        blue=138.0 / 255.0,
        alpha=1.0,
      ),
    ),
  )
  // Ghost text lives inside the (flipped) text view, on the first line where
  // the caret sits. -2 cancels NSTextField's own cell padding so the ghost
  // text lines up with typed text (the text view has zero insets).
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
      if !from_card && !card_win.is_key_window() {
        Some(ev)
      } else {
        let code = ev.key_code().to_int()
        let flags = ev.modifier_flags() &
          @AppKit.NSEventModifierFlags::device_independent_flags_mask()
        let cmd = @AppKit.NSEventModifierFlags::command()
        let shift = @AppKit.NSEventModifierFlags::shift()
        let is_editor_focused = match card_win.first_responder() {
          Some(fr) => fr.as_object() == text_view.as_object()
          None => false
        }
        if code == 53 {
          on_cancel()
          None
        } else if flags == cmd &&
          (code == 18 || code == 19 || code == 20 || code == 21) {
          let idx = match code {
            18 => 0
            19 => 1
            20 => 2
            _ => 3
          }
          on_select_stack(idx)
          None
        } else if (code == 36 || code == 76) && is_editor_focused {
          if flags == shift {
            Some(ev)
          } else if flags == cmd ||
            (flags &
            (
              cmd |
              shift |
              @AppKit.NSEventModifierFlags::option() |
              @AppKit.NSEventModifierFlags::control()
            )).is_empty() {
            on_commit()
            None
          } else {
            Some(ev)
          }
        } else if code == 126 && flags == cmd {
          on_toggle_drawer()
          None
        } else if code == 126 &&
          is_editor_focused &&
          text_view.as_nstext().string().is_empty() &&
          (flags &
          (
            cmd |
            shift |
            @AppKit.NSEventModifierFlags::option() |
            @AppKit.NSEventModifierFlags::control()
          )).is_empty() {
          on_toggle_drawer()
          None
        } else {
          Some(ev)
        }
      }
    },
  )

  {
    container,
    scroll,
    text_view,
    placeholder,
    suppress_change,
    typing_attrs: init_attrs,
    subs,
    key_monitor,
  }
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
  .set_frame(@CoreFoundation.CGRect::new(-2.0, 0.0, w + 2.0, ph_h))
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
}

///|
pub fn NoteEditor::set_placeholder(self : NoteEditor, text : String) -> Unit {
  self.placeholder.set_text(text)
  self.layout_fill()
}

///|
pub fn NoteEditor::set_font_size(self : NoteEditor, size : Double) -> Unit {
  let (font, attrs) = make_typing_attrs(size)
  self.typing_attrs = attrs
  self.text_view.as_nstext().set_font(Some(font))
  self.text_view.set_typing_attributes(attrs)
  let len = self.text_view.as_nstext().string().length().to_uint64()
  match self.text_view.text_storage() {
    Some(ts) =>
      ts
      .as_nsmutableattributedstring()
      .set_attributes(Some(attrs), range=@Foundation.NSRange::new(0UL, len))
    None => ()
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
  match self.key_monitor {
    Some(mon) => {
      @AppKit.NSEvent::remove_monitor(mon)
      self.key_monitor = None
    }
    None => ()
  }
  for sub in self.subs {
    sub.cancel()
  }
  self.subs.clear()
  self.placeholder.as_nsview().remove_from_superview()
  self.scroll.as_nsview().remove_from_superview()
}
