///|
/// The edge tally: a small tab flush with the right edge of the screen showing
/// one tick per kept note in the active stack, or hollow ticks with a `⌘Z`
/// chip while a paste/clear undo window is open. Pure geometry and state; the
/// host draws it.

///|
/// Vertical padding inside the tally tab (top and bottom).
pub let tally_pad_y : Double = 7.0

///|
/// Left padding inside the tally tab.
pub let tally_pad_left : Double = 6.0

///|
/// Right padding inside the tally tab (between the ticks and the screen edge).
pub let tally_pad_right : Double = 5.0

///|
/// Corner radius on the tab's two left corners.
pub let tally_corner_radius : Double = 7.0

///|
/// Height of one tick.
pub let tally_tick_h : Double = 2.5

///|
/// Vertical gap between consecutive ticks.
pub let tally_tick_gap : Double = 4.0

///|
/// Corner radius of one tick.
pub let tally_tick_radius : Double = 1.25

///|
/// Shortest and longest tick widths, proportional to a note body's length.
pub let tally_tick_min_w : Double = 6.0

///|
pub let tally_tick_max_w : Double = 15.0

///|
/// Width of the tally tab (left padding + widest tick + right padding).
pub let tally_tab_w : Double = tally_pad_left +
  tally_tick_max_w +
  tally_pad_right

///|
/// Gap between the `⌘Z` undo chip and the tab's left edge.
pub let tally_undo_gap : Double = 6.0

///|
/// Corner radius and padding of the `⌘Z` undo chip.
pub let tally_undo_radius : Double = 5.0

///|
pub let tally_undo_pad_x : Double = 6.0

///|
pub let tally_undo_pad_y : Double = 5.0

///|
/// Starting scale and duration of the new-tick pop-in animation.
pub let tally_pop_scale : Double = 2.6

///|
pub let tally_pop_ms : Double = 300.0

///|
/// What the edge tally shows when visible.
#derive(Eq, Debug)
pub(all) enum Tally {
  /// One solid tick per note in the active stack, top to bottom.
  Ticks(Array[Double])
  /// Hollow ticks for the archived notes of a pending paste or clear, with
  /// a clickable `⌘Z` chip to the left.
  Undo(Array[Double])
}

///|
/// Tick widths shown by `self`, top to bottom.
pub fn Tally::widths(self : Tally) -> Array[Double] {
  match self {
    Ticks(w) | Undo(w) => w
  }
}

///|
/// Whether `self` is the post-paste undo state (hollow ticks plus `⌘Z` chip).
pub fn Tally::is_undo(self : Tally) -> Bool {
  self is Undo(_)
}

///|
/// Width in points of one tick for `note`: 6 … 15 pt in proportion to the
/// note body's length, clamped and rounded.
pub fn tick_width(note : Note) -> Double {
  let span = tally_tick_max_w - tally_tick_min_w
  let extra = (note.body.length().to_double() / 6.0).min(span)
  (tally_tick_min_w + extra).round()
}

///|
/// Tick widths for `notes`, in order, top to bottom.
pub fn tick_widths(notes : Array[Note]) -> Array[Double] {
  notes.map(tick_width)
}

///|
/// What the tally shows for `world`, or `None` when the active stack is empty
/// and no paste/clear undo is pending.
pub fn tally_for(world : World) -> Tally? {
  match world.mode {
    PasteToast(archive, ..) =>
      if archive.notes.is_empty() {
        None
      } else {
        Some(Undo(tick_widths(archive.notes)))
      }
    _ => {
      let notes = world.active_stack().notes
      if notes.is_empty() {
        None
      } else {
        Some(Ticks(tick_widths(notes)))
      }
    }
  }
}

///|
/// Whether a newly added tick should pop in: only when staying on the same
/// stack in solid-ticks mode and the note count increased by exactly one
/// (never on undo restore, stack switch, or initial load).
pub fn tally_should_pop(
  prev~ : Tally?,
  next~ : Tally?,
  same_stack~ : Bool,
) -> Bool {
  guard same_stack else { return false }
  match (prev, next) {
    (None, Some(Ticks(w))) => w.length() == 1
    (Some(Ticks(old)), Some(Ticks(w))) => w.length() == old.length() + 1
    _ => false
  }
}

