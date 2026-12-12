///|
/// Sendpoint's one database (`sendpoint.db`): settings, the notes in the
/// queues and, when the user turned it on, the transcription history.
///
/// Nothing already stored is ever replaced by something that failed to load:
/// a database that cannot be opened or read is left alone and not written for
/// the rest of the run, and a row that cannot be read stays where it is.

///|
/// Why the database could not be used.
#derive(Eq, Debug)
pub suberror StoreError {
  /// Opening failed at launch, so nothing is written this run.
  NotOpen
  Directory(String)
  Sqlite(String)
  /// Written by a newer Sendpoint.
  NewerVersion(Int32)
  /// A database with tables but no version: not one Sendpoint made.
  NotOurs
}

///|
pub impl Show for StoreError with fn output(self, logger) {
  match self {
    NotOpen => logger.write_string("the database is not open")
    Directory(path) => logger.write_string("cannot create \{path}")
    Sqlite(message) => logger.write_string(message)
    NewerVersion(v) =>
      logger.write_string("made by a newer Sendpoint (version \{v})")
    NotOurs => logger.write_string("not a Sendpoint database")
  }
}

///|
pub struct Store {
  priv mut db : @Sqlite3.Database?
  /// What the database holds, as far as it has been read or written: saving
  /// writes the difference from this, and a failed write leaves it as it was
  /// so the next save tries again.
  priv mut saved : @core.Record
  /// When each note seen this run was first kept, so one that is pasted and
  /// then undone keeps its time.
  priv created : Map[Int64, Int64]
}

///|
/// Something in the database or the old files that could not be used.
#derive(Eq, Debug)
pub(all) struct Problem {
  /// One short line for the user.
  notice : String
  detail : String
}

///|
/// What launching found.
pub struct Opened {
  store : Store
  record : @core.Record
  /// Past every note id the database mentions.
  next_note : Int64
  /// There was no earlier Sendpoint on this Mac.
  first_run : Bool
  /// Why the database cannot be used; `record` is then the defaults.
  failure : StoreError?
  problems : Array[Problem]
}

///|
pub fn database_path(data_dir : String) -> String {
  "\{data_dir}/sendpoint.db"
}

///|
/// Open the database in `data_dir`, making it on first use and importing the
/// files from before it. `defaults` are the settings of a new user. Never
/// raises: without a database the app still runs, and says it is not saving.
pub fn Store::open(
  data_dir~ : String,
  config_path~ : String,
  defaults~ : @core.Config,
  now~ : Int64,
) -> Opened {
  let problems : Array[Problem] = []
  let blank : @core.Record = {
    stacks: @core.Stack::default_all(),
    config: defaults,
  }
  let store : Store = { db: None, saved: blank, created: Map([]), }
  try {
    let db = open_database(data_dir)
    errdefer db.close()
    let opened = transact(db, () => {
      migrate(db, migrations)
      let first_run = import_legacy(
        db,
        data_dir~,
        config_path~,
        defaults~,
        now~,
        problems~,
      )
      store.load(db, problems)
      (next_note_id(db), first_run)
    })
    store.db = Some(db)
    opened
  } catch {
    failure =>
      {
        store,
        record: blank,
        next_note: 1L,
        first_run: false,
        failure: Some(failure),
        problems: [],
      }
  } noraise {
    (next_note, first_run) => {
      // Finishes erasing whatever a reader kept `delete_history` from.
      store.checkpoint()
      {
        store,
        record: store.saved,
        next_note,
        first_run,
        failure: None,
        problems,
      }
    }
  }
}

///|
/// A connection to the database file, after checking that this version may
/// write to it.
fn open_database(data_dir : String) -> @Sqlite3.Database raise StoreError {
  let files = @Foundation.NSFileManager::default_manager()
  files.create_directory_at_path_with_intermediate_directories(data_dir, true) catch {
    _ => raise Directory(data_dir)
  }
  let db = @Sqlite3.Database::open(database_path(data_dir)) catch {
    SqliteError(message~, ..) => raise Sqlite(message)
  }
  errdefer db.close()
  exec(db, "PRAGMA busy_timeout = 500")
  let version = user_version(db)
  guard version <= migrations.length() else { raise NewerVersion(version) }
  let tables = query(db, "SELECT 1 FROM sqlite_schema LIMIT 1", [], _ => ())
  guard version > 0 || tables.is_empty() else { raise NotOurs }
  // WAL, so an agent can read while the app writes. Deleted text is zeroed.
  exec(
    db, "PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON; PRAGMA secure_delete = ON",
  )
  db
}

///|
/// Move everything out of the write-ahead log and empty it. Best effort: an
/// open reader only delays it to the next time.
fn Store::checkpoint(self : Store) -> Unit {
  if self.db is Some(db) {
    exec(db, "PRAGMA wal_checkpoint(TRUNCATE)") catch {
      _ => ()
    }
  }
}

///|
pub fn Store::close(self : Store) -> Unit {
  if self.db is Some(db) {
    db.close()
    self.db = None
  }
}

///|
/// One more than any note id in use or remembered by the history.
fn next_note_id(db : @Sqlite3.Database) -> Int64 raise StoreError {
  let sql =
    #|SELECT 1 + max(
    #|  (SELECT coalesce(max(id), 0) FROM notes),
    #|  (SELECT coalesce(max(note_id), 0) FROM take_parts),
    #|  (SELECT coalesce(max(note_id), 0) FROM note_events))
  query(db, sql, [], row => row.column_int64(0))[0]
}

