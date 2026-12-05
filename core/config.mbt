/// Sendpoint configuration parser and types.

pub let stack_count : Int = 4

#derive(Eq, Debug)
pub(all) enum Action {
  Note
  Speak
  Paste
  Open
  Clear
  Stack1
  Stack2
  Stack3
  Stack4
}

pub fn Action::all() -> Array[Action] {
  [Note, Speak, Paste, Open, Clear, Stack1, Stack2, Stack3, Stack4]
}

pub fn Action::index(self : Action) -> Int {
  match self {
    Note => 0
    Speak => 1
    Paste => 2
    Open => 3
    Clear => 4
    Stack1 => 5
    Stack2 => 6
    Stack3 => 7
    Stack4 => 8
  }
}

pub fn Action::name(self : Action) -> String {
  match self {
    Note => "note"
    Speak => "speak"
    Paste => "paste"
    Open => "open"
    Clear => "clear"
    Stack1 => "stack1"
    Stack2 => "stack2"
    Stack3 => "stack3"
    Stack4 => "stack4"
  }
}

pub let mod_cmd : Int = 0x100
pub let mod_shift : Int = 0x200
pub let mod_opt : Int = 0x800
pub let mod_ctrl : Int = 0x1000

#derive(Eq, Debug)
pub(all) struct Shortcut {
  code : Int
  mods : Int
}

#derive(Eq, Debug)
pub(all) enum VoiceMode {
  Hold
  Tap
}

#derive(Eq, Debug)
pub(all) struct Config {
  keys : Array[Shortcut?]
  names : Array[String]
  mut voice : VoiceMode
  mut voice_model : String
  mut preamble : String
  mut lines : Int
  mut font_size : Double
  mut opacity : Double
  mut width : Double
  problems : Array[String]
}

pub fn Config::default() -> Config {
  {
    keys: [
      Some({ code: 5, mods: mod_cmd }),             // note   ⌘G
      Some({ code: 14, mods: mod_cmd }),            // speak  ⌘E
      Some({ code: 9, mods: mod_ctrl | mod_cmd }),   // paste  ⌃⌘V
      Some({ code: 1, mods: mod_ctrl | mod_cmd }),   // open   ⌃⌘S
      Some({ code: 51, mods: mod_ctrl | mod_cmd }),  // clear  ⌃⌘⌫
      Some({ code: 4, mods: mod_opt }),             // ⌥H
      Some({ code: 38, mods: mod_opt }),            // ⌥J
      Some({ code: 40, mods: mod_opt }),            // ⌥K
      Some({ code: 37, mods: mod_opt }),            // ⌥L
    ],
    names: ["Reading notes", "Ideas", "Questions", "Scratch"],
    voice: Hold,
    voice_model: "Qwen/Qwen3-ASR-1.7B",
    preamble: "",
    lines: 4,
    font_size: 14.0,
    opacity: 0.86,
    width: 460.0,
    problems: [],
  }
}

pub let default_config_text : String =
  #|# Sendpoint. Changes apply as soon as you save this file.
  #|#
  #|# A shortcut is modifiers joined by "+" (cmd, opt, ctrl, shift) and then a key:
  #|# a-z, 0-9, f1-f12, space, return, tab, escape, delete, up, down, left, right,
  #|# or one of , . / ; ' [ ] - = ` \. Use "" to turn a shortcut off.
  #|
  #|[keys]
  #|note   = "cmd+g"        # type a note about the selection
  #|speak  = "cmd+e"        # speak a note; see [voice]
  #|paste  = "ctrl+cmd+v"   # paste the current stack as Markdown, then clear it
  #|open   = "ctrl+cmd+s"   # open the current stack as a Markdown file
  #|clear  = "ctrl+cmd+delete"   # empty the current stack without pasting
  #|stack1 = "opt+h"        # switch stacks
  #|stack2 = "opt+j"
  #|stack3 = "opt+k"
  #|stack4 = "opt+l"
  #|
  #|[voice]
  #|mode = "hold"   # hold: talk while the key is down, release to save
  #|               # tap:  tap to start, tap again to save
  #|model = "Qwen/Qwen3-ASR-1.7B"
  #|
  #|[stacks]
  #|1 = "Reading notes"
  #|2 = "Ideas"
  #|3 = "Questions"
  #|4 = "Scratch"
  #|
  #|[export]
  #|preamble = ""  # Optional text prepended when exporting stacks.
  #|               # Multi-line strings can be written using \"\"\"
  #|               # Line 1
  #|               # Line 2
  #|               # \"\"\"
  #|
  #|[card]
  #|lines     = 4      # lines of text the note card shows
  #|font_size = 14
  #|opacity   = 0.86   # 0.3 to 1
  #|width     = 460
  #|
  #|

