///|
/// Crash recovery for a take: the parts not yet saved as notes, each with the
/// audio frame (20 ms frames from the take's first sample) it starts at. The
/// host writes them next to the take's spooled audio while the take runs, and
/// on the next launch decodes that audio into these notes.
///
/// ```json
/// {"version": 1, "parts": [{"anchor": ..., "body": "...", "from": 1500}]}
/// ```

///|
#derive(Eq, Debug)
pub(all) struct PendingPart {
  /// The note the part becomes, before its transcript is joined on.
  note : Note
  from_frame : Int32
}

///|
/// The parts of a running take that a crash would lose: every part not yet
/// saved, the open one last. Only takes whose words become notes count (a
/// held talk take or a note being drafted has nothing to recover).
pub fn Mode::pending_parts(self : Mode) -> Array[PendingPart] {
  let (draft, closed) = match self {
    Recording(draft, closed~, dest=IntoStack | PasteQueue(_), ..)
    | Transcribing(draft, closed~, dest=IntoStack | PasteQueue(_)) =>
      (draft, closed)
    _ => return []
  }
  let parts : Array[PendingPart] = []
  let mut from_frame = 0
  for s in closed {
    if !s.saved {
      parts.push({ note: draft_to_note(s.draft), from_frame, })
    }
    from_frame = s.until_frame
  }
  parts.push({ note: draft_to_note(draft), from_frame, })
  parts
}

///|
/// The recovery document for `parts`.
pub fn recovery_json(parts : Array[PendingPart]) -> String {
  let items = parts.map(fn(p) {
    Json::object({
      "anchor": anchor_json(p.note.anchor),
      "body": Json::string(p.note.body),
      "from": Json::number(p.from_frame.to_double()),
    })
  })
  Json::object({
    "version": Json::number(storage_version),
    "parts": Json::array(items),
  }).stringify()
}

///|
/// Read a recovery document back; `Err` for anything else.
pub fn parse_recovery_json(text : String) -> Result[Array[PendingPart], String] {
  let json = @json.parse(text) catch {
    err => return Err("not valid JSON: \{err}")
  }
  guard json is Object(doc) &&
    doc.get("version") is Some(Number(v, ..)) &&
    v == storage_version &&
    doc.get("parts") is Some(Array(items)) else {
    return Err("not a recovery document")
  }
  let parts : Array[PendingPart] = []
  for item in items {
    guard item is Object(obj) &&
      obj.get("anchor") is Some(aj) &&
      parse_anchor_json(aj) is Some(anchor) &&
      obj.get("body") is Some(String(body)) &&
      obj.get("from") is Some(Number(from, ..)) else {
      return Err("malformed part")
    }
    parts.push({ note: { anchor, body, }, from_frame: from.to_int(), })
  }
  Ok(parts)
}

///|
/// Notice after a launch recovered notes from a take the app did not finish.
pub fn recovered_notice(count : Int32) -> String {
  if count == 1 {
    "Recovered 1 note from an interrupted take"
  } else {
    "Recovered \{count} notes from an interrupted take"
  }
}
