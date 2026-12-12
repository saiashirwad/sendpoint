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
/// The one table of global shortcuts: each action, its name in stored settings
/// and its default. Storage, defaults and display all read it; an
/// action's position here is its index in `Config::keys`.
let bindings : Array[(Action, String, Shortcut?)] = [
  (Note, "note", Some({ code: 45, mods: Mods::ctrl() | Mods::cmd(), })), // ⌃⌘N
  (Speak, "speak", Some({ code: 14, mods: Mods::cmd(), })), // ⌘E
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
/// The action's name in stored settings (`keys.<name>`).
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
pub(all) struct Shortcut {
  code : Int32
  mods : Mods
}

///|
#derive(Eq, Debug)
pub(all) struct Config {
  keys : FixedArray[Shortcut?]
  /// Modifier held alone to type speech into the focused
  /// app; `None` turns dictation off.
  dictate : DictateKey?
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
  /// `from` → `to`, applied to voice transcripts as whole
  /// words ignoring case, in order.
  replacements : FixedArray[(String, String)]
  /// Follow the system's light or dark mode, or keep one.
  appearance : Appearance
  /// Keep the text of every voice take, and what happened to each note, in
  /// the database's history tables. Off until the user turns it on.
  keep_history : Bool
}

///|
/// The on/off settings, in the order the menu bar lists them.
#derive(Eq, Debug)
pub(all) enum Toggle {
  KeepMicWarm
  RemoveFillers
  BrowserAccessibility
  KeepHistory
}

///|
/// Each on/off setting and its key in stored settings.
let toggles : Array[(Toggle, String)] = [
  (KeepMicWarm, "voice.keep_mic_warm"),
  (RemoveFillers, "voice.remove_fillers"),
  (BrowserAccessibility, "browser.enhanced_accessibility"),
  (KeepHistory, "history.keep"),
]

///|
pub fn Config::toggle(self : Config, toggle : Toggle) -> Bool {
  match toggle {
    KeepMicWarm => self.keep_mic_warm
    RemoveFillers => self.remove_fillers
    BrowserAccessibility => self.browser_enhanced_accessibility
    KeepHistory => self.keep_history
  }
}

///|
pub fn Config::with_toggle(self : Config, toggle : Toggle, on : Bool) -> Config {
  match toggle {
    KeepMicWarm => { ..self, keep_mic_warm: on, }
    RemoveFillers => { ..self, remove_fillers: on, }
    BrowserAccessibility => { ..self, browser_enhanced_accessibility: on, }
    KeepHistory => { ..self, keep_history: on, }
  }
}

///|
pub using @speech {type VoiceModel}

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
    voice_model: ParakeetEn,
    browser_enhanced_accessibility: true,
    keep_mic_warm: true,
    remove_fillers: true,
    replacements: [],
    appearance: System,
    keep_history: false,
  }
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
/// single duplicate policy, used when settings load and by Settings.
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
/// The text `Shortcut::parse` reads back, as settings store it (e.g.
/// `"ctrl+cmd+n"`).
pub fn Shortcut::to_text(self : Shortcut) -> String {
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