///|
/// Size `(width, height)` of the tally tab for `count` ticks (`(0, 0)` when
/// `count <= 0`).
pub fn tally_size(count : Int32) -> (Double, Double) {
  if count <= 0 {
    return (0.0, 0.0)
  }
  let n = count.to_double()
  let h = 2.0 * tally_pad_y +
    n * tally_tick_h +
    (count - 1).to_double() * tally_tick_gap
  (tally_tab_w, h)
}

///|
/// Screen frame of the tally tab for `count` ticks on `screen` (AppKit screen
/// points, y up): flush with `screen`'s right edge and vertically centred.
pub fn tally_frame(screen : PanelFrame, count : Int32) -> PanelFrame {
  let (w, h) = tally_size(count)
  { x: screen.x + screen.w - w, y: screen.y + (screen.h - h) * 0.5, w, h, }
}

///|
/// Frame of tick `index` (0 = top) of width `width` inside a tab `tab_h` tall,
/// in AppKit/CALayer coordinates (y up): right-aligned `tally_pad_right` from
/// the tab's right edge.
pub fn tally_tick_frame(
  index : Int32,
  width : Double,
  tab_h~ : Double,
) -> PanelFrame {
  let x = tally_tab_w - tally_pad_right - width
  let top = tab_h -
    tally_pad_y -
    index.to_double() * (tally_tick_h + tally_tick_gap)
  { x, y: top - tally_tick_h, w: width, h: tally_tick_h, }
}

///|
/// Width of the slips column unfurled to the left of the tally tab.
pub let slips_width : Double = 262.0

///|
/// Horizontal gap between the slips column and the tally tab's left edge.
pub let slips_gap_from_tab : Double = 7.0

///|
/// Vertical gap between consecutive slips.
pub let slips_item_gap : Double = 5.0

///|
/// Vertical margin kept top and bottom before the slips column scrolls
/// (total screen height minus `2 * slips_screen_margin_y` = 40 pt).
pub let slips_screen_margin_y : Double = 20.0

///|
/// Horizontal slide distance when slips unfurl from the right.
pub let slips_slide_dx : Double = 8.0

///|
/// Slips fade and slide animation durations in milliseconds.
pub let slips_fade_ms : Double = 160.0

///|
pub let slips_slide_ms : Double = 200.0

///|
/// Hover dwell before opening slips on the tally tab, and grace before closing
/// after the pointer leaves both the tab and the slips.
pub let slips_open_delay_ms : Double = 150.0

///|
pub let slips_close_delay_ms : Double = 300.0

///|
/// Corner radius and padding of one slip card.
pub let slip_radius : Double = 8.0

///|
pub let slip_pad_top : Double = 7.0

///|
pub let slip_pad_right : Double = 26.0

///|
pub let slip_pad_bottom : Double = 8.0

///|
pub let slip_pad_left : Double = 10.0

///|
/// Inner content width of one slip (`262 - 10 - 26 = 226` pt).
pub let slip_text_width : Double = slips_width - slip_pad_left - slip_pad_right

///|
/// Height of the one-line mono quote row and gap below it.
pub let slip_quote_h : Double = 14.0

///|
pub let slip_quote_gap : Double = 2.0

///|
/// Line advance of the 12.5 pt slip body text.
pub let slip_body_line_h : Double = 17.0

///|
/// Approximate characters per line of 12.5 pt SF Pro text in `slip_text_width`.
let slip_body_chars_per_line : Int32 = 35

///|
/// Gap above and height of the dim right-aligned `Clear` control below the slips.
pub let slip_clear_gap : Double = 5.0

///|
pub let slip_clear_h : Double = 20.0

///|
/// Thumbnail grid sizing inside a slip's 226 pt inner column:
/// returns `(shown_tiles, tile_w, tile_h, spacing)`.
pub fn slip_frame_tile_spec(total : Int32) -> (Int32, Double, Double, Double) {
  if total <= 0 {
    (0, 0.0, 0.0, 0.0)
  } else if total == 1 {
    (1, 144.0, 88.0, 6.0)
  } else if total == 2 {
    (2, 100.0, 62.0, 6.0)
  } else if total == 3 {
    (3, 71.0, 44.0, 5.0)
  } else {
    // 2 tiles (90 pt each) + 6 pt gaps + 34 pt `+N` pill = 226 pt.
    (2, 90.0, 56.0, 6.0)
  }
}

