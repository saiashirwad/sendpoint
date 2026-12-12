///|
/// Every test works in its own temporary directory, never in the user's.

///|
let temp_seq : Ref[Int32] = { val: 0, }

///|
fn with_dir(f : (String) -> Unit raise) -> Unit raise {
  temp_seq.val += 1
  let files = @Foundation.NSFileManager::default_manager()
  let dir = "\{@Foundation.ns_temporary_directory()}/sendpoint-store-\{@Foundation.NSProcessInfo::process_info().process_identifier()}-\{temp_seq.val}"
  files.create_directory_at_path_with_intermediate_directories(dir, true)
  defer (files.remove_item_at_path(dir) catch { _ => () })
  f(dir)
}

///|
fn write_bytes(path : String, bytes : Bytes) -> Unit raise {
  let data = @Foundation.NSData::data_with_bytes(
    bytes,
    length=bytes.length().to_uint64(),
  )
  guard data.write_to_file(path, atomically=true) else {
    fail("cannot write \{path}")
  }
}

///|
fn write(path : String, text : String) -> Unit raise {
  write_bytes(path, @utf8.encode(text))
}

///|
fn read(path : String) -> Bytes {
  match @Foundation.NSData::data_with_contents_of_file(path) {
    Some(data) => data.to_bytes()
    None => b""
  }
}

///|
fn open(dir : String, now~ : Int64 = 1000L) -> @store.Opened {
  @store.Store::open(
    data_dir=dir,
    config_path="\{dir}/config.toml",
    defaults=@core.Config::default(),
    now~,
  )
}

///|
/// One text column of a query on a connection of its own, as an agent reads.
fn ask(dir : String, sql : String) -> Array[String] raise {
  let db = @Sqlite3.Database::open_readonly(@store.database_path(dir))
  defer db.close()
  let statement = db.prepare(sql)
  defer statement.finalize()
  let out = []
  while statement.step() {
    out.push(statement.column_text(0))
  }
  out
}

///|
/// Change the database behind the app's back.
fn meddle(dir : String, sql : String) -> Unit raise {
  let db = @Sqlite3.Database::open(@store.database_path(dir))
  defer db.close()
  db.exec(sql)
}

///|
fn queues(notes : Array[@core.Note]) -> FixedArray[@core.Stack] {
  let stacks = @core.Stack::default_all()
  stacks[0] = @core.Stack::with_notes(notes)
  stacks
}

///|
fn bodies(opened : @store.Opened, stack : Int32) -> Array[String] {
  opened.record.stacks[stack].notes.map(n => n.body)
}

///|
fn note(id : Int64, body : String) -> @core.Note {
  @core.Note::new(id~, body~)
}

///|
let sample_config =
  #|[keys]
  #|note = "cmd+k"
  #|speak = ""
  #|[voice]
  #|model = "qwen3-asr-0.6b-int8"
  #|keep_mic_warm = false
  #|[ui]
  #|appearance = "dark"
  #|[browser]
  #|enhanced_accessibility = false
  #|[replacements]
  #|"🚀 git hub" = "GitHub"
  #|

///|
fn sample_stack(body : String) -> String {
  "{\"version\":1,\"notes\":[{\"anchor\":{\"passage\":\"q\"},\"body\":\"\{body}\"}]}\n"
}

///|
test "a new user: defaults are stored, and it is the first run only once" {
  with_dir(dir => {
    let opened = @store.Store::open(
      data_dir="\{dir}/made/on demand",
      config_path="\{dir}/config.toml",
      defaults=@core.Config::default().with_voice_model(Qwen3),
      now=1L,
    )
    assert_eq(opened.failure, None)
    assert_eq(opened.problems, [])
    assert_true(opened.first_run)
    assert_eq(opened.next_note, 1L)
    assert_eq(opened.record.config.voice_model, Qwen3)
    assert_false(opened.record.config.keep_history)
    opened.store.close()
    let again = open("\{dir}/made/on demand")
    assert_false(again.first_run)
    assert_eq(again.record, opened.record)
    again.store.close()
    assert_eq(ask("\{dir}/made/on demand", "PRAGMA user_version"), ["1"])
    assert_eq(ask("\{dir}/made/on demand", "PRAGMA journal_mode"), ["wal"])
  })
}

