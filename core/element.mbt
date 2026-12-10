///|
/// Element notes: a note anchored to the UI element under the pointer, found
/// through the macOS Accessibility hit-test. The native side hands over a raw
/// chain of `AxNode`s; this file turns it into an `ElementAnchor`, and writes
/// and reads it in the stack Markdown.

///|
/// One raw Accessibility element, as read by the native side.
#derive(Eq, Debug)
pub(all) struct AxNode {
  /// AXRole, e.g. `AXButton`.
  role : String
  subrole : String
  /// AXRoleDescription, e.g. `button`.
  role_description : String
  /// AXDescription (aria-label).
  description : String
  title : String
  /// AXValue when it is a string, else "".
  value : String
  /// AXPlaceholderValue.
  placeholder : String
  /// AXHelp (tooltip).
  help : String
  /// AXIdentifier (AppKit developer id).
  identifier : String
  /// AXDOMIdentifier (HTML id).
  dom_id : String
  /// AXDOMClassList.
  classes : Array[String]
  /// AXURL as a string (Finder file-reference URLs already resolved).
  url : String
  /// AXDocument (windows).
  document : String
  filename : String
  /// AXFrame in top-left global coordinates.
  frame : AxRect?
}

///|
/// The element a note is about, in the words it is shown and stored with.
#derive(Eq, Debug)
pub(all) struct ElementAnchor {
  app : String
  /// Short human role: "button", "link", "file", "text field", ...
  role : String
  label : String
  help : String
  /// Window title.
  window : String
  /// Page URL.
  page : String
  /// The element's own non-file URL (a link target).
  link : String
  /// File path, from a `file://` url.
  file : String
  /// Approximate CSS selector.
  dom : String
  /// Frame of the chosen element.
  frame : AxRect
}

///|
let label_max : Int32 = 80

///|
fn is_space_char(c : Char) -> Bool {
  c == ' ' || c == '\n' || c == '\t' || c == '\r'
}

///|
/// Single-line form: runs of whitespace become one space, ends trimmed.
fn collapse_ws(s : String) -> String {
  let out = StringBuilder()
  let mut pending = false
  let mut started = false
  for c in s {
    if is_space_char(c) {
      pending = started
    } else {
      if pending {
        out.write_char(' ')
        pending = false
      }
      started = true
      out.write_char(c)
    }
  }
  out.to_string()
}

///|
fn cap_label(s : String) -> String {
  let chars = s.to_array()
  if chars.length() > label_max {
    String::from_array(chars[0:label_max - 1]) + "…"
  } else {
    s
  }
}

///|
fn node_label(n : AxNode) -> String {
  let value = collapse_ws(n.value)
  let value = if value.to_array().length() <= label_max { value } else { "" }
  for candidate in [n.description, n.title, n.placeholder] {
    let c = collapse_ws(candidate)
    if !c.is_empty() {
      return cap_label(c)
    }
  }
  if !value.is_empty() {
    return value
  }
  cap_label(collapse_ws(n.help))
}

///|
fn node_role(n : AxNode) -> String {
  if !n.role_description.is_empty() {
    return collapse_ws(n.role_description)
  }
  let r = match n.role.strip_prefix("AX") {
    Some(rest) => rest.to_owned()
    None => n.role
  }
  r.to_lower()
}

///|
fn is_boundary_role(role : String) -> Bool {
  role == "AXWebArea" || role == "AXWindow" || role == "AXApplication"
}

///|
fn percent_decode(s : String) -> String {
  let bytes = @utf8.encode(s)
  let out : Array[Byte] = []
  let hex = fn(b : Byte) -> Int32? {
    let v = b.to_int()
    if v >= 48 && v <= 57 {
      Some(v - 48)
    } else if v >= 97 && v <= 102 {
      Some(v - 87)
    } else if v >= 65 && v <= 70 {
      Some(v - 55)
    } else {
      None
    }
  }
  let mut i = 0
  while i < bytes.length() {
    let b = bytes[i]
    if b.to_int() == 37 && i + 2 < bytes.length() {
      match (hex(bytes[i + 1]), hex(bytes[i + 2])) {
        (Some(h), Some(l)) => {
          out.push((h * 16 + l).to_byte())
          i += 3
          continue
        }
        _ => ()
      }
    }
    out.push(b)
    i += 1
  }
  @utf8.decode_lossy(Bytes::from_array(out[:]))
}

