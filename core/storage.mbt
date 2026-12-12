///|
/// Queue storage: one JSON document per queue, written and read only by the
/// app (Markdown is the paste/export form, see `markdown.mbt`).
///
/// ```json
/// {"version": 1, "notes": [
///   {"anchor": {"passage": "text"}, "body": "..."},
///   {"anchor": {"element": {"app": "...", "role": "...", "label": "...",
///     "window": "...", "help": "...", "page": "...", "link": "...",
///     "file": "...", "dom": "...", "frame": [x, y, w, h]}}, "body": "..."},
///   {"anchor": "free", "body": "..."}
/// ]}
/// ```

///|
let storage_version : Double = 1.0

///|
fn frame_json(f : @axcore.Rect) -> Json {
  Json::array([
    Json::number(f.x),
    Json::number(f.y),
    Json::number(f.w),
    Json::number(f.h),
  ])
}

///|
fn element_json(el : ElementAnchor) -> Json {
  Json::object({
    "app": Json::string(el.app),
    "role": Json::string(el.role),
    "label": Json::string(el.label),
    "window": Json::string(el.window),
    "help": Json::string(el.help),
    "page": Json::string(el.page),
    "link": Json::string(el.link),
    "file": Json::string(el.file),
    "dom": Json::string(el.dom),
    "frame": frame_json(el.frame),
  })
}

///|
fn anchor_json(anchor : Anchor) -> Json {
  match anchor {
    Passage(q) => Json::object({ "passage": Json::string(q) })
    Element(el) => Json::object({ "element": element_json(el) })
    Free => Json::string("free")
  }
}

///|
/// Serialize a queue's notes to its JSON storage document.
pub fn stack_json(notes : Array[Note]) -> String {
  let items = notes.map(fn(note) {
    Json::object({
      "anchor": anchor_json(note.anchor),
      "body": Json::string(note.body),
    })
  })
  Json::object({
    "version": Json::number(storage_version),
    "notes": Json::array(items),
  }).stringify(indent=2) +
  "\n"
}

///|
fn text_field(obj : Map[String, Json], key : String) -> String? {
  match obj.get(key) {
    None => Some("")
    Some(String(s)) => Some(s)
    Some(_) => None
  }
}

///|
fn parse_frame_json(json : Json) -> @axcore.Rect? {
  guard json
    is Array([Number(x, ..), Number(y, ..), Number(w, ..), Number(h, ..)]) else {
    return None
  }
  Some({ x, y, w, h, })
}

///|
fn parse_element_json(json : Json) -> ElementAnchor? {
  guard json is Object(obj) else { return None }
  guard text_field(obj, "app") is Some(app) &&
    text_field(obj, "role") is Some(role) &&
    !role.is_empty() &&
    text_field(obj, "label") is Some(label) &&
    text_field(obj, "window") is Some(window) &&
    text_field(obj, "help") is Some(help) &&
    text_field(obj, "page") is Some(page) &&
    text_field(obj, "link") is Some(link) &&
    text_field(obj, "file") is Some(file) &&
    text_field(obj, "dom") is Some(dom) &&
    obj.get("frame") is Some(fj) &&
    parse_frame_json(fj) is Some(frame) else {
    return None
  }
  Some({ app, role, label, window, help, page, link, file, dom, frame, })
}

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
  Some({ anchor, body, })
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