///|
test "legacy settings and stacks are imported once, and the files are untouched" {
  with_dir(dir => {
    write("\{dir}/config.toml", sample_config)
    write("\{dir}/stack-1.json", sample_stack("one"))
    write("\{dir}/stack-3.json", sample_stack("three"))
    let first = open(dir)
    assert_eq(first.failure, None)
    assert_eq(first.problems, [])
    assert_false(first.first_run)
    assert_eq(first.record.config, @core.parse_config(sample_config).0)
    assert_eq(first.record.config.replacements, [("🚀 git hub", "GitHub")])
    assert_false(first.record.config.keep_history)
    assert_eq(first.record.stacks.map(s => s.notes), [
      [@core.Note::new(id=1L, anchor=Passage("q"), body="one")],
      [],
      [@core.Note::new(id=2L, anchor=Passage("q"), body="three")],
      [],
    ])
    assert_eq(first.next_note, 3L)
    // Cleared notes stay cleared, and later edits to the old files (or an
    // old Sendpoint writing a new one) are not picked up.
    first.store.save_notes(@core.Stack::default_all(), now=2L)
    first.store.close()
    write("\{dir}/stack-2.json", sample_stack("late"))
    let second = open(dir)
    assert_eq(second.problems, [])
    assert_true(second.record.stacks.iter().all(s => s.notes.is_empty()))
    assert_eq(second.record.config, first.record.config)
    second.store.close()
    assert_eq(read("\{dir}/config.toml"), @utf8.encode(sample_config))
    assert_eq(read("\{dir}/stack-1.json"), @utf8.encode(sample_stack("one")))
    assert_eq(read("\{dir}/stack-3.json"), @utf8.encode(sample_stack("three")))
  })
}

///|
test "a stack file that cannot be read is reported, kept, and imported once repaired" {
  with_dir(dir => {
    let broken = b"{\"version\":1,\"notes\":[{\"anchor\":\"free\",\"body\":\"\xff\"}]}"
    write("\{dir}/stack-1.json", "{\"version\":1,\"notes\":[")
    write("\{dir}/stack-2.json", sample_stack("fine"))
    write_bytes("\{dir}/stack-3.json", broken)
    let first = open(dir)
    assert_eq(first.failure, None)
    assert_eq(first.problems.map(p => p.notice), [
      "Couldn't import stack-1.json — file left in place", "Couldn't import stack-3.json — file left in place",
    ])
    assert_eq(bodies(first, 1), ["fine"])
    let kept = note(first.next_note, "kept since")
    let stacks = first.record.stacks.copy()
    stacks[0] = @core.Stack::with_notes([kept])
    first.store.save_notes(stacks, now=2L)
    first.store.close()
    assert_eq(read("\{dir}/stack-3.json"), broken)

    write("\{dir}/stack-1.json", sample_stack("repaired"))
    let second = open(dir)
    assert_eq(second.problems.length(), 1)
    assert_eq(bodies(second, 0), ["kept since", "repaired"])
    assert_eq(bodies(second, 1), ["fine"])
    second.store.close()
    let third = open(dir)
    assert_eq(bodies(third, 0), ["kept since", "repaired"])
    third.store.close()
  })
}

///|
test "settings changed while config.toml could not be read win over it later" {
  with_dir(dir => {
    write_bytes("\{dir}/config.toml", b"[ui]\nappearance = \"\xff\"\n")
    let first = open(dir)
    assert_eq(first.problems.length(), 1)
    assert_false(first.first_run)
    first.store.save_config({ ..first.record.config, appearance: Light, })
    first.store.close()
    write("\{dir}/config.toml", sample_config)
    let second = open(dir)
    assert_eq(second.problems, [])
    assert_eq(second.record.config.appearance, Light)
    assert_eq(second.record.config.voice_model, Qwen3)
    second.store.close()
  })
}

///|
test "config.toml lines that are not understood are reported" {
  with_dir(dir => {
    write("\{dir}/config.toml", "[ui]\nappearance = \"sepia\"\n")
    let opened = open(dir)
    assert_eq(opened.problems.map(p => p.notice), [
      "config.toml line 2 wasn't imported",
    ])
    opened.store.close()
  })
}

