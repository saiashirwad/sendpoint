///|
/// Ceramic palette (light and dark), materials and pure text-formatting
/// helpers. Every ink is defined once here; the host draws with the same
/// values.

///|
using @Colors {type Color}

///|
/// Sendpoint follows the system appearance. Light is Ceramic Light, where
/// everything is light (smoked glass turns to a pale frost). Dark is the same
/// set of materials cast dark: charcoal ceramic, smoked glass, bone type.
#derive(Eq, Debug)
pub(all) enum Theme {
  Light
  Dark
}

///|
/// Name passed to the host's custom views.
pub fn Theme::name(self : Theme) -> String {
  match self {
    Light => "light"
    Dark => "dark"
  }
}

///|
pub fn Theme::from_name(name : String) -> Theme {
  if name == "dark" {
    Dark
  } else {
    Light
  }
}

///|
/// The inks of one theme.
pub(all) struct Inks {
  /// All type on ceramic, the caret and the tally ticks: graphite in light,
  /// bone in dark.
  primary : Color
  secondary : Color
  /// Placeholders, quotes and quiet labels.
  tertiary : Color
  /// Type and level bars on acting glass (the open microphone, action
  /// pills).
  act : Color
  /// The shadow every material casts.
  shade : Color
  /// Hairline rules and grooves drawn in UI trees, at low alpha.
  rule : Color
}

///|
pub fn Theme::inks(self : Theme) -> Inks {
  match self {
    Light =>
      {
        primary: Color::from_rgb_hex(0x2C2C2E),
        secondary: Color::from_rgb_hex(0x5F5C56),
        tertiary: Color::from_rgb_hex(0x8C887F),
        act: Color::from_rgb_hex(0x2C2C2E),
        shade: Color::from_rgb_hex(0x3A2E1C),
        rule: Color::from_rgb_hex(0x3A2E1C),
      }
    Dark =>
      {
        primary: Color::from_rgb_hex(0xF2EFE9),
        secondary: Color::from_rgb_hex(0xBDB8AF),
        tertiary: Color::from_rgb_hex(0x8E8981),
        act: Color::from_rgb_hex(0xF7F4EE),
        shade: Color::from_rgb_hex(0x000000),
        rule: Color::from_rgb_hex(0xFFF6E8),
      }
  }
}

///|
/// The four materials, plus the small cast parts built from them. Ceramic
/// holds (note, slips, tally, settings, notice), smoked glass acts (the open
/// microphone, action pills), clear glass is the voice tab while it
/// transcribes or downloads, and the crimson sphere is the open microphone.
#derive(Eq, Debug)
pub(all) enum Material {
  /// Matte alabaster plate with a raised lip, engraved groove and warm shadow.
  Ceramic
  /// Dark warm translucent pill under a bright top sheen.
  Smoke
  /// Light frosted pill: smoked glass with nothing in it.
  Clear
  /// A raised ceramic key (shortcut keys, buttons, the note's ↩).
  Key
  /// A recessed ceramic well (an unset shortcut, the model track).
  Well
  /// The glossy crimson sphere: the open microphone, the chosen model.
  Sphere
}

///|
/// Name passed to the host's `glass` custom view.
pub fn Material::name(self : Material) -> String {
  match self {
    Ceramic => "ceramic"
    Smoke => "smoke"
    Clear => "clear"
    Key => "key"
    Well => "well"
    Sphere => "sphere"
  }
}

///|
pub fn Material::from_name(name : String) -> Material {
  match name {
    "smoke" => Smoke
    "clear" => Clear
    "key" => Key
    "well" => Well
    "sphere" => Sphere
    _ => Ceramic
  }
}

///|
/// The card's material for `world`: smoked glass while the fallback capsule
/// records, clear glass while it transcribes, ceramic for everything else.
pub fn card_material(world : @core.World) -> Material {
  match world.mode {
    Recording(_, ..) => Smoke
    Transcribing(_, ..) => Clear
    _ => Ceramic
  }
}

///|
/// Approximate advance of `text` at `size` in SF Pro, for sizing a key or
/// pill behind a label (a zstack takes no size from its layers).
fn text_px(text : String, size : Double) -> Double {
  let mut w = 0.0
  for ch in text {
    w += if ch == ' ' || ch == '.' || ch == ',' || ch == 'i' || ch == 'l' {
      0.3
    } else if ch.to_int() > 0x2000 {
      0.85
    } else if ch >= 'A' && ch <= 'Z' {
      0.66
    } else {
      0.55
    }
  }
  (w * size).ceil()
}

///|
/// The recording capsule (Recording / Transcribing): a 232x44 pill.
pub let capsule_width : Double = 232.0

///|
pub let capsule_height : Double = 44.0

///|
/// Transcript capsule (VoicePreview): wrap width and type size.
let preview_chars_per_line : Int32 = 50

///|
let preview_font_size : Double = 13.5

///|
/// Line advance of the transcript at `preview_font_size`.
let preview_line_px : Double = 20.0

///|
/// The transcript capsule shows at most this many lines (the rest is cut
/// with an ellipsis; the full note is in the slips).
let preview_max_lines : Int32 = 3