pub fn trimmed(s : String) -> String {
  let chars = s.to_array()
  let mut start = 0
  while start < chars.length() && (chars[start] == ' ' || chars[start] == '\t' || chars[start] == '\r' || chars[start] == '\n') {
    start = start + 1
  }
  let mut end = chars.length()
  while end > start && (chars[end - 1] == ' ' || chars[end - 1] == '\t' || chars[end - 1] == '\r' || chars[end - 1] == '\n') {
    end = end - 1
  }
  if start >= end {
    ""
  } else {
    String::from_array(chars[start:end])
  }
}

pub fn parse_shortcut(text : String) -> Shortcut? {
  let lower = text.to_lower()
  let parts = lower.split("+")
  let cleaned : Array[String] = []
  for p in parts {
    cleaned.push(p.to_owned())
  }
  if cleaned.length() == 0 {
    return None
  }
  let last = cleaned[cleaned.length() - 1]
  let mut k_idx = -1
  for i in 0..<key_names.length() {
    if key_names[i] == last {
      k_idx = i
      break
    }
  }
  if k_idx < 0 {
    return None
  }
  let mut mods = 0
  for i in 0..<(cleaned.length() - 1) {
    let part = cleaned[i]
    if part == "cmd" || part == "command" || part == "⌘" {
      mods = mods | mod_cmd
    } else if part == "opt" || part == "option" || part == "alt" || part == "⌥" {
      mods = mods | mod_opt
    } else if part == "ctrl" || part == "control" || part == "⌃" {
      mods = mods | mod_ctrl
    } else if part == "shift" || part == "⇧" {
      mods = mods | mod_shift
    } else {
      return None
    }
  }
  if (mods & (mod_cmd | mod_opt | mod_ctrl)) == 0 {
    return None
  }
  Some({ code: key_codes[k_idx], mods })
}

pub fn shortcut_label(s : Shortcut) -> String {
  let mut out = ""
  if (s.mods & mod_ctrl) != 0 {
    out = out + "⌃"
  }
  if (s.mods & mod_opt) != 0 {
    out = out + "⌥"
  }
  if (s.mods & mod_shift) != 0 {
    out = out + "⇧"
  }
  if (s.mods & mod_cmd) != 0 {
    out = out + "⌘"
  }
  let mut k_idx = -1
  for i in 0..<key_codes.length() {
    if key_codes[i] == s.code {
      k_idx = i
      break
    }
  }
  if k_idx < 0 {
    out + "?"
  } else {
    out + key_labels[k_idx]
  }
}

fn clamp(x : Double, min_val : Double, max_val : Double) -> Double {
  if x < min_val {
    min_val
  } else if x > max_val {
    max_val
  } else {
    x
  }
}

fn strip_comment(line : String) -> String {
  let chars = line.to_array()
  let mut quoted = false
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c == '"' {
      // Check if escaped
      let mut backslashes = 0
      let mut j = i - 1
      while j >= 0 && chars[j] == '\\' {
        backslashes = backslashes + 1
        j = j - 1
      }
      if (backslashes % 2) == 0 {
        quoted = !quoted
      }
    }
    if c == '#' && !quoted {
      return String::from_array(chars[0:i])
    }
    i = i + 1
  }
  line
}

