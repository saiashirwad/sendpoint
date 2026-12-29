///|
/// The database schema, as numbered migrations: entry `n` takes a database
/// from `PRAGMA user_version` n to n + 1. Never edit one that has shipped;
/// add another. `AGENTS.md` documents the tables for people who query them.
let migrations : ReadOnlyArray[String] = [
  (
    #|-- One row per setting. `value` is JSON.
    #|CREATE TABLE settings (
    #|  key TEXT PRIMARY KEY,
    #|  value TEXT NOT NULL
    #|);
    #|-- The notes waiting in the four queues (`stack` 0 to 3), in `position` order.
    #|CREATE TABLE notes (
    #|  id INTEGER PRIMARY KEY,
    #|  stack INTEGER NOT NULL CHECK (stack BETWEEN 0 AND 3),
    #|  position INTEGER NOT NULL,
    #|  anchor_kind TEXT NOT NULL CHECK (anchor_kind IN ('free', 'passage', 'element')),
    #|  quote TEXT,
    #|  element TEXT,
    #|  body TEXT NOT NULL,
    #|  created_at INTEGER NOT NULL,
    #|  updated_at INTEGER NOT NULL
    #|);
    #|-- History (only while `history.keep` is on): one row per finished voice take.
    #|CREATE TABLE takes (
    #|  id INTEGER PRIMARY KEY,
    #|  started_at INTEGER NOT NULL,
    #|  duration_ms INTEGER NOT NULL,
    #|  model TEXT NOT NULL,
    #|  dest TEXT NOT NULL,
    #|  heard INTEGER NOT NULL,
    #|  outcome TEXT NOT NULL,
    #|  app TEXT
    #|);
    #|-- History: a take's transcripts, one per passage it was spoken about.
    #|CREATE TABLE take_parts (
    #|  take_id INTEGER NOT NULL REFERENCES takes (id) ON DELETE CASCADE,
    #|  idx INTEGER NOT NULL,
    #|  anchor_kind TEXT NOT NULL CHECK (anchor_kind IN ('free', 'passage', 'element')),
    #|  quote TEXT,
    #|  element TEXT,
    #|  raw TEXT NOT NULL,
    #|  final TEXT NOT NULL,
    #|  note_id INTEGER,
    #|  PRIMARY KEY (take_id, idx)
    #|);
    #|CREATE INDEX take_parts_note ON take_parts (note_id);
    #|-- History: what happened to each note. `note_id` outlives the `notes` row.
    #|CREATE TABLE note_events (
    #|  id INTEGER PRIMARY KEY,
    #|  note_id INTEGER NOT NULL,
    #|  at INTEGER NOT NULL,
    #|  kind TEXT NOT NULL,
    #|  app TEXT
    #|);
    #|CREATE INDEX note_events_note ON note_events (note_id);
    #|-- The files from before the database that need no further import.
    #|CREATE TABLE imports (
    #|  source TEXT PRIMARY KEY,
    #|  imported_at INTEGER NOT NULL,
    #|  found INTEGER NOT NULL
    #|);
  ),
  "DROP TABLE imports",
]

///|
fn user_version(db : @Sqlite3.Database) -> Int32 raise StoreError {
  query(db, "PRAGMA user_version", [], row => row.column_int64(0).to_int())[0]
}

///|
/// Bring `db` up to the last of `migrations`. Call inside a transaction: a
/// step that fails must leave the database as it was.
fn migrate(
  db : @Sqlite3.Database,
  migrations : ReadOnlyArray[String],
) -> Unit raise StoreError {
  let from = user_version(db)
  for version in from..<migrations.length() {
    exec(db, migrations[version])
    exec(db, "PRAGMA user_version = \{version + 1}")
  }
}
