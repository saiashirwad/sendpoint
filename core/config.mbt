/// Sendpoint v2 configuration: 3 global shortcuts, 4 stack names, and voice model.

pub let stack_count : Int = 4

#derive(Eq, Debug)
pub(all) enum Action {
  Note
  Speak
  Paste
}

pub fn Action::all() -> Array[Action] {
  [Note, Speak, Paste]
}

pub fn Action::index(self : Action) -> Int {
  match self {
    Note => 0
    Speak => 1
    Paste => 2
  }
}

pub fn Action::name(self : Action) -> String {
  match self {
    Note => "note"
    Speak => "speak"
    Paste => "paste"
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
pub(all) struct Config {
  keys : FixedArray[Shortcut?]
  names : FixedArray[String]
  voice_model : String
  lines : Int
  font_size : Double
  opacity : Double
  width : Double
}

pub fn Config::default() -> Config {
  {
    keys: FixedArray::from_array([
      Some({ code: 45, mods: mod_ctrl | mod_cmd }), // note   ⌃⌘N
      Some({ code: 14, mods: mod_cmd }),            // speak  ⌘E
      Some({ code: 9, mods: mod_ctrl | mod_cmd }),  // paste  ⌃⌘V
    ]),
    names: FixedArray::from_array(["Reading notes", "Ideas", "Questions", "Scratch"]),
    voice_model: "Qwen/Qwen3-ASR-1.7B",
    lines: 4,
    font_size: 14.0,
    opacity: 0.86,
    width: 460.0,
  }
}

pub fn Config::with_name(self : Config, index : Int, name : String) -> Config {
  let names = self.names.copy()
  if index >= 0 && index < names.length() {
    names[index] = name
  }
  { ..self, names }
}

pub fn Config::with_key(self : Config, index : Int, key : Shortcut?) -> Config {
  let keys = self.keys.copy()
  if index >= 0 && index < keys.length() {
    keys[index] = key
  }
  { ..self, keys }
}

pub fn trimmed(s : String) -> String {
  s.trim().to_owned()
}

pub fn parse_shortcut(text : String) -> Shortcut? {
  let lower = trimmed(text).to_lower()
  if lower.is_empty() {
    return None
  }
  let cleaned : Array[String] = []
  for p in lower.split("+") {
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
  let buf = StringBuilder()
  if (s.mods & mod_ctrl) != 0 {
    buf.write_string("⌃")
  }
  if (s.mods & mod_opt) != 0 {
    buf.write_string("⌥")
  }
  if (s.mods & mod_shift) != 0 {
    buf.write_string("⇧")
  }
  if (s.mods & mod_cmd) != 0 {
    buf.write_string("⌘")
  }
  for i in 0..<key_codes.length() {
    if key_codes[i] == s.code {
      buf.write_string(key_labels[i])
      break
    }
  }
  buf.to_string()
}

pub fn shortcut_toml(s : Shortcut) -> String {
  let parts : Array[String] = []
  if (s.mods & mod_ctrl) != 0 {
    parts.push("ctrl")
  }
  if (s.mods & mod_opt) != 0 {
    parts.push("opt")
  }
  if (s.mods & mod_shift) != 0 {
    parts.push("shift")
  }
  if (s.mods & mod_cmd) != 0 {
    parts.push("cmd")
  }
  for i in 0..<key_codes.length() {
    if key_codes[i] == s.code {
      parts.push(key_names[i])
      break
    }
  }
  parts.join("+")
}

fn escape_toml_string(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    if ch == '\\' {
      buf.write_string("\\\\")
    } else if ch == '"' {
      buf.write_string("\\\"")
    } else if ch == '\n' {
      buf.write_string("\\n")
    } else if ch == '\t' {
      buf.write_string("\\t")
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

pub fn format_config(cfg : Config) -> String {
  let buf = StringBuilder()
  buf.write_string("[keys]\n")
  let actions = Action::all()
  for i = 0; i < actions.length(); i = i + 1 {
    let val = match cfg.keys[i] {
      Some(sc) => shortcut_toml(sc)
      None => ""
    }
    buf.write_string(actions[i].name() + " = \"" + val + "\"\n")
  }
  buf.write_string("\n[voice]\n")
  buf.write_string("model = \"" + escape_toml_string(cfg.voice_model) + "\"\n")
  buf.write_string("\n[stacks]\n")
  for i = 0; i < cfg.names.length(); i = i + 1 {
    buf.write_string(
      (i + 1).to_string() + " = \"" + escape_toml_string(cfg.names[i]) + "\"\n",
    )
  }
  buf.to_string()
}

fn parse_quoted_value(raw : String) -> String? {
  let s = trimmed(raw)
  if s.length() >= 2 && s.has_prefix("\"") && s.has_suffix("\"") {
    let inner = s.clamped_view(start=1, end=s.length() - 1).to_owned()
    Some(unescape_string(inner))
  } else {
    None
  }
}

fn strip_inline_comment(line : String) -> String {
  let mut in_quotes = false
  let mut escaped = false
  let buf = StringBuilder()
  for ch in line {
    if escaped {
      buf.write_char(ch)
      escaped = false
    } else if ch == '\\' && in_quotes {
      buf.write_char(ch)
      escaped = true
    } else if ch == '"' {
      in_quotes = !in_quotes
      buf.write_char(ch)
    } else if ch == '#' && !in_quotes {
      break
    } else {
      buf.write_char(ch)
    }
  }
  trimmed(buf.to_string())
}

pub fn parse_config(text : String) -> Config {
  let def = Config::default()
  let keys = def.keys.copy()
  let names = def.names.copy()
  let mut voice_model = def.voice_model
  let mut section = ""

  for raw_line in text.split("\n") {
    let line = strip_inline_comment(raw_line.to_owned())
    if line.is_empty() {
      continue
    }
    if line.has_prefix("[") && line.has_suffix("]") {
      section = trimmed(line.clamped_view(start=1, end=line.length() - 1).to_owned())
      continue
    }
    let eq_idx = match line.find("=") {
      Some(i) => i
      None => continue
    }
    let k = trimmed(line.clamped_view(start=0, end=eq_idx).to_owned())
    let v_raw = trimmed(line.clamped_view(start=eq_idx + 1, end=line.length()).to_owned())
    let val = match parse_quoted_value(v_raw) {
      Some(s) => s
      None => continue
    }

    if section == "keys" {
      let idx = match k {
        "note" => 0
        "speak" => 1
        "paste" => 2
        _ => -1
      }
      if idx >= 0 {
        if trimmed(val).is_empty() {
          keys[idx] = None
        } else {
          match parse_shortcut(val) {
            Some(sc) => keys[idx] = Some(sc)
            None => ()
          }
        }
      }
    } else if section == "voice" && k == "model" {
      let m = trimmed(val)
      if !m.is_empty() {
        voice_model = m
      }
    } else if section == "stacks" {
      let idx = match k {
        "1" => 0
        "2" => 1
        "3" => 2
        "4" => 3
        _ => -1
      }
      if idx >= 0 {
        let cleaned = trimmed(val)
        if !cleaned.is_empty() {
          names[idx] = cleaned
        }
      }
    }
  }

  // Deduplicate shortcuts: keep earlier action if duplicate.
  for i = 0; i < keys.length(); i = i + 1 {
    match keys[i] {
      Some(sc) =>
        for j = i + 1; j < keys.length(); j = j + 1 {
          if keys[j] == Some(sc) {
            keys[j] = None
          }
        }
      None => ()
    }
  }

  { ..def, keys, names, voice_model }
}

fn unescape_string(s : String) -> String {
  let buf = StringBuilder()
  let mut escaped = false
  for ch in s {
    if escaped {
      if ch == 'n' {
        buf.write_char('\n')
      } else if ch == 't' {
        buf.write_char('\t')
      } else if ch == '"' {
        buf.write_char('"')
      } else if ch == '\\' {
        buf.write_char('\\')
      } else {
        buf.write_char('\\')
        buf.write_char(ch)
      }
      escaped = false
    } else if ch == '\\' {
      escaped = true
    } else {
      buf.write_char(ch)
    }
  }
  if escaped {
    buf.write_char('\\')
  }
  buf.to_string()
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