pub fn parse_config(text : String) -> Config {
  let c = Config::default()
  let lines_array = text.split("\n")
  let mut section = ""
  let mut line_number = 0
  
  // Multi-line string accumulation
  let mut multi_key = ""
  let mut multi_lines : Array[String] = []
  let mut in_multiline = false

  let mut i = 0
  for raw in lines_array {
    let raw = raw.to_owned()
    line_number = line_number + 1

    if in_multiline {
      // Check if line contains closing """
      // We look for """
      let trimmed_raw = trimmed(raw)
      if trimmed_raw.has_suffix("\"\"\"") || trimmed_raw == "\"\"\"" {
        // End of multi-line
        // Strip trailing """
        let content_line = if trimmed_raw == "\"\"\"" {
          ""
        } else {
          // remove trailing """
          let without_quotes = trimmed_raw.clamped_view(end=trimmed_raw.length() - 3).to_owned()
          without_quotes
        }
        if content_line.length() > 0 {
          multi_lines.push(content_line)
        }
        in_multiline = false
        let joined = multi_lines.join("\n")
        if multi_key == "preamble" {
          c.preamble = joined
        }
        multi_lines = []
        multi_key = ""
      } else {
        multi_lines.push(raw)
      }
      i = i + 1
      continue
    }

    let uncommented = strip_comment(raw)
    let line = trimmed(uncommented)
    if line.is_empty() {
      i = i + 1
      continue
    }

    if line.has_prefix("[") && line.has_suffix("]") {
      let sec_content = trimmed(line.clamped_view(start=1, end=line.length() - 1).to_owned())
      section = sec_content
      if section != "keys" && section != "stacks" && section != "card" && section != "voice" && section != "export" {
        c.problems.push("line \{line_number}: unknown section [\{section}]")
      }
      i = i + 1
      continue
    }

    // Find '='
    let mut eq_idx = -1
    let line_chars = line.to_array()
    let mut quoted_eq = false

    let mut k = 0
    while k < line_chars.length() {
      let ch = line_chars[k]
      if ch == '"' {
        quoted_eq = !quoted_eq
      }
      if ch == '=' && !quoted_eq {
        eq_idx = k
        break
      }
      k = k + 1
    }

    if eq_idx < 0 {
      c.problems.push("line \{line_number}: expected key = value")
      i = i + 1
      continue
    }

    let key = trimmed(line.clamped_view(end=eq_idx).to_owned())
    let mut value = trimmed(line.clamped_view(start=eq_idx + 1).to_owned())

    // Check for multi-line start """
    if value.has_prefix("\"\"\"") {
      multi_key = key
      in_multiline = true
      let remainder = value.clamped_view(start=3).to_owned()
      // Per TOML spec, immediate newline after opening """ is stripped.
      // If remainder is non-empty after stripping leading spaces/newline, or if it has content:
      let rem_trimmed = trimmed(remainder)
      if rem_trimmed.has_suffix("\"\"\"") {
        // Single-line triple-quoted string
        let inner = rem_trimmed.clamped_view(end=rem_trimmed.length() - 3).to_owned()
        if key == "preamble" {
          c.preamble = inner
        }
        in_multiline = false
      } else {
        if remainder.has_prefix("\n") {
          let content = remainder.clamped_view(start=1).to_owned()
          if content.length() > 0 {
            multi_lines.push(content)
          }
        } else if remainder.length() > 0 {
          multi_lines.push(remainder)
        }
      }
      i = i + 1
      continue
    }

    // Handle single-line string unescaping ("..." or standard value)
    if value.length() >= 2 && value.has_prefix("\"") && value.has_suffix("\"") {
      let inner = value.clamped_view(start=1, end=value.length() - 1).to_owned()
      value = unescape_string(inner)
    }

    match section {
      "keys" => {
        let actions = Action::all()
        let mut found_action : Action? = None
        for a in actions {
          if a.name() == key {
            found_action = Some(a)
            break
          }
        }
        match found_action {
          None => c.problems.push("line \{line_number}: unknown shortcut '\{key}'")
          Some(a) => {
            let idx = a.index()
            if value.is_empty() || value == "none" {
              c.keys[idx] = None
            } else {
              match parse_shortcut(value) {
                Some(s) => c.keys[idx] = Some(s)
                None => c.problems.push("line \{line_number}: can't read shortcut \"\{value}\" (needs cmd, opt or ctrl plus a key)")
              }
            }
          }
        }
      }
      "stacks" => {
        // parse int from key
        match parse_int(key) {
          Some(n) => {
            if n >= 1 && n <= stack_count {
              let name_val = if value.is_empty() { "Stack \{n}" } else { value }
              c.names[n - 1] = name_val
            } else {
              c.problems.push("line \{line_number}: stacks are numbered 1 to \{stack_count}")
            }
          }
          None => c.problems.push("line \{line_number}: stacks are numbered 1 to \{stack_count}")
        }
      }
      "voice" => {
        if key == "mode" {
          if value == "hold" {
            c.voice = Hold
          } else if value == "tap" {
            c.voice = Tap
          } else {
            c.problems.push("line \{line_number}: voice mode is \"hold\" or \"tap\"")
          }
        } else if key == "model" {
          if !value.is_empty() {
            c.voice_model = value
          }
        } else {
          c.problems.push("line \{line_number}: unknown voice setting '\{key}'")
        }
      }
      "export" => {
        if key == "preamble" {
          c.preamble = value
        } else {
          c.problems.push("line \{line_number}: unknown export setting '\{key}'")
        }
      }
      "card" => {
        match parse_double(value) {
          Some(number) => {
            if key == "lines" {
              c.lines = clamp(number, 1.0, 12.0).to_int()
            } else if key == "font_size" {
              c.font_size = clamp(number, 9.0, 32.0)
            } else if key == "opacity" {
              c.opacity = clamp(number, 0.3, 1.0)
            } else if key == "width" {
              c.width = clamp(number, 280.0, 1200.0)
            } else {
              c.problems.push("line \{line_number}: unknown card setting '\{key}'")
            }
          }
          None => c.problems.push("line \{line_number}: \{key} needs a number")
        }
      }
      _ => {
        c.problems.push("line \{line_number}: '\{key}' is outside a section")
      }
    }

    i = i + 1
  }

  // Detect duplicate shortcut chords across keys (later action loses)
  let actions = Action::all()
  let mut a_idx = 0
  while a_idx < c.keys.length() {
    match c.keys[a_idx] {
      None => ()
      Some(s) => {
        let mut b_idx = 0
        while b_idx < a_idx {
          match c.keys[b_idx] {
            None => ()
            Some(s_prev) => {
              if s_prev == s {
                let later = actions[a_idx].name()
                let earlier = actions[b_idx].name()
                let label = shortcut_label(s)
                c.problems.push("\{later} and \{earlier} both use \{label}; \{later} is off")
                c.keys[a_idx] = None
                break
              }
            }
          }
          b_idx = b_idx + 1
        }
      }
    }
    a_idx = a_idx + 1
  }

  c
}

