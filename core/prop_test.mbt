///|
/// Property-based tests using moonbitlang/core/quickcheck.

///|
fn safe_text(raw : String) -> String {
  let buf = StringBuilder()
  for ch in raw {
    if (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == ' ' {
      buf.write_char(ch)
    }
  }
  let s = @core.trimmed(buf.to_string())
  if s.is_empty() {
    "x"
  } else {
    s
  }
}

///|
fn pos_mod(x : Int32, m : Int32) -> Int32 {
  let r = x % m
  if r < 0 {
    r + m
  } else {
    r
  }
}

///|
test "prop: settings rows round-trip, in any order" {
  @quickcheck.check(fn(
    input : (String, Int32, Int32, Bool, Array[(String, String)]),
  ) -> Bool {
    let (raw_model, k_idx_raw, mod_bits_raw, flag, raw_replacements) = input
    let model : @core.VoiceModel = if raw_model.length() % 2 == 0 {
      ParakeetEn
    } else {
      Qwen3
    }
    let all_keys = @core.Key::all()
    let k_idx = pos_mod(k_idx_raw, all_keys.length())
    let mods = match pos_mod(mod_bits_raw, 4) {
      0 => @core.Mods::cmd()
      1 => @core.Mods::ctrl() | @core.Mods::cmd()
      2 => @core.Mods::opt()
      _ => @core.Mods::ctrl() | @core.Mods::shift()
    }
    let sc : @core.Shortcut = { code: all_keys[k_idx].code, mods, }
    let cfg = @core.Config::default()
      .set(Speak, None)
      .set(Paste, None)
      .set(Clear, None)
      .set(PointNote, None)
      .set(Note, Some(sc))
      .with_voice_model(model)
      .with_toggle(BrowserAccessibility, flag)
      .with_toggle(KeepMicWarm, !flag)
      .with_toggle(RemoveFillers, flag)
      .with_toggle(KeepHistory, !flag)
      .with_replacements(
        FixedArray::from_array(
          raw_replacements.map(fn(r) { (safe_text(r.0), r.1) })[:],
        ),
      )
    // Stored as JSON text, and read back in whatever order the rows come.
    let rows = cfg.rows()
    if flag {
      rows.rev_in_place()
    }
    let mut back : @core.Config? = Some(@core.Config::default())
    for row in rows {
      let value = @json.parse(row.1.stringify()) catch { _ => Json::null() }
      back = back.bind(c => c.with_row(row.0, value))
    }
    back == Some(cfg)
  })
}

///|
fn tricky_text(seed : Int32, s : String) -> String {
  match pos_mod(seed, 5) {
    0 => "---"
    1 => "Element: \{safe_text(s)}"
    2 => "> quoted-looking \{safe_text(s)}"
    3 => "\"\\\n\{s}"
    _ => safe_text(s)
  }
}

///|
test "prop: note columns round-trip" {
  let button : @core.ElementAnchor = {
    app: "App",
    role: "button",
    label: "Share",
    help: "",
    window: "Main",
    page: "",
    link: "",
    file: "",
    dom: "#a .b",
    frame: { x: 1.5, y: 2.0, w: 30.0, h: 12.25, },
  }
  @quickcheck.check(fn(
    raw_notes : Array[(Int32, String, Int32, String)],
  ) -> Bool {
    let notes : Array[@core.Note] = []
    for item in raw_notes {
      let (a_tag, a_raw, b_tag, b_raw) = item
      let body = tricky_text(b_tag, b_raw)
      let note = match pos_mod(a_tag, 4) {
        0 => @core.Note::new(body="x\{body}")
        1 =>
          @core.Note::new(
            anchor=Passage("p\{tricky_text(a_tag, a_raw)}"),
            body~,
          )
        2 => @core.Note::new(anchor=Element(button), body~)
        _ => @core.Note::new(anchor=Passage("only \{a_raw}"))
      }
      notes.push(note)
    }
    notes.iter().all(n => n.anchor.columns().anchor() == Some(n.anchor))
  })
}

///|
fn gen_event(tag : Int32, text : String, n : Int32) -> @core.Event {
  let id = @core.StackId::all()[pos_mod(n, @core.stack_count)]
  match pos_mod(tag, 28) {
    0 => @core.Capture(selection=text, aim=Off)
    1 => @core.SpeakDown(selection=text, now_ms=n.to_int64(), aim=Off)
    2 => @core.Quoted(text)
    3 => @core.SpeakUp(now_ms=n.to_int64())
    4 => @core.SpeakStopNow
    5 => @core.Final(take=pos_mod(n, 5), heard=n % 2 == 0, [text])
    6 => @core.Edit(text)
    7 => @core.DetachExcerpt
    8 => @core.ReattachExcerpt
    9 => @core.Commit
    10 => @core.Cancel
    11 => @core.Select(id)
    12 => @core.ToggleDrawer
    13 => @core.ToggleSettings
    14 => @core.CloseOverlay
    15 => @core.EditNote(index=pos_mod(n, 5) - 1, body=text)
    16 => @core.DeleteNote(index=pos_mod(n, 5) - 1)
    17 => @core.DetachNoteExcerpt(index=pos_mod(n, 5) - 1)
    18 => @core.DeleteNote(index=pos_mod(n, 5) - 1)
    19 => @core.Paste(target_editable=n % 2 == 0)
    20 => @core.UndoPaste
    21 => @core.Clear
    22 => @core.EditVoicePreview
    23 => @core.DiscardVoicePreview
    24 => @core.MeterTick(0.5)
    25 => @core.PasteSent(pos_mod(n, 5))
    26 => @core.PasteRefused(pos_mod(n, 5), FocusChanged)
    _ =>
      @core.VoiceChanged(if n % 2 == 0 { @core.Ready } else { @core.Preparing })
  }
}

///|
test "prop: no event sequence panics" {
  @quickcheck.check(fn(steps : Array[(Int32, String, Int32)]) -> Bool {
    let mut w = @core.World::default()
    for s in steps {
      let ev = gen_event(s.0, s.1, s.2)
      let (next_w, _) = @core.step(w, ev)
      w = next_w
    }
    w.active.index() >= 0 && w.active.index() < @core.stack_count
  })
}

///|
test "prop: replacements survive editing as text" {
  @quickcheck.check(fn(raw : Array[(String, String)]) -> Bool {
    let pairs = raw.map(r => (if r.0.is_empty() { "x" } else { r.0 }, r.1))
    let replacements = FixedArray::from_array(pairs[:])
    @core.parse_replacements(@core.replacements_text(replacements)) ==
    Ok(replacements)
  })
}

///|
/// Every queued note's id, and the id of one reopened in the draft.
fn held_ids(w : @core.World) -> Array[Int64] {
  let out : Array[Int64] = []
  for stack in w.persisted_stacks() {
    for n in stack.notes {
      out.push(n.id)
    }
  }
  if w.mode.draft() is Some(d) && d.note_id != 0L {
    out.push(d.note_id)
  }
  out.sort()
  out
}

///|
test "prop: note events account for every note, and no id is used twice" {
  @quickcheck.check(fn(steps : Array[(Int32, String, Int32)]) -> Bool {
    let mut w = @core.step(
        { ..@core.World::default(), voice: Ready, },
        @core.SetToggle(KeepHistory, true),
      ).0
    let live : Map[Int64, Unit] = Map([])
    let seen : Map[Int64, Unit] = Map([])
    for s in steps {
      let (next_w, effects) = @core.step(w, gen_event(s.0, s.1, s.2))
      w = next_w
      for eff in effects {
        guard eff is LogNotes(kind, ids) else { continue }
        for id in ids {
          match kind {
            Created => {
              guard !seen.contains(id) else { return false }
              seen[id] = ()
              live[id] = ()
            }
            Undone => live[id] = ()
            Pasted | Cleared | Deleted => {
              guard live.contains(id) else { return false }
              live.remove(id)
            }
            Edited | Copied => if !live.contains(id) { return false }
          }
        }
      }
      let ids = live.keys().collect()
      ids.sort()
      guard ids == held_ids(w) else { return false }
    }
    true
  })
}

///|
test "prop: history never changes what the app does" {
  @quickcheck.check(fn(steps : Array[(Int32, String, Int32)]) -> Bool {
    let mut off = @core.World::default()
    let mut on = @core.step(off, @core.SetToggle(KeepHistory, true)).0
    for s in steps {
      let event = gen_event(s.0, s.1, s.2)
      let (next_off, fx_off) = @core.step(off, event)
      let (next_on, fx_on) = @core.step(on, event)
      off = next_off
      on = next_on
      let plain = fx_on.filter(f => !(f is (LogTake(_) | LogNotes(_, _))))
      guard plain == fx_off &&
        on.mode == off.mode &&
        on.record.stacks == off.record.stacks else {
        return false
      }
    }
    true
  })
}
