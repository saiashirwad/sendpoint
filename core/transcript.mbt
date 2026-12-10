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
/// English hesitations a model writes down verbatim (Hex's list). Only English
/// transcripts lose them: "er" and "um" are ordinary words in other languages.
let fillers : ReadOnlyArray[String] = [
  "um", "umm", "uh", "uhh", "erm", "er", "ah",
]

///|
/// Characters that continue a word, so a filler never matches inside
/// "umbrella", "uh-huh", or "ah's".
fn joins_word(c : Char) -> Bool {
  is_word_char(c) || c == '-' || c == '\'' || c == '\u{2019}'
}

///|
/// Horizontal whitespace; line breaks are kept apart.
fn is_space(c : Char) -> Bool {
  c.is_whitespace() && c != '\n'
}

///|
/// Where the filler starting at `start` ends, if one does: a whole word,
/// lowercase or with only its first letter capitalised.
fn filler_at(chars : Array[Char], start : Int32) -> Int32? {
  if start > 0 && joins_word(chars[start - 1]) {
    return None
  }
  for word in fillers {
    let end = start + word.length()
    guard end <= chars.length() else { continue }
    let mut matches = true
    for k, expected in word {
      let c = chars[start + k]
      if !(c == expected || (k == 0 && c == expected.to_ascii_uppercase())) {
        matches = false
        break
      }
    }
    if matches && (end == chars.length() || !joins_word(chars[end])) {
      return Some(end)
    }
  }
  None
}

///|
fn skip_spaces(chars : Array[Char], from : Int32) -> Int32 {
  let mut i = from
  while i < chars.length() && is_space(chars[i]) {
    i += 1
  }
  i
}

///|
/// Where the text continues after a filler ending at `end`, past its own
/// comma or ellipsis.
fn after_filler(chars : Array[Char], end : Int32) -> Int32 {
  let mut i = skip_spaces(chars, end)
  if i < chars.length() && (chars[i] == ',' || chars[i] == '\u{2026}') {
    i += 1
  } else if i + 2 < chars.length() &&
    chars[i] == '.' &&
    chars[i + 1] == '.' &&
    chars[i + 2] == '.' {
    i += 3
  }
  skip_spaces(chars, i)
}

///|
fn trim_end(out : Array[Char], also_comma~ : Bool) -> Unit {
  while out.last() is Some(c) && (is_space(c) || (also_comma && c == ',')) {
    ignore(out.pop())
  }
}

///|
fn sentence_start(out : Array[Char]) -> Bool {
  match out.last() {
    None | Some('.' | '!' | '?' | '\n') => true
    _ => false
  }
}

///|
fn needs_space(out : Array[Char]) -> Bool {
  match out.last() {
    None | Some('\n' | '(' | '[' | '{' | '\u{201C}' | '\u{2018}') => false
    Some('"') => out.length() >= 2 && !out[out.length() - 2].is_whitespace()
    Some(_) => true
  }
}

