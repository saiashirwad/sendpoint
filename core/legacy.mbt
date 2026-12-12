///|
/// Readers for the files Sendpoint kept before its database: `config.toml`
/// and `stack-1..4.json`. They are imported once and never written.

///|
#derive(Eq, Debug)
pub(all) struct ConfigWarning {
  line : Int32
  message : String
}

///|
fn parse_bool_value(raw : StringView) -> Bool? {
  match raw.trim() {
    "true" => Some(true)
    "false" => Some(false)
    _ => None
  }
}

///|
fn strip_inline_comment(line : StringView) -> String {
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

///|
/// Parse TOML configuration text, returning the resulting `Config` and any
/// non-fatal warnings encountered on malformed or unknown lines.
pub fn parse_config(text : StringView) -> (Config, Array[ConfigWarning]) {
  let mut cfg = Config::default()
  let replacements : Array[(String, String)] = []
  let actions = Action::all()
  let mut section = ""
  let warnings : Array[ConfigWarning] = []
  let mut line_no : Int32 = 0
  // Actions given a shortcut by a line of this file: only a clash with one
  // of these is worth a warning (a default holder is cleared silently).
  let from_file : Array[Action] = []

  for raw_line in text.split("\n") {
    line_no += 1
    let line = strip_inline_comment(raw_line)
    guard !line.is_empty() else { continue }
    let view = line[:]
    if view is ['[', .. inner, ']'] {
      section = inner.trim().to_owned()
      continue
    }
    guard split_assignment(view) is Some((k, v_raw)) else {
      warnings.push({ line: line_no, message: "missing '=' in \{line}", })
      continue
    }
    if (section, k)
      is (("browser", "enhanced_accessibility")
      | ("voice", "keep_mic_warm")
      | ("voice", "remove_fillers")) {
      match parse_bool_value(v_raw) {
        Some(b) =>
          match k {
            "enhanced_accessibility" =>
              cfg = { ..cfg, browser_enhanced_accessibility: b, }
            "keep_mic_warm" => cfg = { ..cfg, keep_mic_warm: b, }
            _ => cfg = { ..cfg, remove_fillers: b, }
          }
        None =>
          warnings.push({
            line: line_no,
            message: "expected boolean ('true' or 'false') for '\{k}'",
          })
      }
      continue
    }
    guard parse_quoted_value(v_raw) is Some(val) else {
      warnings.push({
        line: line_no,
        message: "expected quoted string for '\{k}'",
      })
      continue
    }

    match (section, k) {
      ("keys", name) if actions.search_by(a => a.name() == name) is Some(i) => {
        let action = actions[i]
        if trimmed(val).is_empty() {
          cfg = cfg.set(action, None)
        } else {
          try Shortcut::parse(val) catch {
            err =>
              warnings.push({
                line: line_no,
                message: "invalid shortcut '\{val}' for '\{k}': \{err}",
              })
          } noraise {
            sc => {
              if cfg.holder(sc) is Some(other) &&
                other != action &&
                from_file.contains(other) {
                warnings.push({
                  line: line_no,
                  message: "shortcut \{sc.format()} moved to '\{k}'; cleared on '\{other.name()}'",
                })
              }
              cfg = cfg.set(action, Some(sc))
              from_file.push(action)
            }
          }
        }
      }
      ("keys", "dictate") =>
        if trimmed(val).is_empty() {
          cfg = { ..cfg, dictate: None, }
        } else {
          match ModifierKey::parse(val) {
            Some(RightOption) => cfg = { ..cfg, dictate: Some(RightOption), }
            _ =>
              warnings.push({
                line: line_no,
                message: "unknown dictate key '\{val}' (use \"right_option\" or \"\")",
              })
          }
        }
      ("ui", "appearance") =>
        match Appearance::parse(trimmed(val)) {
          Some(a) => cfg = { ..cfg, appearance: a, }
          None =>
            warnings.push({
              line: line_no,
              message: "unknown appearance '\{val}' (use \"system\", \"light\" or \"dark\")",
            })
        }
      ("voice", "model") =>
        match VoiceModel::parse(trimmed(val)) {
          Some(m) => cfg = { ..cfg, voice_model: m, }
          None =>
            warnings.push({
              line: line_no,
              message: "unknown voice model '\{val}' (use \"\{VoiceModel::ParakeetEn.id()}\" or \"\{VoiceModel::Qwen3.id()}\")",
            })
        }
      ("replacements", from) =>
        if from.is_empty() {
          warnings.push({ line: line_no, message: "empty replacement phrase", })
        } else {
          replacements.push((from, val))
        }
      _ =>
        warnings.push({
          line: line_no,
          message: "unknown key '\{k}' in section '\{section}'",
        })
    }
  }

  ({ ..cfg, replacements: FixedArray::from_array(replacements[:]), }, warnings)
}

///|
let storage_version : Double = 1.0

///|
fn parse_anchor_json(json : Json) -> Anchor? {
  match json {
    String("free") => Some(Free)
    Object(obj) =>
      match (obj.get("passage"), obj.get("element")) {
        (Some(String(q)), None) => Some(Anchor::passage(q))
        (None, Some(el)) =>
          match parse_element_json(el) {
            Some(el) => Some(Element(el))
            None => None
          }
        _ => None
      }
    _ => None
  }
}

///|
fn parse_note_json(json : Json) -> Note? {
  guard json is Object(obj) &&
    obj.get("anchor") is Some(aj) &&
    parse_anchor_json(aj) is Some(anchor) &&
    obj.get("body") is Some(String(body)) else {
    return None
  }
  Some(Note::new(anchor~, body~))
}

///|
/// Read a queue's notes back from its JSON document. `Err` carries a warning
/// for a file that is not valid JSON, has another `version`, or holds a
/// malformed note; the caller starts the queue empty. A `Free` note with no
/// body cannot exist and is dropped.
pub fn parse_stack_json(text : String) -> Result[Array[Note], String] {
  let json = @json.parse(text) catch {
    err => return Err("not valid JSON: \{err}")
  }
  guard json is Object(doc) else { return Err("expected a JSON object") }
  guard doc.get("version") is Some(Number(v, ..)) && v == storage_version else {
    return Err("unknown stack version")
  }
  guard doc.get("notes") is Some(Array(items)) else {
    return Err("missing notes")
  }
  let notes : Array[Note] = []
  for i in 0..<items.length() {
    guard parse_note_json(items[i]) is Some(note) else {
      return Err("malformed note \{i + 1}")
    }
    if note.anchor is Free && note.body.is_empty() {
      continue
    }
    notes.push(note)
  }
  Ok(notes)
}