///|
fn file_path_of(url : String) -> String? {
  match url.strip_prefix("file://") {
    Some(rest) => Some(percent_decode(rest.to_owned()))
    None => None
  }
}

///|
fn is_http(url : String) -> Bool {
  url.has_prefix("http://") || url.has_prefix("https://")
}

///|
fn dom_token(n : AxNode) -> String {
  if keep_dom_id(n.dom_id) {
    return "#\{n.dom_id}"
  }
  let kept = n.classes.filter(fn(c) { keep_class(c) })
  if kept.is_empty() {
    return ""
  }
  let sb = StringBuilder()
  let mut taken = 0
  for c in kept {
    if taken >= 3 {
      break
    }
    sb.write_string(".\{c}")
    taken += 1
  }
  sb.to_string()
}

///|
/// Build the anchor for the element a pointer hit-test found. `chain` runs from
/// the leaf out through its ancestors, ending at the `AXWindow` when reached.
/// Returns `None` when nothing usable (no chain, or no frame) is there.
pub fn element_anchor(app~ : String, chain : Array[AxNode]) -> ElementAnchor? {
  guard !chain.is_empty() else { return None }
  let mut web_idx = -1
  let mut win_idx = -1
  for i in 0..<chain.length() {
    if web_idx < 0 && chain[i].role == "AXWebArea" {
      web_idx = i
    }
    if win_idx < 0 && chain[i].role == "AXWindow" {
      win_idx = i
    }
  }
  let mut chosen = -1
  let mut label = ""
  let mut role_override = ""
  for i in 0..<chain.length() {
    if is_boundary_role(chain[i].role) {
      break
    }
    let l = node_label(chain[i])
    if !l.is_empty() {
      chosen = i
      label = l
      break
    }
  }
  if chosen < 0 {
    if web_idx >= 0 {
      let n = chain[web_idx]
      let t = cap_label(collapse_ws(n.title))
      label = if t.is_empty() {
        cap_label(collapse_ws(n.description))
      } else {
        t
      }
      chosen = web_idx
      role_override = "page"
    } else if win_idx >= 0 {
      label = cap_label(collapse_ws(chain[win_idx].title))
      chosen = win_idx
      role_override = "window"
    }
  }
  guard chosen >= 0 && !label.is_empty() else { return None }
  let node = chain[chosen]
  guard node.frame is Some(frame) else { return None }
  let window = if win_idx >= 0 {
    strip_app_suffix(collapse_ws(chain[win_idx].title), collapse_ws(app))
  } else {
    ""
  }
  let page = if web_idx >= 0 && !chain[web_idx].url.is_empty() {
    chain[web_idx].url
  } else if win_idx >= 0 && is_http(chain[win_idx].document) {
    chain[win_idx].document
  } else {
    ""
  }
  let file = file_path_of(node.url).unwrap_or("")
  let link = if node.url.is_empty() ||
    node.url.has_prefix("file://") ||
    node.url == page {
    ""
  } else {
    collapse_ws(node.url)
  }
  let role = if !file.is_empty() {
    "file"
  } else if !role_override.is_empty() {
    role_override
  } else {
    node_role(node)
  }
  let help = collapse_ws(node.help)
  let help = if help == label { "" } else { help }
  let mut dom = ""
  if web_idx >= 0 && chosen < web_idx {
    let tokens : Array[String] = []
    for i in chosen..<web_idx {
      let t = dom_token(chain[i])
      if !t.is_empty() {
        tokens.push(t)
      }
    }
    tokens.rev_in_place()
    let start = if tokens.length() > 4 { tokens.length() - 4 } else { 0 }
    dom = tokens[start:].iter().to_array().join(" ")
  }
  Some({
    app: collapse_ws(app),
    role,
    label,
    help,
    window,
    page: collapse_ws(page),
    link,
    file: collapse_ws(file),
    dom,
    frame,
  })
}

