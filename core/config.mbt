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
pub(all) struct Config {
  keys : FixedArray[Shortcut?]
  /// Modifier held alone to type speech into the focused
  /// app; `None` turns dictation off.
  dictate : ModifierKey?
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
pub using @hotkeys {type Key, type ModifierKey, type Mods, type Shortcut}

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
