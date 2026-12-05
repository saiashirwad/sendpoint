///|
/// ANSI virtual key definitions and modifier bitset for global shortcuts.

///|
#derive(Eq, Debug)
pub struct Key {
  name : String
  code : Int32
  label : String
}

///|
#derive(Eq, Debug)
pub struct Mods(Int32)

///|
pub fn Mods::empty() -> Mods {
  Mods(0)
}

///|
pub fn Mods::cmd() -> Mods {
  Mods(0x100)
}

///|
pub fn Mods::shift() -> Mods {
  Mods(0x200)
}

///|
pub fn Mods::opt() -> Mods {
  Mods(0x800)
}

///|
pub fn Mods::ctrl() -> Mods {
  Mods(0x1000)
}

///|
pub fn Mods::from_bits(bits : Int32) -> Mods {
  Mods(bits & (0x100 | 0x200 | 0x800 | 0x1000))
}

///|
pub fn Mods::bits(self : Mods) -> Int32 {
  self.0
}

///|
pub impl BitOr for Mods with fn lor(self, other) {
  Mods(self.0 | other.0)
}

///|
pub fn Mods::contains(self : Mods, flag : Mods) -> Bool {
  (self.0 & flag.0) != 0
}

///|
pub fn Mods::has_primary(self : Mods) -> Bool {
  (self.0 & (0x100 | 0x800 | 0x1000)) != 0
}

///|
let key_table : ReadOnlyArray[Key] = [
  { name: "a", code: 0, label: "A", },
  { name: "s", code: 1, label: "S", },
  { name: "d", code: 2, label: "D", },
  { name: "f", code: 3, label: "F", },
  { name: "h", code: 4, label: "H", },
  { name: "g", code: 5, label: "G", },
  { name: "z", code: 6, label: "Z", },
  { name: "x", code: 7, label: "X", },
  { name: "c", code: 8, label: "C", },
  { name: "v", code: 9, label: "V", },
  { name: "b", code: 11, label: "B", },
  { name: "q", code: 12, label: "Q", },
  { name: "w", code: 13, label: "W", },
  { name: "e", code: 14, label: "E", },
  { name: "r", code: 15, label: "R", },
  { name: "y", code: 16, label: "Y", },
  { name: "t", code: 17, label: "T", },
  { name: "1", code: 18, label: "1", },
  { name: "2", code: 19, label: "2", },
  { name: "3", code: 20, label: "3", },
  { name: "4", code: 21, label: "4", },
  { name: "6", code: 22, label: "6", },
  { name: "5", code: 23, label: "5", },
  { name: "=", code: 24, label: "=", },
  { name: "9", code: 25, label: "9", },
  { name: "7", code: 26, label: "7", },
  { name: "-", code: 27, label: "-", },
  { name: "8", code: 28, label: "8", },
  { name: "0", code: 29, label: "0", },
  { name: "]", code: 30, label: "]", },
  { name: "o", code: 31, label: "O", },
  { name: "u", code: 32, label: "U", },
  { name: "[", code: 33, label: "[", },
  { name: "i", code: 34, label: "I", },
  { name: "p", code: 35, label: "P", },
  { name: "return", code: 36, label: "↩", },
  { name: "l", code: 37, label: "L", },
  { name: "j", code: 38, label: "J", },
  { name: "'", code: 39, label: "'", },
  { name: "k", code: 40, label: "K", },
  { name: ";", code: 41, label: ";", },
  { name: "\\", code: 42, label: "\\", },
  { name: ",", code: 43, label: ",", },
  { name: "/", code: 44, label: "/", },
  { name: "n", code: 45, label: "N", },
  { name: "m", code: 46, label: "M", },
  { name: ".", code: 47, label: ".", },
  { name: "tab", code: 48, label: "⇥", },
  { name: "space", code: 49, label: "Space", },
  { name: "`", code: 50, label: "`", },
  { name: "delete", code: 51, label: "⌫", },
  { name: "escape", code: 53, label: "⎋", },
  { name: "f1", code: 122, label: "F1", },
  { name: "f2", code: 120, label: "F2", },
  { name: "f3", code: 99, label: "F3", },
  { name: "f4", code: 118, label: "F4", },
  { name: "f5", code: 96, label: "F5", },
  { name: "f6", code: 97, label: "F6", },
  { name: "f7", code: 98, label: "F7", },
  { name: "f8", code: 100, label: "F8", },
  { name: "f9", code: 101, label: "F9", },
  { name: "f10", code: 109, label: "F10", },
  { name: "f11", code: 103, label: "F11", },
  { name: "f12", code: 111, label: "F12", },
  { name: "left", code: 123, label: "←", },
  { name: "right", code: 124, label: "→", },
  { name: "down", code: 125, label: "↓", },
  { name: "up", code: 126, label: "↑", },
]

///|
/// Return the read-only table of supported virtual keys.
pub fn Key::all() -> ReadOnlyArray[Key] {
  key_table
}

///|
/// Look up a key by its lowercase config name (e.g. `"n"`, `"space"`).
pub fn Key::from_name(name : StringView) -> Key? {
  for key in key_table {
    if key.name[:] == name {
      return Some(key)
    }
  }
  None
}

///|
/// Look up a key by its macOS ANSI virtual keycode.
pub fn Key::from_code(code : Int32) -> Key? {
  for key in key_table {
    if key.code == code {
      return Some(key)
    }
  }
  None
}
