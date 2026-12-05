///|
/// Pure MoonBit AppKit pasteboard fallback (`⌘C` + restore) and safe `⌘V` paste with clipboard restore.

///|
fn save_pasteboard_items(
  pb : @AppKit.NSPasteboard,
) -> Array[Array[(String, @Foundation.NSData)]] {
  let saved : Array[Array[(String, @Foundation.NSData)]] = []
  match pb.pasteboard_items() {
    Some(items) =>
      for i in 0..<items.len() {
        let item_opt : @AppKit.NSPasteboardItem? = items.get_as(i)
        match item_opt {
          Some(item) => {
            let pairs : Array[(String, @Foundation.NSData)] = []
            let types = item.types()
            for j in 0..<types.len() {
              let t_opt : @Foundation.NSString? = types.get_as(j)
              match t_opt {
                Some(ts) => {
                  let t_name = ts.to_string()
                  match item.data_for_type(t_name) {
                    Some(data) => pairs.push((t_name, data))
                    None => ()
                  }
                }
                None => ()
              }
            }
            saved.push(pairs)
          }
          None => ()
        }
      }
    None => ()
  }
  saved
}

///|
fn restore_pasteboard_items(
  pb : @AppKit.NSPasteboard,
  saved : Array[Array[(String, @Foundation.NSData)]],
) -> Unit {
  ignore(pb.clear_contents())
  if saved.is_empty() {
    return
  }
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
  timers : Array[@Foundation.NSTimer],
) -> Unit {
  let pb = @AppKit.NSPasteboard::general_pasteboard()
  let saved = save_pasteboard_items(pb)

  let before = pb.change_count()
  sp_post_command_key(8) // kVK_ANSI_C

  let deadline = @Foundation.NSDate::new().time_interval_since1970() + timeout
  let finished : Ref[Bool] = { val: false }
  let timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
    0.005,
    true,
    block=fn(t) {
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
      match copied {
        Some(text) => on_quote(text)
        None => ()
      }
    },
  )
  @Foundation.NSRunLoop::main_run_loop().add_timer(
    timer,
    for_mode="kCFRunLoopCommonModes",
  )
  timers.push(timer)
}

///|
pub fn sp_selection_paste(text : String, timers : Array[@Foundation.NSTimer]) -> Unit {
  let pb = @AppKit.NSPasteboard::general_pasteboard()
  let saved = save_pasteboard_items(pb)
  ignore(pb.set_text(text))
  let rev = pb.change_count()
  let attempts : Ref[Int] = { val: 0 }
  let timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
    0.010,
    true,
    block=fn(t) {
      if pb.change_count() != rev {
        t.invalidate()
        return
      }
      if sp_held_modifiers() && attempts.val < 50 {
        attempts.val = attempts.val + 1
        return
      }
      t.invalidate()
      if pb.change_count() == rev {
        sp_post_command_key(9) // kVK_ANSI_V
        let restore_timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
          0.18,
          false,
          block=fn(_rt) {
            if pb.change_count() == rev {
              restore_pasteboard_items(pb, saved)
            }
          },
        )
        @Foundation.NSRunLoop::main_run_loop().add_timer(
          restore_timer,
          for_mode="kCFRunLoopCommonModes",
        )
        timers.push(restore_timer)
      }
    },
  )
  @Foundation.NSRunLoop::main_run_loop().add_timer(
    timer,
    for_mode="kCFRunLoopCommonModes",
  )
  timers.push(timer)
}