///|
/// `text` without its filler words (Hex's filler pass). The comma or ellipsis
/// that comes with a filler goes with it, the spaces around it close up, and a
/// capitalised filler that started a sentence hands its capital to the next
/// word. Line breaks are kept.
///
/// ```mbt check
/// test {
///   inspect(
///     @core.remove_fillers("Um, so I think, uh, we ship."),
///     content="So I think, we ship.",
///   )
/// }
/// ```
pub fn remove_fillers(text : String) -> String {
  let chars : Array[Char] = text.iter().collect()
  let out : Array[Char] = []
  let mut removed = false
  let mut capitalize = false
  let mut i = 0
  while i < chars.length() {
    if filler_at(chars, i) is Some(end) {
      trim_end(out, also_comma=false)
      if !removed {
        capitalize = chars[i].is_ascii_uppercase() && sentence_start(out)
      }
      i = after_filler(chars, end)
      removed = true
      continue
    }
    let c = chars[i]
    i += 1
    if removed {
      if is_space(c) {
        continue
      }
      if c == '\n' {
        removed = false
        capitalize = false
        out.push(c)
        continue
      }
      if c is ('.' | '!' | '?' | ',') && sentence_start(out) {
        continue
      }
      removed = false
      let closing = c
        is ('.'
        | ','
        | ';'
        | ':'
        | '!'
        | '?'
        | ')'
        | ']'
        | '}'
        | '\u{201D}'
        | '\u{2019}'
        | '\u{2026}') ||
        (c == '"' && (i >= chars.length() || !is_word_char(chars[i])))
      if closing {
        trim_end(out, also_comma=true)
        capitalize = false
      } else {
        if needs_space(out) {
          out.push(' ')
        }
        if capitalize {
          capitalize = false
          out.push(c.to_ascii_uppercase())
          continue
        }
      }
    }
    out.push(c)
  }
  if removed {
    trim_end(out, also_comma=true)
  }
  String::from_array(out[:])
}

///|
/// Abbreviations whose period does not end a sentence.
let abbreviations : ReadOnlyArray[String] = [
  "al", "approx", "cf", "co", "dr", "eg", "etc", "ie", "inc", "jr", "ltd", "mr",
  "mrs", "ms", "prof", "sr", "st", "vs",
]

///|
/// The letters of the word ending right before `end`, lowercased, with its
/// inner periods dropped ("e.g" → "eg").
fn word_before(chars : Array[Char], end : Int32) -> String {
  let buf : Array[Char] = []
  let mut i = end - 1
  while i >= 0 && (chars[i].is_ascii_alphabetic() || chars[i] == '.') {
    if chars[i] != '.' {
      buf.push(chars[i].to_ascii_lowercase())
    }
    i -= 1
  }
  buf.rev_in_place()
  String::from_array(buf[:])
}

///|
/// Whether the `i` at `at` is the English pronoun: a word of its own, or the
/// start of "i'm", "i'll", "i've", "i'd".
fn pronoun_i_at(chars : Array[Char], at : Int32) -> Bool {
  let n = chars.length()
  let opens = at == 0 ||
    chars[at - 1].is_whitespace() ||
    chars[at - 1] is ('(' | '"' | '\u{201C}')
  guard opens else { return false }
  let next = at + 1
  if next == n ||
    chars[next].is_whitespace() ||
    chars[next] is (',' | '.' | '?' | '!' | ';' | ':' | '"' | '\u{201D}' | ')') {
    return true
  }
  guard chars[next] is ('\'' | '\u{2019}') else { return false }
  let rest = String::from_array(chars[next + 1:]).to_lower()
  for suffix in ["m", "ll", "ve", "d"] {
    let end = next + 1 + suffix.length()
    if rest.has_prefix(suffix) && (end == n || !is_word_char(chars[end])) {
      return true
    }
  }
  false
}

///|
/// English casing basics: the pronoun "i" becomes "I", and a lowercase word
/// right after a sentence-ending `.`, `?`, or `!` gets its capital. Periods
/// of abbreviations ("e.g.", "vs.") and ellipses don't end a sentence.
///
/// ```mbt check
/// test {
///   inspect(
///     @core.english_casing("ok. i think i'm done? yes"),
///     content="ok. I think I'm done? Yes",
///   )
/// }
/// ```
pub fn english_casing(text : String) -> String {
  let chars : Array[Char] = text.iter().collect()
  let n = chars.length()
  for i in 0..<n {
    let c = chars[i]
    if c == 'i' && pronoun_i_at(chars, i) {
      chars[i] = 'I'
    }
    guard c is ('.' | '!' | '?') else { continue }
    if c == '.' &&
      (
        (i > 0 && chars[i - 1] == '.') ||
        (i + 1 < n && chars[i + 1] == '.') ||
        abbreviations.contains(word_before(chars, i))
      ) {
      continue
    }
    let mut j = i + 1
    while j < n &&
          chars[j] is ('"' | '\'' | ')' | ']' | '\u{201D}' | '\u{2019}') {
      j += 1
    }
    guard j < n && chars[j].is_whitespace() else { continue }
    while j < n && chars[j].is_whitespace() {
      j += 1
    }
    if j < n && chars[j].is_ascii_lowercase() {
      chars[j] = chars[j].to_ascii_uppercase()
    }
  }
  String::from_array(chars[:])
}