///|
/// Estimated wrapped line count of a slip body in `slip_text_width`.
pub fn slip_body_lines(body : String) -> Int32 {
  if body.is_empty() {
    return 1
  }
  let max_c = slip_body_chars_per_line
  let mut total_lines : Int32 = 0
  for para in body.split("\n") {
    let mut col : Int32 = 0
    let mut para_lines : Int32 = 1
    for part in para.split(" ") {
      let wlen = part.length()
      if wlen == 0 {
        if col > 0 {
          if col + 1 > max_c {
            para_lines += 1
            col = 0
          } else {
            col += 1
          }
        }
        continue
      }
      if col == 0 {
        if wlen <= max_c {
          col = wlen
        } else {
          let extra = (wlen - 1) / max_c
          para_lines += extra
          col = wlen - extra * max_c
        }
      } else if col + 1 + wlen <= max_c {
        col += 1 + wlen
      } else {
        para_lines += 1
        if wlen <= max_c {
          col = wlen
        } else {
          let extra = (wlen - 1) / max_c
          para_lines += extra
          col = wlen - extra * max_c
        }
      }
    }
    total_lines += para_lines
  }
  total_lines.max(1)
}

///|
/// Estimated height in points of a slip's wrapping body text field.
pub fn slip_body_height(body : String) -> Double {
  slip_body_lines(body).to_double() * slip_body_line_h
}

///|
/// Height added to a slip by its annotation frames row (`0` when empty).
pub fn slip_frames_height(frame_count : Int32) -> Double {
  guard frame_count > 0 else { return 0.0 }
  let (_, _, tile_h, _) = slip_frame_tile_spec(frame_count)
  // top pad (6) + tile + caption gap (3) + caption row (14) + count gap (4) + count label (14)
  6.0 + tile_h + 3.0 + 14.0 + 4.0 + 14.0
}

///|
/// Estimated outer height in points of one slip for `note`.
pub fn slip_height(note : Note) -> Double {
  let mut h = slip_pad_top + slip_pad_bottom + slip_body_height(note.body)
  if !note.quote.is_empty() {
    h += slip_quote_h + slip_quote_gap
  }
  let fh = slip_frames_height(note.frames.length())
  if fh > 0.0 {
    h += slip_quote_gap + fh
  }
  h
}

///|
/// Pure geometry of the slips column anchored left of the tally tab.
#derive(Eq, Debug)
pub(all) struct SlipsLayout {
  /// Screen frame of the slips column (AppKit screen points, y up).
  frame : PanelFrame
  /// Height of the slips list viewport inside the column.
  scroll_h : Double
  /// Natural height of all slips stacked with `slips_item_gap` (before clamping).
  content_h : Double
  /// Whether the column exceeds `screen.h - 40` and scrolls.
  scrolls : Bool
  /// Height of each slip, in note order.
  slip_heights : Array[Double]
}

///|
/// Compute the slips column's size and AppKit screen frame (y up):
/// `slips_width` wide, `slips_gap_from_tab` left of `tab`, vertically centred
/// on `tab`, scrolling when taller than `screen.h - 40 pt`.
pub fn slips_layout(
  notes : Array[Note],
  screen : PanelFrame,
  tab : PanelFrame,
) -> SlipsLayout {
  let zero : PanelFrame = { x: 0.0, y: 0.0, w: 0.0, h: 0.0, }
  if notes.is_empty() {
    return {
      frame: zero,
      scroll_h: 0.0,
      content_h: 0.0,
      scrolls: false,
      slip_heights: [],
    }
  }
  let slip_heights = notes.map(slip_height)
  let mut content_h = 0.0
  for i in 0..<slip_heights.length() {
    if i > 0 {
      content_h += slips_item_gap
    }
    content_h += slip_heights[i]
  }
  let footer_h = slip_clear_gap + slip_clear_h
  let max_col_h = (screen.h - 2.0 * slips_screen_margin_y).max(footer_h + 32.0)
  let raw_col_h = content_h + footer_h
  let scrolls = raw_col_h > max_col_h
  let col_h = if scrolls { max_col_h } else { raw_col_h }
  let scroll_h = (col_h - footer_h).max(0.0)
  let x = tab.x - slips_gap_from_tab - slips_width
  let tab_mid_y = tab.y + tab.h * 0.5
  let min_y = screen.y + slips_screen_margin_y
  let max_y = (screen.y + screen.h - slips_screen_margin_y - col_h).max(min_y)
  let y = (tab_mid_y - col_h * 0.5).max(min_y).min(max_y)
  {
    frame: { x, y, w: slips_width, h: col_h, },
    scroll_h,
    content_h,
    scrolls,
    slip_heights,
  }
}

