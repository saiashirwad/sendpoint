///|
/// The migration runner, on lists of its own.

///|
fn table_names(db : @Sqlite3.Database) -> Array[String] raise StoreError {
  query(db, "SELECT name FROM sqlite_schema ORDER BY name", [], row => {
    row.column_text(0)
  })
}

///|
test "migrations run in order, once, and keep the rows" {
  let db = @Sqlite3.Database::open_memory()
  defer db.close()
  let one : ReadOnlyArray[String] = [
    "CREATE TABLE a (x); INSERT INTO a VALUES (1)",
  ]
  let two : ReadOnlyArray[String] = [
    one[0],
    "ALTER TABLE a ADD COLUMN y DEFAULT 2; CREATE TABLE b (z)",
  ]
  transact(db, () => migrate(db, one))
  assert_eq(user_version(db), 1)
  transact(db, () => migrate(db, two))
  transact(db, () => migrate(db, two))
  assert_eq(user_version(db), 2)
  assert_eq(table_names(db), ["a", "b"])
  assert_eq(query(db, "SELECT x + y FROM a", [], r => r.column_int64(0)), [3L])
}

///|
test "a migration that fails changes nothing" {
  let db = @Sqlite3.Database::open_memory()
  defer db.close()
  transact(db, () => migrate(db, ["CREATE TABLE a (x)"]))
  let failed = try {
    transact(db, () => {
      migrate(db, [
        "", "CREATE TABLE b (x); DROP TABLE a", "ALTER TABLE gone ADD COLUMN y",
      ])
    })
    false
  } catch {
    _ => true
  }
  assert_true(failed)
  assert_eq(user_version(db), 1)
  assert_eq(table_names(db), ["a"])
}

///|
test "the shipped schema is the version it says" {
  let db = @Sqlite3.Database::open_memory()
  defer db.close()
  transact(db, () => migrate(db, migrations))
  assert_eq(user_version(db), migrations.length())
}