///|
fn Store::load(
  self : Store,
  db : @Sqlite3.Database,
  problems : Array[Problem],
) -> Unit raise StoreError {
  let mut config = @core.Config::default()
  let settings = query(db, "SELECT key, value FROM settings", [], row => {
    (row.column_text(0), row.column_text(1))
  })
  for setting in settings {
    let (key, text) = setting
    let value = Some(@json.parse(text)) catch { _ => None }
    match value.bind(v => config.with_row(key, v)) {
      Some(next) => config = next
      None =>
        problems.push({
          notice: "A saved setting couldn't be read — using its default",
          detail: "setting \{key} = \{text} was not understood; its row is left as it is",
        })
    }
  }
  let stacks = @core.Stack::default_all()
  let rows = query(
    db,
    "SELECT id, stack, anchor_kind, quote, element, body, created_at FROM notes ORDER BY stack, position, id",
    [],
    row => {
      let columns : @core.AnchorColumns = {
        kind: row.column_text(2),
        quote: column_optional_text(row, 3),
        element: column_optional_text(row, 4),
      }
      (
        row.column_int64(0),
        row.column_int64(1).to_int(),
        columns,
        row.column_text(5),
        row.column_int64(6),
      )
    },
  )
  for row in rows {
    let (id, stack, columns, body, created_at) = row
    match (columns.anchor(), @core.StackId::from_int(stack)) {
      (Some(anchor), Some(_)) => {
        stacks[stack].notes.push({ id, anchor, body, })
        self.created[id] = created_at
      }
      _ =>
        problems.push({
          notice: "A saved note couldn't be read — left in the database",
          detail: "note \{id} in queue \{stack + 1} was not understood; its row is left as it is",
        })
    }
  }
  self.saved = { stacks, config, }
}

///|
/// Run `f` on the open database as one transaction.
fn Store::write(
  self : Store,
  f : (@Sqlite3.Database) -> Unit raise StoreError,
) -> Unit raise StoreError {
  guard self.db is Some(db) else { raise NotOpen }
  transact(db, () => f(db))
}

///|
/// Write the settings that changed since the last save.
pub fn Store::save_config(
  self : Store,
  config : @core.Config,
) -> Unit raise StoreError {
  self.write(db => {
    let saved = self.saved.config.rows()
    for row in config.rows() {
      if !saved.contains(row) {
        ignore(
          run(
            db,
            "INSERT INTO settings (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            [Text(row.0), Text(row.1.stringify())],
          ),
        )
      }
    }
  })
  self.saved = { ..self.saved, config, }
}

///|
#derive(Eq)
priv struct Placed {
  stack : Int32
  position : Int32
  note : @core.Note
}

///|
fn placed_notes(stacks : FixedArray[@core.Stack]) -> Map[Int64, Placed] {
  let out : Map[Int64, Placed] = Map([])
  for stack, s in stacks {
    for position, note in s.notes {
      out[note.id] = { stack, position, note, }
    }
  }
  out
}

///|
fn insert_note(
  db : @Sqlite3.Database,
  placed : Placed,
  created_at~ : Int64,
  now~ : Int64,
) -> Unit raise StoreError {
  let { stack, position, note, } = placed
  let columns = note.anchor.columns()
  ignore(
    run(
      db,
      "INSERT INTO notes (id, stack, position, anchor_kind, quote, element, body, created_at, updated_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
      [
        Int(note.id),
        Int(stack.to_int64()),
        Int(position.to_int64()),
        Text(columns.kind),
        optional_text(columns.quote),
        optional_text(columns.element),
        Text(note.body),
        Int(created_at),
        Int(now),
      ],
    ),
  )
}

///|
/// Write what changed in the queues since the last save: rows this run has
/// not read are never touched, and a new note never replaces a stored one.
pub fn Store::save_notes(
  self : Store,
  stacks : FixedArray[@core.Stack],
  now~ : Int64,
) -> Unit raise StoreError {
  let was = placed_notes(self.saved.stacks)
  let wanted = placed_notes(stacks)
  for id, _ in wanted {
    if !self.created.contains(id) {
      self.created[id] = now
    }
  }
  self.write(db => {
    for id, _ in was {
      if !wanted.contains(id) {
        ignore(run(db, "DELETE FROM notes WHERE id = ?1", [Int(id)]))
      }
    }
    for id, placed in wanted {
      let created_at = self.created.get(id).unwrap_or(now)
      guard was.get(id) is Some(old) else {
        insert_note(db, placed, created_at~, now~)
        continue
      }
      guard old != placed else { continue }
      let columns = placed.note.anchor.columns()
      let updated = run(
        db,
        "UPDATE notes SET stack = ?2, position = ?3, anchor_kind = ?4, quote = ?5, element = ?6, body = ?7, updated_at = coalesce(?8, updated_at) WHERE id = ?1",
        [
          Int(id),
          Int(placed.stack.to_int64()),
          Int(placed.position.to_int64()),
          Text(columns.kind),
          optional_text(columns.quote),
          optional_text(columns.element),
          Text(placed.note.body),
          // Moving up the queue is not an edit.
          if old.note == placed.note {
            Null
          } else {
            Int(now)
          },
        ],
      )
      // Something else removed the row; the note is still in the queue.
      if updated == 0 {
        insert_note(db, placed, created_at~, now~)
      }
    }
  })
  self.saved = { ..self.saved, stacks, }
}