///|
/// Whether `chars[at:]` starts with `from` (already ASCII-lowercased),
/// ignoring ASCII case, as whole words at both ends.
fn phrase_at(chars : Array[Char], at : Int32, from : Array[Char]) -> Bool {
  let end = at + from.length()
  guard !from.is_empty() && end <= chars.length() else { return false }
  for k, f in from {
    guard chars[at + k].to_ascii_lowercase() == f else { return false }
  }
  let starts_word = is_word_char(from[0]) &&
    at > 0 &&
    is_word_char(chars[at - 1])
  let ends_word = is_word_char(from[from.length() - 1]) &&
    end < chars.length() &&
    is_word_char(chars[end])
  !starts_word && !ends_word
}

///|
/// Apply `[replacements]`: each `from` matches as whole words, ignoring
/// ASCII case, and is written back as `to` exactly. The longest match wins;
/// among equal lengths, the earlier rule.
///
/// ```mbt check
/// test {
///   let rules = FixedArray::from_array(
///     [("sendpoint", "Sendpoint"), ("pr", "PR")][:],
///   )
///   inspect(
///     @core.apply_replacements("open a pr for SendPoint", rules),
///     content="open a PR for Sendpoint",
///   )
/// }
/// ```
pub fn apply_replacements(
  text : String,
  rules : FixedArray[(String, String)],
) -> String {
  guard !rules.is_empty() else { return text }
  let froms : Array[Array[Char]] = rules
    .iter()
    .map(fn(r) { r.0.iter().map(fn(c) { c.to_ascii_lowercase() }).collect() })
    .collect()
  let chars : Array[Char] = text.iter().collect()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let mut best : Int32? = None
    for k, from in froms {
      if phrase_at(chars, i, from) &&
        (best is None || from.length() > froms[best.unwrap()].length()) {
        best = Some(k)
      }
    }
    match best {
      Some(k) => {
        buf.write_string(rules[k].1)
        i += froms[k].length()
      }
      None => {
        buf.write_char(chars[i])
        i += 1
      }
    }
  }
  buf.to_string()
}

///|
/// Whether `model` transcribes English (Parakeet) rather than many languages
/// (Qwen3-ASR); mirrors the native side's model choice.
fn is_english_model(model : String) -> Bool {
  !model.contains("qwen3")
}

///|
/// The text a take's transcript contributes to its note under `config`.
/// `heard` is whether the voice activity detector heard speech in the take:
/// a phantom "Thank you." from a take it heard nothing in is dropped. English
/// transcripts lose their fillers (with `remove_fillers`) and get basic
/// casing; `[replacements]` apply last, so their output stays exact.
///
/// ```mbt check
/// test {
///   let cfg = @core.Config::default()
///   inspect(@core.transcript_text("Thank you.", heard=false, cfg), content="")
///   inspect(
///     @core.transcript_text("um, i agree.", heard=true, cfg),
///     content="I agree.",
///   )
/// }
/// ```
pub fn transcript_text(text : String, heard~ : Bool, config : Config) -> String {
  let text = trimmed(text)
  if !heard && is_silence_phrase(text) {
    return ""
  }
  let english = is_english_model(config.voice_model)
  let text = if english && config.remove_fillers {
    remove_fillers(text)
  } else {
    text
  }
  let text = if english { english_casing(text) } else { text }
  trimmed(apply_replacements(text, config.replacements))
}
