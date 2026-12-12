///|
/// Small helpers over the `objc2/Sqlite3` binding.

///|
priv enum Value {
  Int(Int64)
  Text(String)
  Null
}

///|
fn optional_text(text : String?) -> Value {
  match text {
    Some(s) => Text(s)
    None => Null
  }
}

///|
fn exec(db : @Sqlite3.Database, sql : String) -> Unit raise StoreError {
  db.exec(sql) catch {
    SqliteError(message~, ..) => raise Sqlite(message)
  }
}

///|
/// Every row of a statement, read by `read`.
fn[T] query(
  db : @Sqlite3.Database,
  sql : String,
  values : Array[Value],
  read : (@Sqlite3.Statement) -> T,
) -> Array[T] raise StoreError {
  try {
    let statement = db.prepare(sql)
    defer statement.finalize()
    for i, value in values {
      match value {
        Int(n) => statement.bind_int64(i + 1, n)
        Text(s) => statement.bind_text(i + 1, s)
        Null => statement.bind_null(i + 1)
      }
    }
    let out : Array[T] = []
    while statement.step() {
      out.push(read(statement))
    }
    out
  } catch {
    SqliteError(message~, ..) => raise Sqlite(message)
  }
}

///|
/// Run a statement that returns nothing, and say how many rows it changed.
fn run(
  db : @Sqlite3.Database,
  sql : String,
  values : Array[Value],
) -> Int32 raise StoreError {
  ignore(query(db, sql, values, _ => ()))
  db.changes()
}

///|
fn column_optional_text(row : @Sqlite3.Statement, index : Int32) -> String? {
  if row.column_type(index) == @Sqlite3.SQLITE_NULL {
    None
  } else {
    Some(row.column_text(index))
  }
}

///|
/// Run `f` as one transaction: all of it is written, or none of it is.
fn[T] transact(
  db : @Sqlite3.Database,
  f : () -> T raise StoreError,
) -> T raise StoreError {
  exec(db, "BEGIN IMMEDIATE")
  // Fails only when SQLite has already rolled back.
  errdefer (exec(db, "ROLLBACK") catch { _ => () })
  let result = f()
  exec(db, "COMMIT")
  result
}
