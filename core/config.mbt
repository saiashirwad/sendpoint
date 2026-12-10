///|
/// Sendpoint configuration: global shortcuts, dictation key and voice model.

///|
pub let stack_count : Int32 = 4

///|
#derive(Eq, Debug)
pub(all) enum Action {
  Note
  Speak
  Paste
  Clear
  /// Typed note about the element under the pointer.
  PointNote
  /// Spoken note about the element under the pointer.
  PointSpeak
}

///|
/// The one table of global shortcuts: each action, its `[keys]` name and its
/// default. Parsing, formatting, defaults and display all read it; an
/// action's position here is its index in `Config::keys`.
let bindings : Array[(Action, String, Shortcut?)] = [
  (Note, "note", Some({ code: 45, mods: Mods::ctrl() | Mods::cmd(), })), // ⌃⌘N
  (Speak, "speak", None), // unbound by default: the talk key speaks notes
  (Paste, "paste", Some({ code: 9, mods: Mods::ctrl() | Mods::cmd(), })), // ⌃⌘V
  (Clear, "clear", None), // unbound by default
  (
    PointNote,
    "point_note",
    Some({ code: 45, mods: Mods::ctrl() | Mods::cmd() | Mods::opt(), }),
  ), // ⌥⌃⌘N
  (PointSpeak, "point_speak", Some({ code: 50, mods: Mods::cmd(), })), // ⌘`
]

///|
pub fn Action::all() -> Array[Action] {
  bindings.map(b => b.0)
}

///|
/// Position of the action in `Config::keys`.
pub fn Action::index(self : Action) -> Int32 {
  for i in 0..<bindings.length() {
    if bindings[i].0 == self {
      return i
    }
  }
  abort("action missing from the bindings table")
}

///|
pub fn Action::from_index(index : Int32) -> Action? {
  if index >= 0 && index < bindings.length() {
    Some(bindings[index].0)
  } else {
    None
  }
}

///|
/// The `[keys]` name in the config file.
pub fn Action::name(self : Action) -> String {
  bindings[self.index()].1
}

///|
#derive(Eq, Debug)
pub suberror ConfigError {
  EmptyShortcut
  UnknownKey(String)
  UnknownModifier(String)
  MissingPrimaryModifier
}

///|
pub impl Show for ConfigError with fn output(self, logger) {
  match self {
    EmptyShortcut => logger.write_string("empty shortcut")
    UnknownKey(k) => logger.write_string("unknown key '\{k}'")
    UnknownModifier(m) => logger.write_string("unknown modifier '\{m}'")
    MissingPrimaryModifier =>
      logger.write_string("shortcut requires cmd, opt, or ctrl")
  }
}

///|
#derive(Eq, Debug)
pub(all) struct ConfigWarning {
  line : Int32
  message : String
}

///|
#derive(Eq, Debug)
pub(all) struct Shortcut {
  code : Int32
  mods : Mods
}

///|
#derive(Eq, Debug)
pub(all) struct Config {
  keys : FixedArray[Shortcut?]
  /// `[keys] dictate`: the talk key, a modifier pressed on its own (hold to
  /// paste into the focused app, tap to collect notes); `None` turns it off.
  dictate : DictateKey?
  /// `[keys] dictate_tap`: whether the tap that ends a note session pastes.
  dictate_tap : DictateTap
  voice_model : VoiceModel
  /// Enable `AXEnhancedUserInterface` on Chromium-family browsers when exact
  /// selection bounds are unavailable, so notes can upgrade from approximate
  /// element-frame placement to exact selection bounds.
  browser_enhanced_accessibility : Bool
  /// Keep the microphone open between takes (once voice is ready) so each
  /// take starts with the audio from just before the key went down.
  keep_mic_warm : Bool
  /// Drop English hesitations ("um", "uh", ...) from voice transcripts.
  remove_fillers : Bool
  /// `[replacements]`: `from` → `to`, applied to voice transcripts as whole
  /// words ignoring case, in file order.
  replacements : FixedArray[(String, String)]
  /// `[ui] appearance`: follow the system's light or dark mode, or keep one.
  appearance : Appearance
}

///|
/// The speech model that transcribes voice notes.
#derive(Eq, Debug)
pub(all) enum VoiceModel {
  /// Parakeet: English only.
  ParakeetEn
  /// Qwen3-ASR: many languages.
  Qwen3
}

///|
/// The id the native speech engine and the config file use.
pub fn VoiceModel::id(self : VoiceModel) -> String {
  match self {
    ParakeetEn => "parakeet-unified-en-0.6b-int8"
    Qwen3 => "qwen3-asr-0.6b-int8"
  }
}

///|
pub fn VoiceModel::parse(s : String) -> VoiceModel? {
  match s {
    "parakeet-unified-en-0.6b-int8" => Some(ParakeetEn)
    "qwen3-asr-0.6b-int8" => Some(Qwen3)
    _ => None
  }
}