///|
test "a database that cannot be used is left exactly as it is" {
  let refused = (dir : String, failure : (@store.StoreError) -> Bool) => {
    write("\{dir}/stack-1.json", sample_stack("old"))
    let path = @store.database_path(dir)
    let before = read(path)
    let opened = open(dir)
    guard opened.failure is Some(err) && failure(err) else {
      fail("wrong failure")
    }
    assert_false(opened.first_run)
    assert_true(opened.record.stacks[0].notes.is_empty())
    let save = try {
      opened.store.save_notes(queues([note(1L, "x")]), now=1L)
      None
    } catch {
      e => Some(e)
    }
    assert_true(save is Some(NotOpen))
    assert_eq(read(path), before)
  }
  // Damaged.
  with_dir(dir => {
    write(@store.database_path(dir), "not a database, but someone's notes")
    refused(dir, e => e is Sqlite(_))
  })
  // Cut short after being a good one.
  with_dir(dir => {
    let opened = open(dir)
    opened.store.save_notes(queues([note(1L, "x")]), now=1L)
    opened.store.close()
    let whole = read(@store.database_path(dir))
    write_bytes(
      @store.database_path(dir),
      whole[:whole.length() / 2].to_owned(),
    )
    refused(dir, e => e is Sqlite(_))
  })
  // Made by a later version.
  with_dir(dir => {
    open(dir).store.close()
    meddle(dir, "PRAGMA user_version = 99; PRAGMA wal_checkpoint(TRUNCATE)")
    refused(dir, e => e is NewerVersion(99))
  })
  // Someone else's.
  with_dir(dir => {
    meddle(dir, "CREATE TABLE theirs (x); INSERT INTO theirs VALUES (1)")
    refused(dir, e => e is NotOurs)
  })
}

///|
test "a data directory that cannot be made is a failure, not a crash" {
  with_dir(dir => {
    write("\{dir}/file", "x")
    let opened = open("\{dir}/file")
    assert_true(opened.failure is Some(Directory(_)))
  })
}

///|
test "every kind of note comes back as it was saved" {
  with_dir(dir => {
    let share : @core.ElementAnchor = {
      app: "Finder",
      role: "button",
      label: "Share \"it\"",
      window: "w",
      help: "",
      page: "",
      link: "",
      file: "",
      dom: "",
      frame: { x: 1.5, y: -2.0, w: 30.0, h: 12.25, },
    }
    let notes = [
      @core.Note::new(id=1L, body="'; DROP TABLE notes; --"),
      @core.Note::new(id=2L, anchor=Passage("line\n\n  two"), body=""),
      @core.Note::new(
        id=3L,
        anchor=Element(share),
        body="🚀 世界\u{0}after",
      ),
    ]
    let opened = open(dir)
    opened.store.save_notes(queues(notes), now=5L)
    opened.store.close()
    let back = open(dir)
    assert_eq(back.record.stacks[0].notes, notes)
    assert_eq(back.next_note, 4L)
    back.store.close()
  })
}

///|
test "edits, moves and an undone paste keep each note's times" {
  with_dir(dir => {
    let store = open(dir).store
    let (a, b) = (note(1L, "a"), note(2L, "b"))
    let times = "SELECT id || ' ' || position || ' ' || body || ' ' || created_at || ' ' || updated_at FROM notes ORDER BY position"
    store.save_notes(queues([a, b]), now=10L)
    store.save_notes(queues([b]), now=20L)
    assert_eq(ask(dir, times), ["2 0 b 10 10"])
    store.save_notes(queues([]), now=30L)
    assert_eq(ask(dir, times), [])
    store.save_notes(queues([b, { ..a, body: "A", }]), now=40L)
    store.save_notes(
      queues([{ ..b, body: "B", }, { ..a, body: "A", }]),
      now=50L,
    )
    assert_eq(ask(dir, times), ["2 0 B 10 50", "1 1 A 10 40"])
    store.close()
  })
}

///|
test "a save that fails writes nothing and is written by the next one" {
  with_dir(dir => {
    let store = open(dir).store
    store.save_notes(queues([note(1L, "a")]), now=1L)
    // Another process holds the write lock past the busy timeout.
    let other = @Sqlite3.Database::open(@store.database_path(dir))
    other.exec("BEGIN IMMEDIATE")
    let wanted = queues([note(1L, "edited"), note(2L, "new")])
    let failed = try {
      store.save_notes(wanted, now=2L)
      false
    } catch {
      Sqlite(_) => true
      _ => false
    }
    assert_true(failed)
    other.exec("ROLLBACK")
    other.close()
    assert_eq(ask(dir, "SELECT body FROM notes"), ["a"])
    store.save_notes(wanted, now=3L)
    assert_eq(ask(dir, "SELECT body FROM notes ORDER BY id"), ["edited", "new"])
    store.close()
  })
}

///|
test "a note another copy stored is never replaced, and a removed one is put back" {
  with_dir(dir => {
    let store = open(dir).store
    store.save_notes(queues([note(1L, "mine")]), now=1L)
    meddle(
      dir, "INSERT INTO notes VALUES (2, 0, 0, 'free', NULL, NULL, 'theirs', 1, 1)",
    )
    let failed = try {
      store.save_notes(
        queues([note(1L, "changed"), note(2L, "also two")]),
        now=2L,
      )
      false
    } catch {
      _ => true
    }
    assert_true(failed)
    assert_eq(ask(dir, "SELECT body FROM notes ORDER BY id"), ["mine", "theirs"])
    meddle(dir, "DELETE FROM notes WHERE id = 1")
    store.save_notes(queues([note(1L, "changed")]), now=3L)
    assert_eq(ask(dir, "SELECT body FROM notes ORDER BY id"), [
      "changed", "theirs",
    ])
    store.close()
  })
}

