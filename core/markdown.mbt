///|
/// Markdown export formatting (paste and clipboard).

///|
/// Format notes for pasting/exporting as clean Markdown. A slip whose text was
/// deleted leaves nothing.
pub fn export_markdown(notes : Array[Note]) -> String {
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
  .filter(text => !trimmed(text).is_empty())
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
