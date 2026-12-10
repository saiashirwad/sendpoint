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
test "prop: config format and parse round-trip" {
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
      .with_browser_enhanced_accessibility(flag)
      .with_keep_mic_warm(!flag)
      .with_remove_fillers(flag)
      .with_replacements(
        FixedArray::from_array(
          raw_replacements.map(fn(r) { (safe_text(r.0), r.1) })[:],
        ),
      )
    let (parsed, warnings) = @core.parse_config(@core.format_config(cfg))
    parsed == cfg && warnings.is_empty()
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
test "prop: stack_json lossless round-trip" {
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
    @core.parse_stack_json(@core.stack_json(notes)) == Ok(notes)
  })
}

///|
fn gen_event(tag : Int32, text : String, n : Int32) -> @core.Event {
  let id = @core.StackId::all()[pos_mod(n, @core.stack_count)]
  match pos_mod(tag, 32) {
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
    25 =>
      @core.DictateDown(
        selection=text,
        now_ms=n.to_int64(),
        target_editable=n % 2 == 0,
      )
    26 => @core.DictateUp(now_ms=n.to_int64())
    27 => @core.DictateAbort
    28 => @core.PointMark(aim=Seeking, frame=n % 1000)
    29 => @core.Reselect(selection=text, frame=n % 1000)
    30 => @core.SpeakDown(selection="", now_ms=n.to_int64(), aim=Seeking)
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