///|
test "rows that cannot be read are reported and survive every save" {
  with_dir(dir => {
    open(dir).store.close()
    meddle(
      dir, "INSERT INTO notes VALUES (7, 0, 0, 'element', NULL, '{}', 'odd', 1, 1); UPDATE settings SET value = '\"sepia\"' WHERE key = 'ui.appearance'; INSERT INTO settings VALUES ('future', '1')",
    )
    let opened = open(dir)
    assert_eq(opened.failure, None)
    assert_eq(opened.problems.length(), 3)
    assert_eq(opened.next_note, 8L)
    opened.store.save_notes(queues([note(8L, "new")]), now=2L)
    opened.store.save_notes(queues([]), now=3L)
    opened.store.save_config(
      opened.record.config.with_toggle(KeepMicWarm, false),
    )
    opened.store.close()
    assert_eq(ask(dir, "SELECT body FROM notes"), ["odd"])
    assert_eq(
      ask(
        dir, "SELECT value FROM settings WHERE key IN ('ui.appearance', 'future', 'voice.keep_mic_warm') ORDER BY key",
      ),
      ["1", "\"sepia\"", "false"],
    )
  })
}

///|
fn spoken(note_id : Int64?, raw : String) -> @core.TakeRecord {
  {
    take: 1,
    model: ParakeetEn,
    dest: IntoStack,
    heard: true,
    outcome: if note_id is Some(_) {
      Kept
    } else {
      Empty
    },
    parts: [
      { anchor: Passage("the passage"), raw, text: "final \{raw}", note_id, },
    ],
  }
}

///|
test "history: takes join their notes' events, and edits in a row are one" {
  with_dir(dir => {
    let store = open(dir).store
    store.log_take(
      spoken(Some(1L), "um raw"),
      started_at=100L,
      duration_ms=40L,
      app="Safari",
    )
    store.log_notes(Created, [1L], app="Safari", now=150L)
    store.log_notes(Edited, [1L], app="", now=160L)
    store.log_notes(Edited, [1L], app="", now=170L)
    store.log_notes(Pasted, [1L, 2L], app="Ghostty", now=180L)
    store.log_notes(Edited, [1L], app="", now=190L)
    assert_eq(
      ask(
        dir, "SELECT t.started_at || ' ' || t.duration_ms || ' ' || t.outcome || ' ' || t.app || ' ' || p.quote || ' ' || p.raw || ' ' || p.final || ' ' || group_concat(e.kind || '@' || e.at, ',' ORDER BY e.id) FROM takes t JOIN take_parts p ON p.take_id = t.id JOIN note_events e USING (note_id)",
      ),
      [
        "100 40 kept Safari the passage um raw final um raw created@150,edited@170,pasted@180,edited@190",
      ],
    )
    store.close()
    // Ids the history remembers are not used again, though the notes are gone.
    let again = open(dir)
    assert_eq(again.next_note, 3L)
    again.store.close()
  })
}

///|
test "deleting history erases its text from the files, and nothing else" {
  with_dir(dir => {
    let holds = (text : String) => {
      let needle = @utf8.encode(text)
      ["", "-wal"]
      .iter()
      .any(suffix => {
        read(@store.database_path(dir) + suffix).find(needle) is Some(_)
      })
    }
    let store = open(dir).store
    store.save_config(@core.Config::default().with_toggle(KeepHistory, true))
    store.save_notes(queues([note(1L, "queued")]), now=1L)
    for _ in 0..<200 {
      store.log_take(
        spoken(None, "a secret thing"),
        started_at=1L,
        duration_ms=1L,
        app="",
      )
    }
    store.log_notes(Created, [1L], app="", now=1L)
    assert_true(holds("a secret thing"))
    store.delete_history()
    assert_false(holds("a secret thing"))
    assert_eq(
      ask(
        dir, "SELECT (SELECT count(*) FROM takes) + (SELECT count(*) FROM take_parts) + (SELECT count(*) FROM note_events)",
      ),
      ["0"],
    )
    store.close()
    let again = open(dir)
    assert_eq(bodies(again, 0), ["queued"])
    assert_true(again.record.config.keep_history)
    again.store.close()
  })
}
