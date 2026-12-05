///|
/// Graphite palette constants and pure text-formatting helpers.

///|
let ink_primary : String = "#F2F2F0"

///|
let ink_tertiary : String = "#8E8E8A"

///|
let ink_key : String = "#C7C7C3"

///|
let hairline_class : String = "bg-[#FFFFFF14]"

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
fn short_stack_name(name : String) -> String {
  for part in name.split(" ") {
    let t = part.trim().to_owned()
    if !t.is_empty() {
      return t
    }
  }
  name
}

///|
fn shortcut_display(sc : @core.Shortcut?) -> String {
  match sc {
    Some(s) => s.label()
    None => "Off"
  }
}

///|
fn format_elapsed(meter : @core.Meter) -> String {
  let secs = meter.elapsed_seconds()
  let mins = secs / 60
  let rem = secs % 60
  let pad = if rem < 10 { "0" } else { "" }
  "\{mins}:\{pad}\{rem}"
}
