///|
/// Property-based tests using moonbitlang/core/quickcheck.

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
      .with_replacements(FixedArray::from_array(raw_replacements[:]))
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
fn gen_event(tag : Int32, text : String, n : Int32) -> @core.Event {
  let id = @core.StackId::all()[pos_mod(n, @core.stack_count)]
  match pos_mod(tag, 21) {
    0 => @core.Capture(selection=text, aim=Off)
    1 => @core.SpeakDown(selection=text, now_ms=n.to_int64(), aim=Off)
    2 => @core.Quoted(text)
    3 => @core.SpeakUp(now_ms=n.to_int64())
    4 => @core.Final(take=pos_mod(n, 5), heard=n % 2 == 0, [text])
    5 => @core.Edit(text)
    6 => @core.Commit
    7 => @core.Cancel
    8 => @core.Select(id)
    9 => @core.ToggleDrawer
    10 => @core.ToggleSettings
    11 => @core.EditNote(index=pos_mod(n, 5) - 1, body=text)
    12 => @core.DeleteNote(index=pos_mod(n, 5) - 1)
    13 => @core.Paste(target_editable=n % 2 == 0)
    14 => @core.UndoPaste
    15 => @core.Clear
    16 => @core.EditVoicePreview
    17 => @core.MeterTick(0.5)
    18 => @core.PasteSent(pos_mod(n, 5))
    19 => @core.PasteRefused(pos_mod(n, 5), FocusChanged)
    _ =>
      @core.VoiceChanged(if n % 2 == 0 { @core.Ready } else { @core.Preparing })
  }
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
