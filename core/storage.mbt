///|
/// How notes and settings are written in the database's columns. The host owns
/// the database itself (`macos/store`).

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
/// What a note or a spoken part is about, as its three columns.
#derive(Eq, Debug)
pub(all) struct AnchorColumns {
  /// `free`, `passage` or `element`.
  kind : String
  /// The quoted passage.
  quote : String?
  /// The element's details as a JSON object.
  element : String?
}

///|
pub fn Anchor::columns(self : Anchor) -> AnchorColumns {
  match self {
    Free => { kind: "free", quote: None, element: None, }
    Passage(q) => { kind: "passage", quote: Some(q), element: None, }
    Element(el) =>
      {
        kind: "element",
        quote: None,
        element: Some(element_json(el).stringify()),
      }
  }
}

///|
/// Read an anchor back; `None` for columns `Anchor::columns` never writes.
pub fn AnchorColumns::anchor(self : AnchorColumns) -> Anchor? {
  match self {
    { kind: "free", .. } => Some(Free)
    { kind: "passage", quote: Some(q), .. } => Some(Anchor::passage(q))
    { kind: "element", element: Some(text), .. } => {
      let json = @json.parse(text) catch { _ => return None }
      guard parse_element_json(json) is Some(el) else { return None }
      Some(Element(el))
    }
    _ => None
  }
}

///|
fn shortcut_json(shortcut : Shortcut?) -> Json {
  match shortcut {
    Some(sc) => Json::string(sc.format())
    None => Json::null()
  }
}

///|
/// Every setting as a (`key`, JSON value) row.
pub fn Config::rows(self : Config) -> Array[(String, Json)] {
  let rows : Array[(String, Json)] = Action::all().map(a => {
    ("keys.\{a.name()}", shortcut_json(self.key(a)))
  })
  rows.append([
    (
      "keys.dictate",
      match self.dictate {
        Some(key) => Json::string(key.name())
        None => Json::null()
      },
    ),
    ("voice.model", Json::string(self.voice_model.id())),
    (
      "voice.replacements",
      Json::array(
        self.replacements
        .iter()
        .map(r => Json::array([Json::string(r.0), Json::string(r.1)]))
        .collect(),
      ),
    ),
    ("ui.appearance", Json::string(self.appearance.name())),
  ])
  for t in toggles {
    rows.push((t.1, Json::boolean(self.toggle(t.0))))
  }
  rows
}

///|
/// The settings with one stored row applied; `None` when the key is unknown
/// or the value does not fit it. Shortcuts go through `Config::set`, so a
/// stored one also takes a default away from another action.
pub fn Config::with_row(self : Config, key : String, value : Json) -> Config? {
  match (key, value) {
    ("keys.dictate", Null) => Some({ ..self, dictate: None, })
    ("keys.dictate", String(name)) =>
      if ModifierKey::parse(name) is Some(RightOption) {
        Some({ ..self, dictate: Some(RightOption), })
      } else {
        None
      }
    ("voice.model", String(id)) =>
      VoiceModel::parse(id).map(m => { ..self, voice_model: m, })
    ("voice.replacements", Array(items)) => {
      let out : Array[(String, String)] = []
      for item in items {
        guard item is Array([String(from), String(to)]) else { return None }
        out.push((from, to))
      }
      Some(self.with_replacements(FixedArray::from_array(out[:])))
    }
    ("ui.appearance", String(name)) =>
      Appearance::parse(name).map(a => { ..self, appearance: a, })
    (_, True | False) =>
      toggles
      .iter()
      .find_first(t => t.1 == key)
      .map(t => self.with_toggle(t.0, value is True))
    _ => {
      guard Action::all().iter().find_first(a => "keys.\{a.name()}" == key)
        is Some(action) else {
        return None
      }
      match value {
        Null => Some(self.set(action, None))
        String(text) =>
          try Shortcut::parse(text) catch {
            _ => None
          } noraise {
            sc => Some(self.set(action, Some(sc)))
          }
        _ => None
      }
    }
  }
}
