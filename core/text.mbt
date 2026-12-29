///|
/// Rough text measuring, for sizes that are settled before AppKit lays out.

///|
/// Width of `ch` in Latin characters: East Asian characters and emoji take two.
pub fn char_units(ch : Char) -> Int32 {
  let wide = ch
    is ('\u{1100}'..<='\u{115F}'
    | '\u{2E80}'..<='\u{A4CF}'
    | '\u{AC00}'..<='\u{D7A3}'
    | '\u{F900}'..<='\u{FAFF}'
    | '\u{FE30}'..<='\u{FE6F}'
    | '\u{FF00}'..<='\u{FF60}'
    | '\u{FFE0}'..<='\u{FFE6}'
    | '\u{1F300}'..<='\u{1FAFF}'
    | '\u{20000}'..<='\u{3FFFD}')
  if wide {
    2
  } else {
    1
  }
}

///|
pub fn text_units(text : StringView) -> Int32 {
  text.iter().fold(init=0, (sum, ch) => sum + char_units(ch))
}

///|
/// Wrap one paragraph into lines of at most `max` units. A word moves to the
/// next line whole when it fits there; longer words, and text with no spaces
/// such as Chinese or Japanese, break anywhere.
pub fn wrap_units(text : StringView, max : Int32) -> Array[String] {
  let lines : Array[String] = []
  let mut line = StringBuilder()
  let mut used : Int32 = 0
  let flush = () => {
    lines.push(line.to_string().trim_end().to_owned())
    line = StringBuilder()
    used = 0
  }
  for i, word in text.split(" ") {
    let units = text_units(word)
    let breaks_anywhere = units > max ||
      word.iter().any(ch => char_units(ch) > 1)
    if i > 0 && used > 0 {
      if used + 1 > max || (!breaks_anywhere && used + 1 + units > max) {
        flush()
      } else {
        line.write_char(' ')
        used += 1
      }
    }
    for ch in word {
      let u = char_units(ch)
      if used + u > max {
        flush()
      }
      line.write_char(ch)
      used += u
    }
  }
  flush()
  lines
}
