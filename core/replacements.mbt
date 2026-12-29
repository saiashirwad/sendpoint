///|
/// Whole-phrase transcript corrections as editable text, one `heard = written`
/// per line. A phrase holding `=`, quotes, or edge spaces is quoted.

///|
fn quote_string(s : String) -> String {
  let buf = StringBuilder()
  buf.write_char('"')
  for ch in s {
    match ch {
      '\\' => buf.write_string("\\\\")
      '"' => buf.write_string("\\\"")
      '\n' => buf.write_string("\\n")
      '\t' => buf.write_string("\\t")
      _ => buf.write_char(ch)
    }
  }
  buf.write_char('"')
  buf.to_string()
}

///|
fn parse_quoted_value(raw : StringView) -> String? {
  let s = raw.trim()
  guard s is ['"', .. inner, '"'] else { return None }
  // The last quote has to be the one that closes the first.
  let mut escaped = false
  for ch in inner {
    if escaped {
      escaped = false
    } else if ch == '\\' {
      escaped = true
    } else if ch == '"' {
      return None
    }
  }
  guard !escaped else { return None }
  Some(unescape_string(inner))
}

///|
/// Split `key = value`; a quoted key may hold `=` and escapes.
fn split_assignment(line : StringView) -> (String, StringView)? {
  if line is ['"', .. rest] {
    let mut escaped = false
    // Where `ch` starts, in the UTF-16 units views are cut by.
    let mut i = 0
    for ch in rest {
      if escaped {
        escaped = false
      } else if ch == '\\' {
        escaped = true
      } else if ch == '"' {
        let after = rest.clamped_view(start=i + 1).trim_start()
        guard after is ['=', .. value] else { return None }
        return Some((unescape_string(rest.clamped_view(end=i)), value.trim()))
      }
      i += ch.utf16_len()
    }
    return None
  }
  guard line.find("=") is Some(eq_idx) else { return None }
  Some(
    (
      line.clamped_view(start=0, end=eq_idx).trim().to_owned(),
      line.clamped_view(start=eq_idx + 1).trim(),
    ),
  )
}

///|
fn unescape_string(s : StringView) -> String {
  let buf = StringBuilder()
  let mut escaped = false
  for ch in s {
    if escaped {
      match ch {
        'n' => buf.write_char('\n')
        't' => buf.write_char('\t')
        '"' => buf.write_char('"')
        '\\' => buf.write_char('\\')
        _ => {
          buf.write_char('\\')
          buf.write_char(ch)
        }
      }
      escaped = false
    } else if ch == '\\' {
      escaped = true
    } else {
      buf.write_char(ch)
    }
  }
  if escaped {
    buf.write_char('\\')
  }
  buf.to_string()
}

///|
fn replacement_phrase(s : String) -> String {
  let plain = !s.is_empty() &&
    trimmed(s) == s &&
    !s.iter().any(ch => ch is ('=' | '"' | '\\' | '\n' | '\r' | '\t'))
  if plain {
    s
  } else {
    quote_string(s)
  }
}

///|
/// The corrections as text `parse_replacements` reads back.
pub fn replacements_text(replacements : FixedArray[(String, String)]) -> String {
  replacements
  .iter()
  .map(r => "\{replacement_phrase(r.0)} = \{replacement_phrase(r.1)}")
  .collect()
  .join("\n")
}

///|
/// Read the corrections back from edited text. `Err` names the first line
/// that is not a correction, so nothing typed is dropped silently.
pub fn parse_replacements(
  text : String,
) -> Result[FixedArray[(String, String)], String] {
  let out : Array[(String, String)] = []
  let mut line_no : Int32 = 0
  for raw in text.split("\n") {
    line_no += 1
    let line = raw.trim()
    guard !line.is_empty() else { continue }
    guard split_assignment(line) is Some((from, value)) else {
      return Err("Line \{line_no}: write it as heard = written")
    }
    guard !from.is_empty() else {
      return Err("Line \{line_no}: nothing before the =")
    }
    let to = if value is ['"', ..] {
      guard parse_quoted_value(value) is Some(to) else {
        return Err("Line \{line_no}: put a quoted text in one pair of quotes")
      }
      to
    } else {
      value.to_owned()
    }
    out.push((from, to))
  }
  Ok(FixedArray::from_array(out[:]))
}