///|
/// Approximate advance of one character at `preview_font_size`.
let preview_char_px : Double = 7.3

///|
/// Widest transcript capsule.
let preview_max_width : Double = 420.0

///|
/// Size of the transcript capsule for `note`: as wide as its longest line
/// (at least the recording capsule's width), 44 tall for one line plus 20
/// per extra line (at most three). The host sizes the window from this; the
/// view wraps the same way.
pub fn preview_capsule_size(note : @core.Note) -> (Double, Double) {
  let lines = preview_lines(note)
  let mut longest : Int32 = 0
  for l in lines {
    longest = longest.max(l.length())
  }
  let w = (longest.to_double() * preview_char_px + 40.0)
    .max(capsule_width)
    .min(preview_max_width)
  let extra = (lines.length() - 1).max(0).to_double()
  let h = capsule_height + extra * preview_line_px
  (w, h)
}

///|
/// Capsule label for the quote a note is about: "“ N lines" for a
/// multi-line quote, "“ N words" for a single line, "New note" when empty.
pub fn capsule_label(quote : String) -> String {
  let mut lines : Int32 = 0
  let mut words : Int32 = 0
  for line in quote.split("\n") {
    if line.trim().is_empty() {
      continue
    }
    lines += 1
    for part in line.split(" ") {
      if !part.trim().is_empty() {
        words += 1
      }
    }
  }
  if lines == 0 {
    "New note"
  } else if lines > 1 {
    "\u{201C} \{lines} lines"
  } else if words == 1 {
    "\u{201C} 1 word"
  } else {
    "\u{201C} \{words} words"
  }
}

///|
let enter_ms : Double = 180.0

///|
let enter_rise_px : Double = 6.0

///|
let hint_fade_ms : Double = 150.0

///|
/// A rule between settings rows: the theme's rule ink at 14%.
fn hairline_class(k : Inks) -> String {
  "bg-[\{k.rule.set_alpha(0x24).to_hex()}]"
}

///|
fn single_line_excerpt(s : String, max_chars : Int32) -> String {
  let buf = StringBuilder()
  let mut count : Int32 = 0
  let mut prev_space = false
  for ch in s {
    let is_ws = ch == '\n' || ch == '\r' || ch == '\t' || ch == ' '
    if is_ws {
      if count > 0 && !prev_space {
        buf.write_char(' ')
        count += 1
        prev_space = true
      }
    } else {
      buf.write_char(ch)
      count += 1
      prev_space = false
    }
    if count >= max_chars {
      buf.write_char('…')
      break
    }
  }
  buf.to_string().trim().to_owned()
}

///|
/// Word-wrap `s` into at most `max_lines` lines of `max_chars` characters,
/// appending `…` to the final line when truncated.
fn wrap_excerpt_lines(
  s : String,
  max_chars : Int32,
  max_lines : Int32,
) -> Array[String] {
  let clean = single_line_excerpt(s, max_chars * (max_lines + 1))
  guard !clean.is_empty() else { return [] }
  let words : Array[String] = []
  for part in clean.split(" ") {
    let w = part.trim().to_owned()
    if !w.is_empty() {
      words.push(w)
    }
  }
  let lines : Array[String] = []
  let mut cur = ""
  let mut truncated = false
  for i in 0..<words.length() {
    let w = words[i]
    let next = if cur.is_empty() { w } else { "\{cur} \{w}" }
    if next.length() <= max_chars {
      cur = next
    } else if lines.length() + 1 < max_lines {
      if !cur.is_empty() {
        lines.push(cur)
        cur = w
      } else {
        lines.push(w.clamped_view(start=0, end=max_chars).to_owned())
        cur = w.clamped_view(start=max_chars).to_owned()
      }
    } else {
      truncated = true
      break
    }
  }
  if !cur.is_empty() {
    if cur.length() > max_chars {
      cur = cur.clamped_view(start=0, end=max_chars - 1).to_owned()
      truncated = true
    }
    lines.push(cur)
  }
  if truncated && !lines.is_empty() {
    let last_idx = lines.length() - 1
    let mut last = lines[last_idx]
    if last.length() >= max_chars {
      last = last.clamped_view(start=0, end=max_chars - 1).trim().to_owned()
    }
    if !last.has_suffix("…") {
      last = "\{last}…"
    }
    lines[last_idx] = last
  }
  lines
}

///|
/// The keys of `sc`, one keycap each, in the order `Shortcut::label` writes
/// them (⌃ ⌥ ⇧ ⌘, then the key).
fn shortcut_keys(sc : @core.Shortcut) -> Array[String] {
  let keys : Array[String] = []
  for
    pair in [
      (@core.Mods::ctrl(), "⌃"),
      (@core.Mods::opt(), "⌥"),
      (@core.Mods::shift(), "⇧"),
      (@core.Mods::cmd(), "⌘"),
    ] {
    if sc.mods.contains(pair.0) {
      keys.push(pair.1)
    }
  }
  if @core.Key::from_code(sc.code) is Some(key) {
    keys.push(key.label)
  }
  keys
}
