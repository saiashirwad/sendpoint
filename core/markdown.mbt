///|
/// Markdown stack persistence and export formatting.

///|
let empty_placeholder : String = "_No notes yet._"

///|
let prompt_prefix : String = "<!-- sendpoint-prompt: "

///|
let prompt_suffix : String = " -->"

///|
/// Format notes for pasting/exporting as clean Markdown.
pub fn compose(notes : Array[Note]) -> String {
  notes
  .map(fn(note) {
    let parts = [blockquote(note.quote), note.body].filter(fn(s) {
      !s.is_empty()
    })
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
/// Format notes with an optional leading preamble for clipboard paste.
pub fn export_markdown(preamble : String, notes : Array[Note]) -> String {
  let t = trimmed(preamble)
  if t.is_empty() {
    compose(notes)
  } else {
    "\{t}\n\n\{compose(notes)}"
  }
}

///|
fn escape_prompt_comment(prompt : String) -> String {
  let buf = StringBuilder()
  for ch in prompt {
    match ch {
      '\\' => buf.write_string("\\\\")
      '\n' => buf.write_string("\\n")
      '>' => buf.write_string("\\>")
      '\r' => ()
      _ => buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn unescape_prompt_comment(text : StringView) -> String {
  let buf = StringBuilder()
  let mut esc = false
  for ch in text {
    if esc {
      match ch {
        'n' => buf.write_char('\n')
        '\\' => buf.write_char('\\')
        '>' => buf.write_char('>')
        _ => {
          buf.write_char('\\')
          buf.write_char(ch)
        }
      }
      esc = false
    } else if ch == '\\' {
      esc = true
    } else {
      buf.write_char(ch)
    }
  }
  if esc {
    buf.write_char('\\')
  }
  buf.to_string()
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
    let has_quote = !note.quote.is_empty()
    let escaped_body = escape_body_for_storage(note.body, has_quote)
    let parts = [blockquote(note.quote), escaped_body].filter(fn(s) {
      !s.is_empty()
    })
    parts.join("\n\n")
  })
  .join("\n\n---\n\n")
}

///|
/// Serialize a stack to its lossless Markdown persistence format.
pub fn stack_document(
  name~ : String,
  notes~ : Array[Note],
  prompt~ : String = "",
) -> String {
  let p = trimmed(prompt)
  let header = if p.is_empty() {
    "# \{name}\n\n"
  } else {
    "# \{name}\n\{prompt_prefix}\{escape_prompt_comment(p)}\{prompt_suffix}\n\n"
  }
  let body = if notes.is_empty() {
    empty_placeholder
  } else {
    compose_for_storage(notes)
  }
  "\{header}\{body}\n"
}

///|
/// Parse a Markdown stack document into `(prompt, notes)`.
/// Compatible with both legacy unescaped files and lossless escaped files.
pub fn parse_stack_document_full(text : StringView) -> (String, Array[Note]) {
  let lines : Array[StringView] = text.split("\n").collect()
  let mut idx = 0
  if idx < lines.length() && lines[idx].has_prefix("# ") {
    idx += 1
  }
  let mut prompt = ""
  if idx < lines.length() &&
    lines[idx].has_prefix(prompt_prefix) &&
    lines[idx].has_suffix(prompt_suffix) {
    let line = lines[idx]
    let raw = line.clamped_view(
      start=prompt_prefix.length(),
      end=line.length() - prompt_suffix.length(),
    )
    prompt = unescape_prompt_comment(raw)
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
  (prompt, notes)
}

///|
/// Parse only the notes from a Markdown stack document.
pub fn parse_stack_document(text : StringView) -> Array[Note] {
  parse_stack_document_full(text).1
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
  let quote = trimmed(quote_lines.join("\n"))
  let has_quote = !quote.is_empty()
  let resolved_body = if raw_body == empty_placeholder {
    ""
  } else {
    unescape_body_from_storage(raw_body, has_quote)
  }
  if quote.is_empty() && resolved_body.is_empty() {
    None
  } else {
    Some({ quote, body: resolved_body, })
  }
}
