///|
/// Markdown export formatting (paste and clipboard). Queues are stored as JSON
/// (`storage.mbt`).

///|
/// Format notes for pasting/exporting as clean Markdown.
pub fn compose(notes : Array[Note]) -> String {
  notes
  .map(fn(note) {
    let head = match note.anchor {
      Element(el) => blockquote(el.paste_lines().join("\n"))
      Passage(q) => blockquote(q)
      Free => ""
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
