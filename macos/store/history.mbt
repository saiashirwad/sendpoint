///|
/// Writes to the transcription history. The core decides whether there is
/// anything to keep (`Config::keep_history`); these only store it.

///|
fn known_app(app : String) -> Value {
  if app.is_empty() {
    Null
  } else {
    Text(app)
  }
}

///|
/// Keep a finished take: `app` is the app it was spoken over, "" if unknown.
pub fn Store::log_take(
  self : Store,
  record : @core.TakeRecord,
  started_at~ : Int64,
  duration_ms~ : Int64,
  app~ : String,
) -> Unit raise StoreError {
  self.write(db => {
    ignore(
      run(
        db,
        "INSERT INTO takes (started_at, duration_ms, model, dest, heard, outcome, app) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
        [
          Int(started_at),
          Int(duration_ms),
          Text(record.model.id()),
          Text(record.dest.name()),
          Int(if record.heard { 1L } else { 0L }),
          Text(record.outcome.name()),
          known_app(app),
        ],
      ),
    )
    let take_id = db.last_insert_rowid()
    for idx, part in record.parts {
      let columns = part.anchor.columns()
      ignore(
        run(
          db,
          "INSERT INTO take_parts (take_id, idx, anchor_kind, quote, element, raw, final, note_id) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
          [
            Int(take_id),
            Int(idx.to_int64()),
            Text(columns.kind),
            optional_text(columns.quote),
            optional_text(columns.element),
            Text(part.raw),
            Text(part.text),
            match part.note_id {
              Some(id) => Int(id)
              None => Null
            },
          ],
        ),
      )
    }
  })
}

///|
/// Keep what happened to these notes. Typing in a slip sends an edit per
/// keystroke: edits in a row stay one event, at the time of the last.
pub fn Store::log_notes(
  self : Store,
  event : @core.NoteEvent,
  ids : Array[Int64],
  app~ : String,
  now~ : Int64,
) -> Unit raise StoreError {
  self.write(db => {
    for id in ids {
      if event is Edited &&
        run(
          db,
          "UPDATE note_events SET at = ?2, app = ?3 WHERE kind = 'edited' AND id = (SELECT max(id) FROM note_events WHERE note_id = ?1)",
          [Int(id), Int(now), known_app(app)],
        ) >
        0 {
        continue
      }
      ignore(
        run(
          db,
          "INSERT INTO note_events (note_id, at, kind, app) VALUES (?1, ?2, ?3, ?4)",
          [Int(id), Int(now), Text(event.name()), known_app(app)],
        ),
      )
    }
  })
}

///|
/// Erase the whole history, leaving the queues and settings. The text is
/// zeroed in the file, not only unlinked.
pub fn Store::delete_history(self : Store) -> Unit raise StoreError {
  self.write(db => {
    exec(
      db, "DELETE FROM take_parts; DELETE FROM takes; DELETE FROM note_events",
    )
  })
  self.checkpoint()
}
