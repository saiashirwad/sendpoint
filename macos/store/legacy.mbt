///|
/// The one-time import of `config.toml` and `stack-1..4.json`, the files
/// Sendpoint kept before this database. They are only ever read.

///|
priv enum LegacyFile {
  Missing
  Unreadable
  Text(String)
}

///|
fn read_legacy(path : String) -> LegacyFile {
  guard @Foundation.NSFileManager::default_manager().file_exists_at_path(path) else {
    return Missing
  }
  guard @Foundation.NSData::data_with_contents_of_file(path) is Some(data) else {
    return Unreadable
  }
  // Strict: a lossy read would import damaged text as if it were the note.
  try @utf8.decode(data.to_bytes()[:]) catch {
    _ => Unreadable
  } noraise {
    text => Text(text)
  }
}

///|
/// Import whatever has not been imported yet, and say whether this Mac never
/// ran Sendpoint before. A file that cannot be used is reported, left alone
/// and tried again at the next launch; one that was imported, or was not
/// there, is never looked at again. Call inside the opening transaction.
fn import_legacy(
  db : @Sqlite3.Database,
  data_dir~ : String,
  config_path~ : String,
  defaults~ : @core.Config,
  now~ : Int64,
  problems~ : Array[Problem],
) -> Bool raise StoreError {
  let done = query(db, "SELECT source FROM imports", [], row => {
    row.column_text(0)
  })
  let finish = (source : String, found : Bool) => {
    ignore(
      run(
        db,
        "INSERT INTO imports (source, imported_at, found) VALUES (?1, ?2, ?3)",
        [Text(source), Int(now), Int(if found { 1L } else { 0L })],
      ),
    )
  }
  let failed = (source : String, path : String, reason : String) => {
    problems.push({
      notice: "Couldn't import \{source} — file left in place",
      detail: "\{path}: \{reason}; left as it is, to be tried again at the next launch",
    })
  }

  let mut first_run = false
  let source = "config.toml"
  if !done.contains(source) {
    match read_legacy(config_path) {
      Missing => {
        first_run = done.is_empty()
        add_settings(db, defaults)
        finish(source, false)
      }
      Unreadable => failed(source, config_path, "cannot be read as text")
      Text(text) => {
        let (config, warnings) = @core.parse_config(text)
        for w in warnings {
          problems.push({
            notice: "config.toml line \{w.line} wasn't imported",
            detail: "\{config_path}:\{w.line}: \{w.message}",
          })
        }
        add_settings(db, config)
        finish(source, true)
      }
    }
  }

  let mut id = next_note_id(db)
  for stack in @core.StackId::all() {
    let source = "stack-\{stack.index() + 1}.json"
    guard !done.contains(source) else { continue }
    let path = "\{data_dir}/\{source}"
    match read_legacy(path) {
      Missing => finish(source, false)
      Unreadable => failed(source, path, "cannot be read as text")
      Text(text) =>
        match @core.parse_stack_json(text) {
          Err(reason) => failed(source, path, reason)
          Ok(notes) => {
            // After the notes kept since, when an earlier launch could not
            // import this file.
            let start = query(
                db,
                "SELECT coalesce(max(position) + 1, 0) FROM notes WHERE stack = ?1",
                [Int(stack.index().to_int64())],
                row => row.column_int64(0).to_int(),
              )[0]
            for i, note in notes {
              insert_note(
                db,
                {
                  stack: stack.index(),
                  position: start + i,
                  note: { ..note, id, },
                },
                created_at=now,
                now~,
              )
              id += 1L
            }
            finish(source, true)
          }
        }
    }
  }
  first_run
}

///|
/// Store every setting that has no row yet: one the user changed since wins.
fn add_settings(
  db : @Sqlite3.Database,
  config : @core.Config,
) -> Unit raise StoreError {
  for row in config.rows() {
    ignore(
      run(db, "INSERT OR IGNORE INTO settings (key, value) VALUES (?1, ?2)", [
        Text(row.0),
        Text(row.1.stringify()),
      ]),
    )
  }
}