///|
/// Screen rect bridging the 7 pt gap between the slips column and the tally tab
/// so moving the pointer across the gap does not start the close countdown.
pub fn slips_bridge_frame(slips : PanelFrame, tab : PanelFrame) -> PanelFrame {
  let x0 = slips.x + slips.w
  let w = (tab.x - x0).max(0.0)
  let y0 = slips.y.min(tab.y)
  let y1 = (slips.y + slips.h).max(tab.y + tab.h)
  { x: x0, y: y0, w, h: (y1 - y0).max(0.0), }
}

///|
/// Pure hover/open timing state machine for the slips panel.
#derive(Eq, Debug)
pub(all) struct SlipsHoverState {
  /// Slips are open due to pointer hover on the tally tab.
  hover_open : Bool
  /// Continuous milliseconds the pointer has rested on the tab while closed.
  open_dwell_ms : Double
  /// Continuous milliseconds since the pointer left both tab and slips while open.
  close_idle_ms : Double
}

///|
pub fn SlipsHoverState::closed() -> SlipsHoverState {
  { hover_open: false, open_dwell_ms: 0.0, close_idle_ms: 0.0, }
}

///|
/// Advance the slips hover state by `dt_ms` and return `(next_state, open)`.
///
/// - When `!can_show` (empty stack or paste-undo hollow ticks), slips are
///   always closed and timers reset.
/// - `queue_open` opens slips immediately and keeps them open; leaving
///   `queue_open` closes immediately unless the pointer is currently over the
///   tab or slips (or a slip is being edited).
/// - Resting on the tab for `slips_open_delay_ms` opens slips.
/// - Leaving both tab and slips closes after `slips_close_delay_ms` unless
///   `editing` or `queue_open`.
pub fn SlipsHoverState::step(
  self : SlipsHoverState,
  dt_ms~ : Double,
  can_show~ : Bool,
  queue_open~ : Bool,
  over_tab~ : Bool,
  over_slips~ : Bool,
  editing~ : Bool,
) -> (SlipsHoverState, Bool) {
  guard can_show else { return (SlipsHoverState::closed(), false) }
  let dt = dt_ms.max(0.0)
  if queue_open {
    let keep_hover = self.hover_open || over_tab || over_slips
    return (
      { hover_open: keep_hover, open_dwell_ms: 0.0, close_idle_ms: 0.0, },
      true,
    )
  }
  if !self.hover_open {
    if editing {
      return (
        { hover_open: true, open_dwell_ms: 0.0, close_idle_ms: 0.0, },
        true,
      )
    }
    if over_tab {
      let dwell = self.open_dwell_ms + dt
      if dwell >= slips_open_delay_ms {
        ({ hover_open: true, open_dwell_ms: 0.0, close_idle_ms: 0.0, }, true)
      } else {
        (
          { hover_open: false, open_dwell_ms: dwell, close_idle_ms: 0.0, },
          false,
        )
      }
    } else {
      (SlipsHoverState::closed(), false)
    }
  } else if editing || over_tab || over_slips {
    ({ hover_open: true, open_dwell_ms: 0.0, close_idle_ms: 0.0, }, true)
  } else {
    let idle = self.close_idle_ms + dt
    if idle >= slips_close_delay_ms {
      (SlipsHoverState::closed(), false)
    } else {
      ({ hover_open: true, open_dwell_ms: 0.0, close_idle_ms: idle, }, true)
    }
  }
}
