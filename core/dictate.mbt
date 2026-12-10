///|
/// The talk key: a bare modifier pressed on its own, read from raw
/// `flagsChanged` events (Carbon hotkeys cannot bind a modifier alone).

///|
#derive(Eq, Debug)
pub(all) enum DictateKey {
  RightOption
}

///|
/// Name in `config.toml` (`[keys] dictate = "right_option"`).
pub fn DictateKey::name(self : DictateKey) -> String {
  match self {
    RightOption => "right_option"
  }
}

///|
pub fn DictateKey::label(self : DictateKey) -> String {
  match self {
    RightOption => "Right ⌥"
  }
}

///|
pub fn DictateKey::parse(text : StringView) -> DictateKey? {
  match text.trim().to_owned().to_lower() {
    "right_option" => Some(RightOption)
    _ => None
  }
}

///|
/// What the talk key's next tap does with a note session (a tapped take that
/// collects notes): `[keys] dictate_tap`.
#derive(Eq, Debug)
pub(all) enum DictateTap {
  /// Save the session's notes, then paste the whole queue into the focused
  /// field (`"paste"`).
  TapPastes
  /// Save the session's notes to the queue; Paste sends them later (`"keep"`).
  TapKeeps
}

///|
pub fn DictateTap::name(self : DictateTap) -> String {
  match self {
    TapPastes => "paste"
    TapKeeps => "keep"
  }
}

///|
pub fn DictateTap::parse(text : StringView) -> DictateTap? {
  match text.trim().to_owned().to_lower() {
    "paste" => Some(TapPastes)
    "keep" => Some(TapKeeps)
    _ => None
  }
}

///|
/// Virtual key code of the modifier (`kVK_RightOption`).
fn DictateKey::key_code(self : DictateKey) -> Int32 {
  match self {
    RightOption => 61
  }
}

///|
/// Device-dependent modifier bit that is set while this exact key is down
/// (`NX_DEVICERALTKEYMASK`), so left and right keys stay apart.
fn DictateKey::device_bit(self : DictateKey) -> Int64 {
  match self {
    RightOption => 0x40L
  }
}

///|
/// Modifiers that make a press a chord rather than dictation: shift, control,
/// command (device-independent bits) and left option (device bit).
let chord_bits : Int64 = (1L << 17) | (1L << 18) | (1L << 20) | 0x20L

///|
/// A keyboard event seen by the dictate key watcher.
#derive(Eq, Debug)
pub(all) enum DictateInput {
  /// A modifier went down or up; `flags` are the raw `NSEvent.modifierFlags`
  /// bits, device-dependent ones included.
  FlagsChanged(key_code~ : Int32, flags~ : Int64)
  /// Any ordinary key went down.
  KeyDown
}

///|
#derive(Eq, Debug)
pub(all) enum DictateSignal {
  /// The key went down on its own: start a take, or stop a latched one.
  Press
  /// The key came up after a clean press.
  Release
  /// Another key or modifier joined the press: it was a shortcut, so drop the take.
  Abort
}

///|
/// Whether the dictate key is down, and whether this press already turned out
/// to be part of a shortcut (then its release says nothing).
#derive(Eq, Debug)
pub(all) struct DictateKeyState {
  held : Bool
  spoiled : Bool
}

///|
pub fn DictateKeyState::idle() -> DictateKeyState {
  { held: false, spoiled: false, }
}

///|
/// Advance the watcher by one keyboard event.
pub fn DictateKeyState::step(
  self : DictateKeyState,
  key : DictateKey,
  input : DictateInput,
) -> (DictateKeyState, DictateSignal?) {
  match input {
    FlagsChanged(key_code~, flags~) => {
      let down = (flags & key.device_bit()) != 0L
      let chord = (flags & chord_bits) != 0L
      if !self.held {
        guard down && key_code == key.key_code() else { return (self, None) }
        if chord {
          ({ held: true, spoiled: true, }, None)
        } else {
          ({ held: true, spoiled: false, }, Some(Press))
        }
      } else if !down {
        (
          DictateKeyState::idle(),
          if self.spoiled {
            None
          } else {
            Some(Release)
          },
        )
      } else if chord && !self.spoiled {
        ({ ..self, spoiled: true, }, Some(Abort))
      } else {
        (self, None)
      }
    }
    KeyDown =>
      if self.held && !self.spoiled {
        ({ ..self, spoiled: true, }, Some(Abort))
      } else {
        (self, None)
      }
  }
}
