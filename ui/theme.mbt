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
