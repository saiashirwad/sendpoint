///|
/// Pure cleanup of a voice transcript before it lands in a note.

///|
/// Stock phrases a speech model invents for a near-silent clip (a breath or
/// room noise decodes as "Thank you." or "Okay."). Real speech says these too,
/// so they are dropped only as the whole text of a take the voice activity
/// detector heard no speech in.
let silence_phrases : ReadOnlyArray[String] = [
  "Thank you", "Thank you very much", "Thank you so much", "Thank you for watching",
  "Thanks for watching", "Thanks", "Okay", "OK", "Bye", "Bye bye", "You",
]

///|
/// Typographic punctuation outside ASCII that never belongs to a word.
fn is_unicode_punctuation(c : Char) -> Bool {
  match c {
    '\u{2018}'
    | '\u{2019}'
    | '\u{201C}'
    | '\u{201D}'
    | '\u{2026}'
    | '\u{2013}'
    | '\u{2014}'
    | '\u{00AB}'
    | '\u{00BB}'
    | '\u{00BF}'
    | '\u{00A1}'
    | '\u{3001}'
    | '\u{3002}'
    | '\u{FF0C}'
    | '\u{FF01}'
    | '\u{FF1F}'
    | '\u{00A0}' => true
    _ => false
  }
}

///|
/// Letters and digits, including non-ASCII letters.
fn is_word_char(c : Char) -> Bool {
  c.is_ascii_alphabetic() ||
  c.is_ascii_digit() ||
  (c.to_int() > 127 && !c.is_whitespace() && !is_unicode_punctuation(c))
}

///|
/// The text's words, lowercased, with all punctuation and spacing dropped.
fn word_tokens(text : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for c in text {
    if is_word_char(c) {
      buf.write_char(c.to_ascii_lowercase())
    } else if !buf.is_empty() {
      out.push(buf.to_string())
      buf.reset()
    }
  }
  if !buf.is_empty() {
    out.push(buf.to_string())
  }
  out
}

///|
/// Whether `text` is nothing but one of the silence phrases, matched on its
/// words alone, case-insensitively.
fn is_silence_phrase(text : String) -> Bool {
  let tokens = word_tokens(text)
  !tokens.is_empty() &&
  silence_phrases.iter().any(fn(p) { word_tokens(p) == tokens })
}

///|
/// The text a take's transcript contributes to its note. `heard` is whether
/// the voice activity detector heard speech in the take.
///
/// ```mbt check
/// test {
///   inspect(@core.transcript_text("Thank you.", heard=false), content="")
///   inspect(@core.transcript_text("Thank you.", heard=true), content="Thank you.")
/// }
/// ```
pub fn transcript_text(text : String, heard~ : Bool) -> String {
  let text = trimmed(text)
  if !heard && is_silence_phrase(text) {
    ""
  } else {
    text
  }
}