///|
/// Drop a trailing ` - App` / ` — App` from a window title (browsers append
/// their own name), so the headline names the app once.
fn strip_app_suffix(title : String, app : String) -> String {
  guard !app.is_empty() else { return title }
  for sep in [" - ", " — ", " – "] {
    let suffix = "\{sep}\{app}"
    if title.has_suffix(suffix) && title.length() > suffix.length() {
      return title.clamped_view(end=title.length() - suffix.length()).to_owned()
    }
  }
  title
}

///|
let react_prefixes : Array[String] = [
  "base-ui-", "radix-", "headlessui-", "react-aria", "_r_", "_NS:",
]

///|
fn all_digits(s : String) -> Bool {
  !s.is_empty() && s.iter().all(fn(c) { c >= '0' && c <= '9' })
}

///|
/// Whether an HTML id is stable and human-made, worth keeping in a selector.
pub fn keep_dom_id(id : String) -> Bool {
  if id.is_empty() || id.contains(":") || all_digits(id) {
    return false
  }
  for p in react_prefixes {
    if id.has_prefix(p) {
      return false
    }
  }
  if id.strip_prefix("view_") is Some(rest) && all_digits(rest.to_owned()) {
    return false
  }
  true
}

///|
let utility_words : Array[String] = [
  "flex", "grid", "block", "inline", "hidden", "absolute", "relative", "fixed", "sticky",
  "static", "visible", "invisible", "truncate", "italic", "underline", "uppercase",
  "lowercase", "capitalize", "container", "group", "peer", "sr-only", "grow", "shrink",
  "border", "isolate", "inline-flex", "inline-block", "inline-grid", "table", "contents",
  "shadow", "rounded", "outline", "ring", "transform", "antialiased", "flow-root",
]

///|
let utility_prefixes : Array[String] = [
  "p", "px", "py", "pt", "pb", "pl", "pr", "ps", "pe", "m", "mx", "my", "mt", "mb",
  "ml", "mr", "ms", "me", "w", "h", "min-w", "max-w", "min-h", "max-h", "size", "gap",
  "space", "text", "bg", "border", "rounded", "flex", "grid", "items", "justify",
  "content", "self", "place", "col", "row", "z", "top", "bottom", "left", "right",
  "inset", "start", "end", "opacity", "shadow", "font", "leading", "tracking", "overflow",
  "cursor", "select", "transition", "duration", "ease", "delay", "translate", "scale",
  "rotate", "skew", "ring", "outline", "fill", "stroke", "divide", "order", "basis",
  "grow", "shrink", "object", "aspect", "line-clamp", "whitespace", "break", "decoration",
  "pointer-events", "animate", "backdrop", "blur", "overscroll", "scrollbar", "scroll",
  "snap", "touch", "list", "appearance", "will-change", "resize", "columns", "float",
  "clear", "box", "origin", "from", "via", "to", "align", "indent", "accent", "caret",
  "filter", "drop-shadow", "brightness", "contrast", "saturate", "hue-rotate", "invert",
  "sepia", "grayscale", "isolation", "mix-blend", "bg-blend",
]

///|
/// Prefixes of machine-generated class names (react-native-web `css-g5y9jx` /
/// `r-13awgt0`, emotion, styled-components, styled-jsx, Svelte scoping).
let generated_class_prefixes : Array[String] = [
  "css-", "r-", "sc-", "jsx-", "svelte-",
]

