///|
/// Markdown queue persistence and export formatting.

///|
let empty_placeholder : String = "_No notes yet._"

///|
let legacy_prompt_prefix : String = "<!-- sendpoint-prompt: "

///|
let legacy_prompt_suffix : String = " -->"

///|
/// Parse a screen-annotation payload (single path, `![Annotation](path)`, or
/// multi-frame `Contact sheet: ...` + `- #N (elapsed) [label] — path` lines)
/// into `(frames, contact_sheet)`.
pub fn parse_annotation_payload(payload : String) -> (Array[Frame], String) {
  let raw = trimmed(payload)
  guard !raw.is_empty() else { return ([], "") }
  let cs_marker = "Contact sheet:"
  let img_marker = "![Annotation]("
  let frame_marker = "![Frame]("
  if raw[:].has_prefix(cs_marker) || raw[:].contains("\n- #") {
    let lines : Array[StringView] = raw[:].split("\n").collect()
    let mut cs_path = ""
    let frames : Array[Frame] = []
    let dash_sep = " — "
    for ln_raw in lines {
      let ln = ln_raw.trim()
      if ln.has_prefix(cs_marker) {
        cs_path = ln.clamped_view(start=cs_marker.length()).trim().to_owned()
      } else if ln.has_prefix("- #") {
        if ln.find(dash_sep) is Some(d_idx) {
          let fpath = ln
            .clamped_view(start=d_idx + dash_sep.length())
            .trim()
            .to_owned()
          let meta = ln.clamped_view(start=0, end=d_idx)
          let elapsed = match (meta.find("("), meta.find(")")) {
            (Some(a), Some(b)) if b > a + 1 =>
              meta.clamped_view(start=a + 1, end=b).trim().to_owned()
            _ => ""
          }
          let label = match (meta.find("["), meta.find("]")) {
            (Some(a), Some(b)) if b > a + 1 =>
              meta.clamped_view(start=a + 1, end=b).trim().to_owned()
            _ => ""
          }
          if !fpath.is_empty() {
            frames.push({ path: fpath, elapsed, label, })
          }
        }
      }
    }
    if frames.is_empty() && !cs_path.is_empty() {
      frames.push(Frame::new(path=cs_path))
    }
    return (frames, cs_path)
  }
  if raw[:].has_prefix(img_marker) {
    let after = raw[:].clamped_view(start=img_marker.length())
    let path = match after.find(")") {
      Some(end_idx) =>
        after.clamped_view(start=0, end=end_idx).trim().to_owned()
      None => ""
    }
    if !path.is_empty() {
      return ([Frame::new(path~)], "")
    }
    return ([], "")
  }
  if raw[:].has_prefix(frame_marker) {
    let after = raw[:].clamped_view(start=frame_marker.length())
    let path = match after.find(")") {
      Some(end_idx) =>
        after.clamped_view(start=0, end=end_idx).trim().to_owned()
      None => ""
    }
    if !path.is_empty() {
      return ([Frame::new(path~)], "")
    }
    return ([], "")
  }
  if !raw.contains("\n") {
    return ([Frame::new(path=raw)], "")
  }
  ([], "")
}

///|
fn split_legacy_body_attachments(
  body : String,
) -> (String, Array[Frame], String) {
  let markers = ["Contact sheet:", "![Annotation](", "![Frame]("]
  for marker in markers {
    if body[:].find(marker) is Some(idx) {
      let prose = body[:].clamped_view(start=0, end=idx).trim().to_owned()
      let suffix = body[:].clamped_view(start=idx).trim().to_owned()
      let (frames, cs) = parse_annotation_payload(suffix)
      return (prose, frames, cs)
    }
  }
  (body, [], "")
}

///|
fn format_frames_markdown(
  frames : Array[Frame],
  contact_sheet : String,
) -> String {
  guard !frames.is_empty() else { return "" }
  if frames.length() == 1 && contact_sheet.is_empty() {
    return "![Annotation](\{frames[0].path})"
  }
  let lines : Array[String] = []
  if !contact_sheet.is_empty() {
    lines.push("Contact sheet: \{contact_sheet}")
  }
  for i in 0..<frames.length() {
    let f = frames[i]
    let meta = if !f.elapsed.is_empty() && !f.label.is_empty() {
      " (\{f.elapsed}) [\{f.label}]"
    } else if !f.elapsed.is_empty() {
      " (\{f.elapsed})"
    } else if !f.label.is_empty() {
      " [\{f.label}]"
    } else {
      ""
    }
    lines.push("- #\{i + 1}\{meta} — \{f.path}")
  }
  lines.join("\n")
}

///|
/// Format notes for pasting/exporting as clean Markdown.
pub fn compose(notes : Array[Note]) -> String {
  notes
  .map(fn(note) {
    let parts = [
      blockquote(note.quote),
      note.body,
      format_frames_markdown(note.frames, note.contact_sheet),
    ].filter(fn(s) { !s.is_empty() })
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
    let has_quote = !note.quote.is_empty()
    let escaped_body = escape_body_for_storage(note.body, has_quote)
    let frames_md = format_frames_markdown(note.frames, note.contact_sheet)
    let parts = [blockquote(note.quote), escaped_body, frames_md].filter(fn(s) {
      !s.is_empty()
    })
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
/// comments and extracting frame attachments into typed `Note.frames`).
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
  let quote = trimmed(quote_lines.join("\n"))
  let has_quote = !quote.is_empty()
  let unescaped = if raw_body == empty_placeholder {
    ""
  } else {
    unescape_body_from_storage(raw_body, has_quote)
  }
  let (prose, frames, contact_sheet) = split_legacy_body_attachments(unescaped)
  if quote.is_empty() && prose.is_empty() && frames.is_empty() {
    None
  } else {
    Some({ quote, body: prose, frames, contact_sheet, })
  }
}