fn unescape_string(s : String) -> String {
  // Simple unescape for \n, \t, \", \\
  let chars = s.to_array()
  let buf : Array[Char] = []
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c == '\\' && i + 1 < chars.length() {
      let next = chars[i + 1]
      if next == 'n' {
        buf.push('\n')
        i = i + 2
      } else if next == 't' {
        buf.push('\t')
        i = i + 2
      } else if next == '"' {
        buf.push('"')
        i = i + 2
      } else if next == '\\' {
        buf.push('\\')
        i = i + 2
      } else {
        buf.push(c)
        i = i + 1
      }
    } else {
      buf.push(c)
      i = i + 1
    }
  }
  String::from_array(buf)
}

fn parse_int(s : String) -> Int? {
  // Simple integer parser
  let chars = s.to_array()
  if chars.length() == 0 {
    return None
  }
  let mut val = 0
  let mut start = 0
  let mut negative = false
  if chars[0] == '-' {
    negative = true
    start = 1
  } else if chars[0] == '+' {
    start = 1
  }
  if start >= chars.length() {
    return None
  }
  let mut i = start
  while i < chars.length() {
    let c = chars[i]
    if c < '0' || c > '9' {
      return None
    }
    val = val * 10 + (c.to_int() - '0'.to_int())
    i = i + 1
  }
  if negative {
    Some(-val)
  } else {
    Some(val)
  }
}

fn parse_double(s : String) -> Double? {
  // Simple double parser supporting optional decimal point
  let chars = s.to_array()
  if chars.length() == 0 {
    return None
  }
  let mut i = 0
  let mut negative = false
  if chars[0] == '-' {
    negative = true
    i = 1
  } else if chars[0] == '+' {
    i = 1
  }
  if i >= chars.length() {
    return None
  }
  let mut int_part : Double = 0.0
  while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' {
    int_part = int_part * 10.0 + (chars[i].to_int() - '0'.to_int()).to_double()
    i = i + 1
  }
  let mut frac_part : Double = 0.0
  let mut divisor : Double = 1.0
  if i < chars.length() && chars[i] == '.' {
    i = i + 1
    while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' {
      frac_part = frac_part * 10.0 + (chars[i].to_int() - '0'.to_int()).to_double()
      divisor = divisor * 10.0
      i = i + 1
    }
  }
  if i != chars.length() {
    return None
  }
  let mut res = int_part + (frac_part / divisor)
  if negative {
    res = -res
  }
  Some(res)
}

// ANSI virtual key codes (Carbon kVK_*), as parallel arrays.
pub let key_names : Array[String] = [
  "a", "s", "d", "f", "h", "g", "z", "x", "c", "v", "b", "q", "w", "e", "r", "y", "t",
  "1", "2", "3", "4", "6", "5", "=", "9", "7", "-", "8", "0", "]", "o", "u", "[", "i", "p",
  "return", "l", "j", "'", "k", ";", "\\", ",", "/", "n", "m", ".", "tab", "space", "`", "delete", "escape",
  "f1", "f2", "f3", "f4", "f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12",
  "left", "right", "down", "up",
]

pub let key_codes : Array[Int] = [
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17,
  18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35,
  36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 53,
  122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
  123, 124, 125, 126,
]

let key_labels : Array[String] = [
  "A", "S", "D", "F", "H", "G", "Z", "X", "C", "V", "B", "Q", "W", "E", "R", "Y", "T",
  "1", "2", "3", "4", "6", "5", "=", "9", "7", "-", "8", "0", "]", "O", "U", "[", "I", "P",
  "↩", "L", "J", "'", "K", ";", "\\", ",", "/", "N", "M", ".", "⇥", "Space", "`", "⌫", "⎋",
  "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12",
  "←", "→", "↓", "↑",
]