///|
/// Light or dark: follow the system, or keep one regardless of it.
#derive(Eq, Debug)
pub(all) enum Appearance {
  System
  Light
  Dark
}

///|
pub fn Appearance::name(self : Appearance) -> String {
  match self {
    System => "system"
    Light => "light"
    Dark => "dark"
  }
}

///|
pub fn Appearance::parse(s : String) -> Appearance? {
  match s {
    "system" => Some(System)
    "light" => Some(Light)
    "dark" => Some(Dark)
    _ => None
  }
}

///|
pub fn Config::default() -> Config {
  {
    keys: FixedArray::from_array(bindings.map(b => b.2)),
    dictate: Some(RightOption),
    dictate_tap: TapPastes,
    voice_model: ParakeetEn,
    browser_enhanced_accessibility: true,
    keep_mic_warm: true,
    remove_fillers: true,
    replacements: [],
    appearance: System,
  }
}

///|
pub fn Config::with_browser_enhanced_accessibility(
  self : Config,
  enabled : Bool,
) -> Config {
  { ..self, browser_enhanced_accessibility: enabled, }
}

///|
pub fn Config::with_keep_mic_warm(self : Config, enabled : Bool) -> Config {
  { ..self, keep_mic_warm: enabled, }
}

///|
pub fn Config::with_remove_fillers(self : Config, enabled : Bool) -> Config {
  { ..self, remove_fillers: enabled, }
}

///|
pub fn Config::with_replacements(
  self : Config,
  replacements : FixedArray[(String, String)],
) -> Config {
  { ..self, replacements, }
}

///|
pub fn Config::with_voice_model(
  self : Config,
  voice_model : VoiceModel,
) -> Config {
  { ..self, voice_model, }
}

///|
pub fn Config::key(self : Config, action : Action) -> Shortcut? {
  self.keys[action.index()]
}

///|
/// The action bound to `shortcut`, if any.
pub fn Config::holder(self : Config, shortcut : Shortcut) -> Action? {
  for action in Action::all() {
    if self.key(action) == Some(shortcut) {
      return Some(action)
    }
  }
  None
}

///|
/// Bind `action` to `shortcut` (`None` unbinds it). The newest assignment
/// wins: any other action holding the same shortcut is cleared. This is the
/// single duplicate policy, used by the parser and by Settings.
pub fn Config::set(
  self : Config,
  action : Action,
  shortcut : Shortcut?,
) -> Config {
  let keys = self.keys.copy()
  if shortcut is Some(_) {
    for i in 0..<keys.length() {
      if keys[i] == shortcut {
        keys[i] = None
      }
    }
  }
  keys[action.index()] = shortcut
  { ..self, keys, }
}

///|
pub fn trimmed(s : String) -> String {
  s.trim().to_owned()
}

///|
/// Parse a shortcut string such as `"ctrl+cmd+n"` or `"⌘+⌥+return"`.
///
/// ```mbt check
/// test {
///   let sc = @core.Shortcut::parse("ctrl+cmd+n")
///   inspect(sc.label(), content="⌃⌘N")
/// }
/// ```
pub fn Shortcut::parse(text : StringView) -> Shortcut raise ConfigError {
  let lower = text.trim().to_owned().to_lower()
  guard !lower.is_empty() else { raise EmptyShortcut }
  let parts : Array[StringView] = lower.split("+").collect()
  guard parts.length() > 0 else { raise EmptyShortcut }
  let last = parts[parts.length() - 1]
  guard Key::from_name(last) is Some(key) else {
    raise UnknownKey(last.to_owned())
  }
  let mut mods = Mods::empty()
  for i in 0..<(parts.length() - 1) {
    let part = parts[i]
    match part {
      "cmd" | "command" | "⌘" => mods = mods | Mods::cmd()
      "opt" | "option" | "alt" | "⌥" => mods = mods | Mods::opt()
      "ctrl" | "control" | "⌃" => mods = mods | Mods::ctrl()
      "shift" | "⇧" => mods = mods | Mods::shift()
      _ => raise UnknownModifier(part.to_owned())
    }
  }
  guard mods.has_primary() else { raise MissingPrimaryModifier }
  { code: key.code, mods, }
}

///|
/// Format a shortcut using macOS glyph symbols (e.g. `"⌃⌘N"`).
pub fn Shortcut::label(self : Shortcut) -> String {
  let buf = StringBuilder()
  if self.mods.contains(Mods::ctrl()) {
    buf.write_string("⌃")
  }
  if self.mods.contains(Mods::opt()) {
    buf.write_string("⌥")
  }
  if self.mods.contains(Mods::shift()) {
    buf.write_string("⇧")
  }
  if self.mods.contains(Mods::cmd()) {
    buf.write_string("⌘")
  }
  if Key::from_code(self.code) is Some(key) {
    buf.write_string(key.label)
  }
  buf.to_string()
}

