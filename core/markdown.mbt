pub fn compose(notes : Array[Note]) -> String {
  notes.map(fn(note) {
    let parts = [blockquote(note.quote), note.body].filter(fn(s) { !s.is_empty() })
    parts.join("\n\n")
  }).join("\n\n---\n\n")
}

fn blockquote(quote : String) -> String {
  if quote.is_empty() {
    ""
  } else {
    quote.split("\n").map(fn(line) {
      if line.is_empty() {
        ">"
      } else {
        "> " + line.to_owned()
      }
    }).join("\n")
  }
}

pub fn export_markdown(preamble : String, notes : Array[Note]) -> String {
  let t = trimmed(preamble)
  if t.is_empty() {
    compose(notes)
  } else {
    t + "\n\n" + compose(notes)
  }
}

pub fn stack_document(name~ : String, notes~ : Array[Note]) -> String {
  "# " + name + "\n\n" + (if notes.is_empty() { "_No notes yet._" } else { compose(notes) }) + "\n"
}

pub fn parse_stack_document(text : String) -> Array[Note] {
  let lines = text.split("\n").map(fn(s) { s.to_owned() }).collect()
  let lines_arr : Array[String] = []
  for l in lines {
    lines_arr.push(l)
  }
  if !lines_arr.is_empty() && lines_arr[0].has_prefix("# ") {
    ignore(lines_arr.remove(0))
  }
  let notes : Array[Note] = []
  let mut chunk : Array[String] = []
  let all_lines = lines_arr.copy()
  all_lines.push("---")
  for line in all_lines {
    if trimmed(line) == "---" {
      let parsed = parse_note(chunk)
      match parsed {
        Some(note) => notes.push(note)
        None => ()
      }
      chunk = []
    } else {
      chunk.push(line)
    }
  }
  notes
}

fn parse_note(lines : Array[String]) -> Note? {
  let rest_arr : Array[String] = []
  for l in lines {
    rest_arr.push(l)
  }
  while !rest_arr.is_empty() && trimmed(rest_arr[0]).is_empty() {
    ignore(rest_arr.remove(0))
  }
  while !rest_arr.is_empty() && trimmed(rest_arr[rest_arr.length() - 1]).is_empty() {
    ignore(rest_arr.pop())
  }
  let quote_lines : Array[String] = []
  while !rest_arr.is_empty() && rest_arr[0].has_prefix(">") {
    let line = rest_arr[0]
    let content = if line.has_prefix("> ") {
      line.clamped_view(start=2, end=line.length()).to_owned()
    } else {
      line.clamped_view(start=1, end=line.length()).to_owned()
    }
    quote_lines.push(content)
    ignore(rest_arr.remove(0))
  }
  while !rest_arr.is_empty() && trimmed(rest_arr[0]).is_empty() {
    ignore(rest_arr.remove(0))
  }
  let body_text = rest_arr.join("\n")
  let body = trimmed(body_text)
  let quote = trimmed(quote_lines.join("\n"))
  let resolved_body = if body == "_No notes yet._" { "" } else { body }
  let note : Note = { quote, body: resolved_body }
  if note.quote.is_empty() && note.body.is_empty() {
    None
  } else {
    Some(note)
  }
}