///|
/// A generated hash class: a known prefix followed by 5+ letters and digits,
/// at least one of them a digit.
fn is_generated_class(c : String) -> Bool {
  for p in generated_class_prefixes {
    if c.has_prefix(p) {
      let rest = c.clamped_view(start=p.length())
      let mut digit = false
      for ch in rest {
        if ch >= '0' && ch <= '9' {
          digit = true
        } else if !((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')) {
          return false
        }
      }
      return digit && rest.length() >= 5
    }
  }
  false
}

///|
/// Whether a CSS class names a component (worth keeping in a selector) rather
/// than being a Tailwind-style utility or a variant.
pub fn keep_class(c : String) -> Bool {
  if c.is_empty() || c.has_prefix("-") {
    return false
  }
  for ch in c {
    if ch == ':' ||
      ch == '[' ||
      ch == ']' ||
      ch == '/' ||
      ch == '(' ||
      ch == ')' ||
      ch == '!' ||
      ch == '@' ||
      ch == '#' {
      return false
    }
  }
  if is_generated_class(c) {
    return false
  }
  for w in utility_words {
    if c == w {
      return false
    }
  }
  for p in utility_prefixes {
    if c.has_prefix("\{p}-") {
      return false
    }
  }
  true
}

///|
/// One line naming the element: `Finder · texoport · button "Share"`.
pub fn ElementAnchor::headline(self : ElementAnchor) -> String {
  let parts : Array[String] = []
  if !self.app.is_empty() {
    parts.push(self.app)
  }
  if !self.window.is_empty() &&
    self.window != self.app &&
    self.window != self.label {
    parts.push(self.window)
  }
  parts.push(self.chip())
  parts.join(" · ")
}

///|
/// Short label for the on-screen chip: `button "Share"`.
pub fn ElementAnchor::chip(self : ElementAnchor) -> String {
  "\{self.role} \"\{self.label}\""
}

///|
fn push_field(lines : Array[String], key : String, value : String) -> Unit {
  if !value.is_empty() {
    lines.push("\{key}: \{value}")
  }
}

///|
/// The block pasted into the exported Markdown.
pub fn ElementAnchor::paste_lines(self : ElementAnchor) -> Array[String] {
  let lines = ["Element: \{self.headline()}"]
  push_field(lines, "help", self.help)
  push_field(lines, "page", self.page)
  push_field(lines, "link", self.link)
  push_field(lines, "file", self.file)
  push_field(lines, "dom", self.dom)
  lines
}

///|
/// The lossless block kept in the stack file.
pub fn ElementAnchor::storage_lines(self : ElementAnchor) -> Array[String] {
  let lines = ["Element: \{self.headline()}"]
  lines.push("app: \{self.app}")
  lines.push("role: \{self.role}")
  lines.push("label: \{self.label}")
  push_field(lines, "window", self.window)
  push_field(lines, "help", self.help)
  push_field(lines, "page", self.page)
  push_field(lines, "link", self.link)
  push_field(lines, "file", self.file)
  push_field(lines, "dom", self.dom)
  let f = self.frame
  lines.push("frame: \{f.x},\{f.y},\{f.w},\{f.h}")
  lines
}

///|
fn parse_frame(s : String) -> AxRect? {
  let parts : Array[StringView] = s.split(",").collect()
  guard parts.length() == 4 else { return None }
  Some({
    x: @string.parse_double(parts[0].trim()),
    y: @string.parse_double(parts[1].trim()),
    w: @string.parse_double(parts[2].trim()),
    h: @string.parse_double(parts[3].trim()),
  }) catch {
    _ => None
  }
}

///|
/// Read back a storage block. `Some` only when the first line is `Element: `,
/// every other line is a known `key: value`, and `role` and `frame` are there.
pub fn ElementAnchor::parse_storage(lines : Array[String]) -> ElementAnchor? {
  guard !lines.is_empty() && lines[0].has_prefix("Element: ") else {
    return None
  }
  let mut app = ""
  let mut role = ""
  let mut label = ""
  let mut window = ""
  let mut help = ""
  let mut page = ""
  let mut link = ""
  let mut file = ""
  let mut dom = ""
  let mut frame : AxRect? = None
  let mut has_role = false
  for i in 1..<lines.length() {
    guard lines[i].split_once(":") is Some((key, rest)) else { return None }
    let value = rest.trim_start(chars=" ").to_owned()
    match key.to_owned() {
      "app" => app = value
      "role" => {
        role = value
        has_role = true
      }
      "label" => label = value
      "window" => window = value
      "help" => help = value
      "page" => page = value
      "link" => link = value
      "file" => file = value
      "dom" => dom = value
      "frame" =>
        match parse_frame(value) {
          Some(r) => frame = Some(r)
          None => return None
        }
      _ => return None
    }
  }
  guard has_role && !role.is_empty() && frame is Some(fr) else { return None }
  Some({ app, role, label, window, help, page, link, file, dom, frame: fr, })
}
