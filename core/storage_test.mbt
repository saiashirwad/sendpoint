///|
/// The column forms of notes and settings, and the replacements editor's text.

///|
test "settings rows: one per setting, history off by default" {
  let rows = @core.Config::default().rows()
  inspect(
    rows.map(r => "\{r.0} \{r.1.stringify()}").join("\n"),
    content=(
      #|keys.note "ctrl+cmd+n"
      #|keys.speak "cmd+e"
      #|keys.paste "ctrl+cmd+v"
      #|keys.clear null
      #|keys.point_note "ctrl+opt+cmd+n"
      #|keys.point_speak "cmd+`"
      #|keys.dictate "right_option"
      #|voice.model "parakeet-unified-en-0.6b-int8"
      #|voice.replacements []
      #|ui.appearance "system"
      #|voice.keep_mic_warm true
      #|voice.remove_fillers true
      #|browser.enhanced_accessibility true
      #|history.keep false
    ),
  )
}

///|
test "with_row refuses unknown keys and values that do not fit" {
  let cfg = @core.Config::default()
  let bad : Array[(String, Json)] = [
    ("keys.nope", Json::null()),
    ("keys.note", "n"),
    ("keys.note", true),
    ("keys.dictate", "left_pinky"),
    ("voice.model", "qwen3-asr-9b"),
    ("voice.keep_mic_warm", "yes"),
    ("voice.replacements", [["only one"]]),
    ("ui.appearance", "sepia"),
    ("history.keep", 1),
    ("future.setting", true),
  ]
  for row in bad {
    assert_true(cfg.with_row(row.0, row.1) is None)
  }
}

///|
test "a stored shortcut takes a default away from another action" {
  let sc = @core.Shortcut::parse("cmd+e")
  let cfg = @core.Config::default().with_row("keys.clear", "cmd+e").unwrap()
  assert_eq(cfg.key(Clear), Some(sc))
  assert_eq(cfg.key(Speak), None)
}

///|
test "anchor columns the app never writes are refused" {
  let bad : Array[@core.AnchorColumns] = [
    { kind: "passage", quote: None, element: None, },
    { kind: "element", quote: None, element: None, },
    { kind: "element", quote: None, element: Some("{not json"), },
    { kind: "element", quote: None, element: Some("{\"role\":\"\"}"), },
    { kind: "page", quote: Some("q"), element: None, },
  ]
  for columns in bad {
    assert_true(columns.anchor() is None)
  }
}

///|
test "replacements as editable text" {
  let replacements : FixedArray[(String, String)] = [
    ("git hub", "GitHub"),
    ("a = b", "say \"hi\""),
    ("um ok", ""),
    (" 🚀 ship", "🚢"),
  ]
  let text = @core.replacements_text(replacements)
  inspect(
    text,
    content=(
      #|git hub = GitHub
      #|"a = b" = "say \"hi\""
      #|um ok = ""
      #|" 🚀 ship" = 🚢
    ),
  )
  assert_eq(@core.parse_replacements(text), Ok(replacements))
  assert_eq(
    @core.parse_replacements("\n  teh=the  \n\numm =\n"),
    Ok([("teh", "the"), ("umm", "")]),
  )
  assert_eq(@core.parse_replacements(""), Ok([]))
  assert_eq(
    @core.parse_replacements("teh = the\nno equals"),
    Err("Line 2: write it as heard = written"),
  )
  assert_eq(
    @core.parse_replacements("= the"),
    Err("Line 1: nothing before the ="),
  )
  for line in ["teh = \"the", "x = \"b\" and \"c\"", "x = \"the\\\""] {
    assert_eq(
      @core.parse_replacements(line),
      Err("Line 1: put a quoted text in one pair of quotes"),
    )
  }
}

///|
test "an empty passage is a free note" {
  assert_eq(@core.Anchor::passage(""), Free)
  assert_eq(@core.Anchor::passage("x"), Passage("x"))
}

///|
test "Config::set is newest wins and clears the action it displaced" {
  let sc = @core.Shortcut::parse("cmd+e")
  let next = @core.Config::default().set(Note, Some(sc))
  assert_eq(next.key(Note), Some(sc))
  assert_eq(next.key(Speak), None)
  assert_eq(next.set(Note, None).key(Note), None)
}
