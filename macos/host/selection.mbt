///|
/// AppKit pasteboard fallback (`⌘C` + restore) and safe `⌘V` paste with clipboard restore.

///|
fn save_pasteboard_items(
  pb : @AppKit.NSPasteboard,
) -> Array[Array[(String, @Foundation.NSData)]] {
  let saved : Array[Array[(String, @Foundation.NSData)]] = []
  guard pb.pasteboard_items() is Some(items) else { return saved }
  for i in 0..<items.len() {
    let item_opt : @AppKit.NSPasteboardItem? = items.get_as(i)
    guard item_opt is Some(item) else { continue }
    let pairs : Array[(String, @Foundation.NSData)] = []
    let types = item.types()
    for j in 0..<types.len() {
      let t_opt : @Foundation.NSString? = types.get_as(j)
      guard t_opt is Some(ts) else { continue }
      let t_name = ts.to_string()
      if item.data_for_type(t_name) is Some(data) {
        pairs.push((t_name, data))
      }
    }
    saved.push(pairs)
  }
  saved
}

///|
fn restore_pasteboard_items(
  pb : @AppKit.NSPasteboard,
  saved : Array[Array[(String, @Foundation.NSData)]],
) -> Unit {
  ignore(pb.clear_contents())
  guard !saved.is_empty() else { return }
  let restored : Array[@AppKit.NSPasteboardWriting] = []
  for pairs in saved {
    let item = @AppKit.NSPasteboardItem::new()
    for pair in pairs {
      ignore(item.set_data(pair.1, for_type=pair.0))
    }
    restored.push(item.as_nspasteboardwriting())
  }
  ignore(pb.write_objects(@Foundation.NSArrayOf::from_array(restored)))
}

///|
pub fn copy_selection_fallback(
  timeout : Double,
  on_quote : (String) -> Unit,
  timers : Timers,
) -> Unit {
  let pb = @AppKit.NSPasteboard::general_pasteboard()
  let saved = save_pasteboard_items(pb)
  let before = pb.change_count()
  @sys.sp_post_command_key(@hotkeys.KEY_C)

  let deadline = @Foundation.NSDate::new().time_interval_since1970() + timeout
  let finished : Ref[Bool] = { val: false, }
  ignore(
    timers.every(0.005, fn(t) {
      if finished.val {
        t.invalidate()
        return
      }
      if pb.change_count() == before {
        if @Foundation.NSDate::new().time_interval_since1970() >= deadline {
          finished.val = true
          t.invalidate()
        }
        return
      }
      finished.val = true
      t.invalidate()
      let copied = pb.text()
      restore_pasteboard_items(pb, saved)
      if copied is Some(text) {
        on_quote(text)
      }
    }),
  )
}

///|
pub fn copy_text_to_clipboard(text : String) -> Unit {
  let pb = @AppKit.NSPasteboard::general_pasteboard()
  ignore(pb.clear_contents())
  ignore(pb.set_text(text))
}

///|
pub fn paste_text_with_restore(text : String, timers : Timers) -> Unit {
  let pb = @AppKit.NSPasteboard::general_pasteboard()
  let saved = save_pasteboard_items(pb)
  ignore(pb.set_text(text))
  let rev = pb.change_count()
  let attempts : Ref[Int32] = { val: 0, }
  ignore(
    timers.every(0.010, fn(t) {
      if pb.change_count() != rev {
        t.invalidate()
        return
      }
      if @sys.sp_held_modifiers() && attempts.val < 50 {
        attempts.val += 1
        return
      }
      t.invalidate()
      if pb.change_count() == rev {
        @sys.sp_post_command_key(@hotkeys.KEY_V)
        timers.after(0.18, fn() {
          if pb.change_count() == rev {
            restore_pasteboard_items(pb, saved)
          }
        })
      }
    }),
  )
}
