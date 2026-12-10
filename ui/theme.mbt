///|
/// Graphite palette constants and pure text-formatting helpers.

///|
let ink_primary : String = "#F2F2F0"

///|
let ink_tertiary : String = "#9C9C98"

///|
let ink_key : String = "#C7C7C3"

///|
/// The recording capsule (Recording / Transcribing): a 232x44 pill.
pub let capsule_width : Double = 232.0

///|
pub let capsule_height : Double = 44.0

///|
/// Transcript capsule (VoicePreview): wrap width and type size.
let preview_chars_per_line : Int32 = 50

///|
let preview_font_size : Double = 13.5

///|
/// Line advance of the transcript at `preview_font_size`.
let preview_line_px : Double = 20.0

///|
/// The transcript capsule shows at most this many lines (the rest is cut
/// with an ellipsis; the full note is in the slips).
let preview_max_lines : Int32 = 3

///|
/// Approximate advance of one character at `preview_font_size`.
let preview_char_px : Double = 7.3

///|
/// Widest transcript capsule.
let preview_max_width : Double = 420.0

///|
/// Size of the transcript capsule for `note`: as wide as its longest line
/// (at least the recording capsule's width), 44 tall for one line plus 20
/// per extra line (at most three). The host sizes the window from this; the
/// view wraps the same way.
pub fn preview_capsule_size(note : @core.Note) -> (Double, Double) {
  let lines = preview_lines(note)
  let mut longest : Int32 = 0
  for l in lines {
    longest = longest.max(l.length())
  }
  let w = (longest.to_double() * preview_char_px + 40.0)
    .max(capsule_width)
    .min(preview_max_width)
  let extra = (lines.length() - 1).max(0).to_double()
  let h = capsule_height + extra * preview_line_px
  (w, h)
}

///|
/// Quiet label ink inside the capsule.
let ink_capsule : String = "#BEBEBA"

///|
/// Capsule label for the quote a note is about: "“ N lines" for a
/// multi-line quote, "“ N words" for a single line, "New note" when empty.
pub fn capsule_label(quote : String) -> String {
  let mut lines : Int32 = 0
  let mut words : Int32 = 0
  for line in quote.split("\n") {
    if line.trim().is_empty() {
      continue
    }
    lines += 1
    for part in line.split(" ") {
      if !part.trim().is_empty() {
        words += 1
      }
    }
  }
  if lines == 0 {
    "New note"
  } else if lines > 1 {
    "\u{201C} \{lines} lines"
  } else if words == 1 {
    "\u{201C} 1 word"
  } else {
    "\u{201C} \{words} words"
  }
}

///|
let enter_ms : Double = 180.0

///|
let enter_rise_px : Double = 6.0

///|
let hint_fade_ms : Double = 150.0

///|
let hairline_class : String = "bg-[#FFFFFF14]"

///|
/// A small control sitting on the glass: a lighter pane of the same glass.
let glass_chip_class : String = "bg-[#FFFFFF14] rounded-[7px] border border-[#FFFFFF1F]"

///|
/// A chip that is on (the selected segment, a primary action).
let glass_chip_on_class : String = "bg-[#FFFFFF2E] rounded-[7px] border border-[#FFFFFF33]"

///|
fn single_line_excerpt(s : String, max_chars : Int32) -> String {
  let buf = StringBuilder()
  let mut count : Int32 = 0
  let mut prev_space = false
  for ch in s {
    let is_ws = ch == '\n' || ch == '\r' || ch == '\t' || ch == ' '
    if is_ws {
      if count > 0 && !prev_space {
        buf.write_char(' ')
        count += 1
        prev_space = true
      }
    } else {
      buf.write_char(ch)
      count += 1
      prev_space = false
    }
    if count >= max_chars {
      buf.write_char('…')
      break
    }
  }
  buf.to_string().trim().to_owned()
}

///|
/// Word-wrap `s` into at most `max_lines` lines of `max_chars` characters,
/// appending `…` to the final line when truncated.
fn wrap_excerpt_lines(
  s : String,
  max_chars : Int32,
  max_lines : Int32,
) -> Array[String] {
  let clean = single_line_excerpt(s, max_chars * (max_lines + 1))
  guard !clean.is_empty() else { return [] }
  let words : Array[String] = []
  for part in clean.split(" ") {
    let w = part.trim().to_owned()
    if !w.is_empty() {
      words.push(w)
    }
  }
  let lines : Array[String] = []
  let mut cur = ""
  let mut truncated = false
  for i in 0..<words.length() {
    let w = words[i]
    let next = if cur.is_empty() { w } else { "\{cur} \{w}" }
    if next.length() <= max_chars {
      cur = next
    } else if lines.length() + 1 < max_lines {
      if !cur.is_empty() {
        lines.push(cur)
        cur = w
      } else {
        lines.push(w.clamped_view(start=0, end=max_chars).to_owned())
        cur = w.clamped_view(start=max_chars).to_owned()
      }
    } else {
      truncated = true
      break
    }
  }
  if !cur.is_empty() {
    if cur.length() > max_chars {
      cur = cur.clamped_view(start=0, end=max_chars - 1).to_owned()
      truncated = true
    }
    lines.push(cur)
  }
  if truncated && !lines.is_empty() {
    let last_idx = lines.length() - 1
    let mut last = lines[last_idx]
    if last.length() >= max_chars {
      last = last.clamped_view(start=0, end=max_chars - 1).trim().to_owned()
    }
    if !last.has_suffix("…") {
      last = "\{last}…"
    }
    lines[last_idx] = last
  }
  lines
}

///|
fn shortcut_display(sc : @core.Shortcut?) -> String {
  match sc {
    Some(s) => s.label()
    None => "Off"
  }
}
