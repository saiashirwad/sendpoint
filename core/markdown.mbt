///|
/// Markdown queue persistence and export formatting.

///|
let empty_placeholder : String = "_No notes yet._"

///|
let legacy_prompt_prefix : String = "<!-- sendpoint-prompt: "

///|
let legacy_prompt_suffix : String = " -->"

///|
/// Format notes for pasting/exporting as clean Markdown.
pub fn compose(notes : Array[Note]) -> String {
  notes
  .map(fn(note) {
    let head = match note.element {
      Some(el) => blockquote(el.paste_lines().join("\n"))
      None => blockquote(note.quote)
    }
    let parts = [head, note.body].filter(fn(s) { !s.is_empty() })
    parts.join("\n\n")
  })
  .join("\n\n---\n\n")
}

///|
fn blockquote(quote : String) -> String {
  guard !quote.is_empty() else { return "" }
  quote
  .split("\n")
  .map(fn(line) { if line.is_empty() { ">" } else { "> \{line}" } })
  .join("\n")
}

///|
/// Format notes for clipboard paste.
pub fn export_markdown(notes : Array[Note]) -> String {
  compose(notes)
}

///|
/// Check whether a line is zero or more backslashes followed by a structural
/// marker (`---`, `_No notes yet._`, or optionally `>`).
fn needs_line_escape(line : StringView, escape_quote_prefix : Bool) -> Bool {
  let t = line.trim()
  let mut rest = t
  while rest is ['\\', .. tail] {
    rest = tail
  }
  if rest == "---" || rest == empty_placeholder[:] {
    return true
  }
  if escape_quote_prefix && rest is ['>', ..] {
    return true
  }
  false
}

///|
fn escape_body_for_storage(body : String, has_quote : Bool) -> String {
  guard !body.is_empty() else { return "" }
  let lines : Array[StringView] = body.split("\n").collect()
  let out : Array[String] = []
  for i in 0..<lines.length() {
    let line = lines[i]
    let esc_quote = !has_quote && i == 0
    if needs_line_escape(line, esc_quote) {
      out.push("\\\{line}")
    } else {
      out.push(line.to_owned())
    }
  }
  out.join("\n")
}

///|
fn unescape_body_from_storage(body : String, has_quote : Bool) -> String {
  guard !body.is_empty() else { return "" }
  let lines : Array[StringView] = body.split("\n").collect()
  let out : Array[String] = []
  for i in 0..<lines.length() {
    let line = lines[i]
    let esc_quote = !has_quote && i == 0
    if line is ['\\', .. tail] && needs_line_escape(tail, esc_quote) {
      out.push(tail.to_owned())
    } else {
      out.push(line.to_owned())
    }
  }
  out.join("\n")
}

///|
fn compose_for_storage(notes : Array[Note]) -> String {
  notes
  .map(fn(note) {
    let has_quote = !note.quote.is_empty() || note.element is Some(_)
    let escaped_body = escape_body_for_storage(note.body, has_quote)
    let head = match note.element {
      Some(el) => blockquote(el.storage_lines().join("\n"))
      None => blockquote(note.quote)
    }
    let parts = [head, escaped_body].filter(fn(s) { !s.is_empty() })
    parts.join("\n\n")
  })
  .join("\n\n---\n\n")
}

///|
/// Serialize a queue to its lossless Markdown persistence format.
pub fn stack_document(name~ : String, notes~ : Array[Note]) -> String {
  let header = "# \{name}\n\n"
  let body = if notes.is_empty() {
    empty_placeholder
  } else {
    compose_for_storage(notes)
  }
  "\{header}\{body}\n"
}

///|
/// Parse notes from a Markdown queue document.
/// Compatible with legacy files (ignoring `<!-- sendpoint-prompt: ... -->`
/// comments).
pub fn parse_stack_document(text : StringView) -> Array[Note] {
  let lines : Array[StringView] = text.split("\n").collect()
  let mut idx = 0
  if idx < lines.length() && lines[idx].has_prefix("# ") {
    idx += 1
  }
  if idx < lines.length() &&
    lines[idx].has_prefix(legacy_prompt_prefix) &&
    lines[idx].has_suffix(legacy_prompt_suffix) {
    idx += 1
  }
  let notes : Array[Note] = []
  let mut chunk : Array[StringView] = []
  for i in idx..<lines.length() {
    let line = lines[i]
    if line.trim() == "---" {
      if parse_note(chunk) is Some(note) {
        notes.push(note)
      }
      chunk = []
    } else {
      chunk.push(line)
    }
  }
  if parse_note(chunk) is Some(note) {
    notes.push(note)
  }
  notes
}

///|
fn parse_note(lines : Array[StringView]) -> Note? {
  let mut start = 0
  let mut end = lines.length()
  while start < end && lines[start].trim().is_empty() {
    start += 1
  }
  while end > start && lines[end - 1].trim().is_empty() {
    end -= 1
  }
  let quote_lines : Array[String] = []
  while start < end && lines[start].has_prefix(">") {
    let line = lines[start]
    let content = if line.has_prefix("> ") {
      line.clamped_view(start=2).to_owned()
    } else {
      line.clamped_view(start=1).to_owned()
    }
    quote_lines.push(content)
    start += 1
  }
  while start < end && lines[start].trim().is_empty() {
    start += 1
  }
  let body_lines : Array[String] = []
  for i in start..<end {
    body_lines.push(lines[i].to_owned())
  }
  let raw_body = trimmed(body_lines.join("\n"))
  let element = ElementAnchor::parse_storage(quote_lines)
  let quote = if element is Some(_) {
    ""
  } else {
    trimmed(quote_lines.join("\n"))
  }
  let has_quote = !quote.is_empty() || element is Some(_)
  let unescaped = if raw_body == empty_placeholder {
    ""
  } else {
    unescape_body_from_storage(raw_body, has_quote)
  }
  if quote.is_empty() && element is None && unescaped.is_empty() {
    None
  } else {
    Some({ quote, body: unescaped, element, })
  }
}