///|
/// Format a shortcut in canonical TOML syntax (e.g. `"ctrl+cmd+n"`).
pub fn Shortcut::to_toml(self : Shortcut) -> String {
  let parts : Array[String] = []
  if self.mods.contains(Mods::ctrl()) {
    parts.push("ctrl")
  }
  if self.mods.contains(Mods::opt()) {
    parts.push("opt")
  }
  if self.mods.contains(Mods::shift()) {
    parts.push("shift")
  }
  if self.mods.contains(Mods::cmd()) {
    parts.push("cmd")
  }
  if Key::from_code(self.code) is Some(key) {
    parts.push(key.name)
  }
  parts.join("+")
}

///|
fn escape_toml_string(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    match ch {
      '\\' => buf.write_string("\\\\")
      '"' => buf.write_string("\\\"")
      '\n' => buf.write_string("\\n")
      '\t' => buf.write_string("\\t")
      _ => buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
/// Serialize a `Config` into canonical TOML.
pub fn format_config(cfg : Config) -> String {
  let buf = StringBuilder()
  buf.write_string("[keys]\n")
  for action in Action::all() {
    let val = match cfg.key(action) {
      Some(sc) => sc.to_toml()
      None => ""
    }
    buf.write_string("\{action.name()} = \"\{val}\"\n")
  }
  let dictate = match cfg.dictate {
    Some(key) => key.name()
    None => ""
  }
  buf.write_string("dictate = \"\{dictate}\"\n")
  buf.write_string("dictate_tap = \"\{cfg.dictate_tap.name()}\"\n")
  buf.write_string("\n[voice]\n")
  buf.write_string("model = \"\{cfg.voice_model.id()}\"\n")
  buf.write_string("keep_mic_warm = \{cfg.keep_mic_warm}\n")
  buf.write_string("remove_fillers = \{cfg.remove_fillers}\n")
  buf.write_string("\n[ui]\n")
  buf.write_string("appearance = \"\{cfg.appearance.name()}\"\n")
  buf.write_string("\n[browser]\n")
  buf.write_string(
    "enhanced_accessibility = \{cfg.browser_enhanced_accessibility}\n",
  )
  if !cfg.replacements.is_empty() {
    buf.write_string("\n[replacements]\n")
    for r in cfg.replacements {
      buf.write_string(
        "\"\{escape_toml_string(r.0)}\" = \"\{escape_toml_string(r.1)}\"\n",
      )
    }
  }
  buf.to_string()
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
fn parse_quoted_value(raw : StringView) -> String? {
  let s = raw.trim()
  guard s is ['"', .. inner, '"'] else { return None }
  Some(unescape_string(inner))
}

///|
/// Split `key = value`; a quoted key may hold `=` and escapes.
fn split_assignment(line : StringView) -> (String, StringView)? {
  if line is ['"', .. rest] {
    let mut escaped = false
    for i, ch in rest {
      if escaped {
        escaped = false
      } else if ch == '\\' {
        escaped = true
      } else if ch == '"' {
        let after = rest.clamped_view(start=i + 1).trim_start()
        guard after is ['=', .. value] else { return None }
        return Some((unescape_string(rest.clamped_view(end=i)), value.trim()))
      }
    }
    return None
  }
  guard line.find("=") is Some(eq_idx) else { return None }
  Some(
    (
      line.clamped_view(start=0, end=eq_idx).trim().to_owned(),
      line.clamped_view(start=eq_idx + 1).trim(),
    ),
  )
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
                  message: "shortcut \{sc.to_toml()} moved to '\{k}'; cleared on '\{other.name()}'",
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
          match DictateKey::parse(val) {
            Some(key) => cfg = { ..cfg, dictate: Some(key), }
            None =>
              warnings.push({
                line: line_no,
                message: "unknown dictate key '\{val}' (use \"right_option\" or \"\")",
              })
          }
        }
      ("keys", "dictate_tap") =>
        match DictateTap::parse(val) {
          Some(tap) => cfg = { ..cfg, dictate_tap: tap, }
          None =>
            warnings.push({
              line: line_no,
              message: "unknown dictate_tap '\{val}' (use \"paste\" or \"keep\")",
            })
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
              message: "unknown voice model '\{val}' (use \"\{ParakeetEn.id()}\" or \"\{Qwen3.id()}\")",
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
fn unescape_string(s : StringView) -> String {
  let buf = StringBuilder()
  let mut escaped = false
  for ch in s {
    if escaped {
      match ch {
        'n' => buf.write_char('\n')
        't' => buf.write_char('\t')
        '"' => buf.write_char('"')
        '\\' => buf.write_char('\\')
        _ => {
          buf.write_char('\\')
          buf.write_char(ch)
        }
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
