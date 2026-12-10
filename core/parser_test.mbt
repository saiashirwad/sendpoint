///|
/// Snapshot tests for Sendpoint config and markdown parsers.

///|
test "Shortcut::parse valid and invalid inputs" {
  let inputs = [
    "ctrl+cmd+n", "CMD+E", "opt+shift+space", "⌘+⌥+return", "shift+a", "a", "",
    "ctrl+unknown", "bogus+n",
  ]
  let results = inputs.map(fn(s) {
    try @core.Shortcut::parse(s) catch {
      err => "\{s} => Err(\{err})"
    } noraise {
      sc => "\{s} => \{sc.label()} (\{sc.to_toml()})"
    }
  })
  inspect(
    results.join("\n"),
    content=(
      #|ctrl+cmd+n => ⌃⌘N (ctrl+cmd+n)
      #|CMD+E => ⌘E (cmd+e)
      #|opt+shift+space => ⌥⇧Space (opt+shift+space)
      #|⌘+⌥+return => ⌥⌘↩ (opt+cmd+return)
      #|shift+a => Err(shortcut requires cmd, opt, or ctrl)
      #|a => Err(shortcut requires cmd, opt, or ctrl)
      #| => Err(empty shortcut)
      #|ctrl+unknown => Err(unknown key 'unknown')
      #|bogus+n => Err(unknown modifier 'bogus')
    ),
  )
}

///|
test "format_config and parse_config round-trip" {
  let opt_space = try! @core.Shortcut::parse("opt+space")
  let cfg = @core.Config::default()
    .set(Speak, Some(opt_space))
    .with_voice_model(Qwen3)
    .with_browser_enhanced_accessibility(false)
    .with_keep_mic_warm(false)
    .with_remove_fillers(false)
    .with_replacements([("git hub", "GitHub"), ("say \"hi\" = x", "hi")])
  let formatted = @core.format_config(cfg)
  inspect(
    formatted,
    content=(
      #|[keys]
      #|note = "ctrl+cmd+n"
      #|speak = "opt+space"
      #|paste = "ctrl+cmd+v"
      #|clear = ""
      #|point_note = "ctrl+opt+cmd+n"
      #|point_speak = "cmd+`"
      #|dictate = "right_option"
      #|dictate_tap = "paste"
      #|
      #|[voice]
      #|model = "qwen3-asr-0.6b-int8"
      #|keep_mic_warm = false
      #|remove_fillers = false
      #|
      #|[ui]
      #|appearance = "system"
      #|
      #|[browser]
      #|enhanced_accessibility = false
      #|
      #|[replacements]
      #|"git hub" = "GitHub"
      #|"say \"hi\" = x" = "hi"
      #|
    ),
  )
  let (parsed, warnings) = @core.parse_config(formatted)
  assert_eq(parsed, cfg)
  assert_true(warnings.is_empty())
}

///|
test "parse_config reads [replacements] with bare and quoted phrases" {
  let (cfg, warnings) = @core.parse_config(
    (
      #|[voice]
      #|remove_fillers = false
      #|
      #|[replacements]
      #|teh = "the"
      #|"a = b" = "c" # quoted phrases may hold '='
      #|"" = "empty"
      #|bad = unquoted
      #|
    ),
  )
  assert_false(cfg.remove_fillers)
  assert_eq(cfg.replacements, [("teh", "the"), ("a = b", "c")])
  assert_eq(warnings, [
    { line: 7, message: "empty replacement phrase", },
    { line: 8, message: "expected quoted string for 'bad'", },
  ])
  assert_true(@core.parse_config("").0.remove_fillers)
  assert_true(@core.parse_config("").0.replacements.is_empty())
}

///|
test "parse_config voice.keep_mic_warm defaults on and validates booleans" {
  assert_true(@core.parse_config("").0.keep_mic_warm)
  let (off, off_warn) = @core.parse_config("[voice]\nkeep_mic_warm = false\n")
  assert_false(off.keep_mic_warm)
  assert_true(off_warn.is_empty())
  let (bad, bad_warn) = @core.parse_config("[voice]\nkeep_mic_warm = 1\n")
  assert_true(bad.keep_mic_warm)
  assert_eq(bad_warn, [
    {
      line: 2,
      message: "expected boolean ('true' or 'false') for 'keep_mic_warm'",
    },
  ])
}

///|
test "parse_config browser.enhanced_accessibility defaults on and validates booleans" {
  let (def_cfg, def_warn) = @core.parse_config("")
  assert_true(def_cfg.browser_enhanced_accessibility)
  assert_true(def_warn.is_empty())

  let (off_cfg, off_warn) = @core.parse_config(
    (
      #|[browser]
      #|enhanced_accessibility = false # opt out of AXEnhancedUserInterface
      #|
    ),
  )
  assert_false(off_cfg.browser_enhanced_accessibility)
  assert_true(off_warn.is_empty())

  let (on_cfg, on_warn) = @core.parse_config(
    (
      #|[browser]
      #|enhanced_accessibility = true
      #|
    ),
  )
  assert_true(on_cfg.browser_enhanced_accessibility)
  assert_true(on_warn.is_empty())

  let (bad_cfg, bad_warn) = @core.parse_config(
    (
      #|[browser]
      #|enhanced_accessibility = "yes"
      #|
    ),
  )
  assert_true(bad_cfg.browser_enhanced_accessibility)
  assert_eq(bad_warn, [
    {
      line: 2,
      message: "expected boolean ('true' or 'false') for 'enhanced_accessibility'",
    },
  ])
}

///|
test "parse_config reports warnings for bad lines and lets the newest duplicate win" {
  let raw =
    #|# leading comment
    #|[keys]
    #|note = "cmd+k" # inline comment
    #|speak = "cmd+k" # newest assignment wins
    #|paste = ""
    #|bad_line_without_equals
    #|unknown_key = "foo"
    #|
    #|[stacks]
    #|2 = "Work \"Notes\""
    #|
  let (cfg, warnings) = @core.parse_config(raw)
  debug_inspect(
    (cfg.keys, cfg.voice_model, warnings),
    content=(
      #|(
      #|  <FixedArray:
      #|    [
      #|      None,
      #|      Some({ code: 40, mods: Mods(256) }),
      #|      None,
      #|      None,
      #|      Some({ code: 45, mods: Mods(6400) }),
      #|      Some({ code: 50, mods: Mods(256) }),
      #|    ]>,
      #|  ParakeetEn,
      #|  [
      #|    {
      #|      line: 4,
      #|      message: "shortcut cmd+k moved to 'speak'; cleared on 'note'",
      #|    },
      #|    { line: 6, message: "missing '=' in bad_line_without_equals" },
      #|    { line: 7, message: "unknown key 'unknown_key' in section 'keys'" },
      #|    { line: 10, message: "unknown key '2' in section 'stacks'" },
      #|  ],
      #|)
    ),
  )
}

///|
test "stack_json round-trips passages, free notes and awkward text" {
  let notes : Array[@core.Note] = [
    @core.Note::new(
      anchor=Passage("line one\n\n  indented"),
      body="thought\n\nsecond paragraph",
    ),
    @core.Note::new(body="Check alignment"),
    @core.Note::new(anchor=Passage("just a quote")),
    @core.Note::new(body="---\n\\---\n_No notes yet._\n> not a quote \"q\" \\"),
    @core.Note::new(anchor=Passage("real quote"), body="---"),
  ]
  assert_eq(@core.parse_stack_json(@core.stack_json(notes)), Ok(notes))
}

///|
test "stack_json layout" {
  inspect(
    @core.stack_json([]),
    content=(
      #|{
      #|  "version": 1,
      #|  "notes": []
      #|}
      #|
    ),
  )
  inspect(
    @core.stack_json([
      @core.Note::new(anchor=Passage("q"), body="b"),
      @core.Note::new(body="free"),
    ]),
    content=(
      #|{
      #|  "version": 1,
      #|  "notes": [
      #|    {
      #|      "anchor": {
      #|        "passage": "q"
      #|      },
      #|      "body": "b"
      #|    },
      #|    {
      #|      "anchor": "free",
      #|      "body": "free"
      #|    }
      #|  ]
      #|}
      #|
    ),
  )
}

///|
test "stack_json: a passage that looks like an element stays a passage" {
  let notes : Array[@core.Note] = [
    @core.Note::new(
      anchor=Passage(
        "Element: Helium · button \"Share\"\napp: x\nrole: button",
      ),
      body="body",
    ),
  ]
  assert_eq(@core.parse_stack_json(@core.stack_json(notes)), Ok(notes))
}

///|
test "an empty passage is a free note" {
  assert_eq(@core.Anchor::passage(""), Free)
  assert_eq(@core.Anchor::passage("x"), Passage("x"))
  let text =
    #|{"version":1,"notes":[{"anchor":{"passage":""},"body":"kept"},{"anchor":"free","body":""}]}
  assert_eq(@core.parse_stack_json(text), Ok([@core.Note::new(body="kept")]))
}

///|
test "parse_stack_json warns on unknown version and malformed files" {
  assert_true(@core.parse_stack_json("") is Err(_))
  assert_true(@core.parse_stack_json("# Queue\n\n> old markdown\n") is Err(_))
  assert_true(@core.parse_stack_json("[]") is Err(_))
  assert_true(@core.parse_stack_json("{\"version\":2,\"notes\":[]}") is Err(_))
  assert_true(@core.parse_stack_json("{\"version\":1}") is Err(_))
  assert_true(
    @core.parse_stack_json(
      "{\"version\":1,\"notes\":[{\"anchor\":\"nope\",\"body\":\"x\"}]}",
    )
    is Err(_),
  )
  assert_true(
    @core.parse_stack_json(
      "{\"version\":1,\"notes\":[{\"anchor\":{\"element\":{\"role\":\"button\"}},\"body\":\"x\"}]}",
    )
    is Err(_),
  )
  assert_eq(@core.parse_stack_json("{\"version\":1,\"notes\":[]}"), Ok([]))
}

///|
test "dictate key: defaults to right option, empty turns it off, unknown warns" {
  assert_eq(@core.Config::default().dictate, Some(@core.RightOption))
  let (off, off_warnings) = @core.parse_config("[keys]\ndictate = \"\"\n")
  assert_eq(off.dictate, None)
  assert_eq(off_warnings, [])
  let (bad, bad_warnings) = @core.parse_config(
    "[keys]\ndictate = \"left_pinky\"\n",
  )
  assert_eq(bad.dictate, Some(@core.RightOption))
  debug_inspect(
    bad_warnings,
    content=(
      #|[
      #|  {
      #|    line: 2,
      #|    message: "unknown dictate key 'left_pinky' (use \"right_option\" or \"\")",
      #|  },
      #|]
    ),
  )
  let (back, _) = @core.parse_config(@core.format_config(off))
  assert_eq(back.dictate, None)
}

///|
test "appearance: defaults to system, light and dark stick, unknown warns" {
  assert_eq(@core.Config::default().appearance, System)
  let (light, w1) = @core.parse_config("[ui]\nappearance = \"light\"\n")
  assert_eq(light.appearance, Light)
  assert_true(w1.is_empty())
  let (dark, _) = @core.parse_config("[ui]\nappearance = \"dark\"\n")
  assert_eq(dark.appearance, Dark)
  let (odd, w2) = @core.parse_config("[ui]\nappearance = \"sepia\"\n")
  assert_eq(odd.appearance, System)
  assert_eq(w2.length(), 1)
}

///|
test "VoiceModel ids are the native engine's ids and unknown ids keep the default" {
  assert_eq(@core.VoiceModel::ParakeetEn.id(), "parakeet-unified-en-0.6b-int8")
  assert_eq(@core.VoiceModel::Qwen3.id(), "qwen3-asr-0.6b-int8")
  assert_eq(@core.VoiceModel::parse("qwen3-asr-0.6b-int8"), Some(Qwen3))
  assert_eq(@core.VoiceModel::parse(""), None)
  let (cfg, warnings) = @core.parse_config(
    (
      #|[voice]
      #|model = "qwen3-asr-9b"
    ),
  )
  assert_eq(cfg.voice_model, ParakeetEn)
  assert_eq(warnings.length(), 1)
  assert_eq(warnings[0].line, 2)
}

///|
test "Config::set is newest wins and names the action it displaced" {
  let cfg = @core.Config::default()
  let sc = try! @core.Shortcut::parse("cmd+e")
  let next = cfg.set(Note, Some(sc))
  assert_eq(next.key(Note), Some(sc))
  assert_eq(next.key(Speak), None)
  assert_eq(next.holder(sc), Some(Note))
  assert_eq(next.set(Note, None).key(Note), None)
  // A file line overriding a default holder clears it silently.
  let (parsed, warnings) = @core.parse_config(
    (
      #|[keys]
      #|clear = "cmd+e"
    ),
  )
  assert_eq(parsed.key(Clear), Some(sc))
  assert_eq(parsed.key(Speak), None)
  assert_eq(warnings, [])
  // Two lines of the same file clashing do warn.
  let (parsed, warnings) = @core.parse_config(
    (
      #|[keys]
      #|speak = "cmd+e"
      #|clear = "cmd+e"
    ),
  )
  assert_eq(parsed.key(Clear), Some(sc))
  assert_eq(parsed.key(Speak), None)
  assert_eq(warnings, [
    { line: 3, message: "shortcut cmd+e moved to 'clear'; cleared on 'speak'", },
  ])
}

///|
test "a written config parses back without warnings" {
  let sc = @core.Shortcut::parse("cmd+e")
  let cfg = @core.Config::default().set(Note, Some(sc)).set(Speak, None)
  let (back, warnings) = @core.parse_config(@core.format_config(cfg))
  assert_eq(warnings, [])
  assert_eq(back.keys, cfg.keys)
}

///|
test "dictate tap: defaults to paste, keep parses, unknown warns" {
  assert_eq(@core.Config::default().dictate_tap, @core.TapPastes)
  let (keep, warnings) = @core.parse_config("[keys]\ndictate_tap = \"keep\"\n")
  assert_eq(keep.dictate_tap, @core.TapKeeps)
  assert_eq(warnings, [])
  let (bad, bad_warnings) = @core.parse_config(
    "[keys]\ndictate_tap = \"later\"\n",
  )
  assert_eq(bad.dictate_tap, @core.TapPastes)
  assert_eq(bad_warnings.length(), 1)
  let (back, _) = @core.parse_config(@core.format_config(keep))
  assert_eq(back.dictate_tap, @core.TapKeeps)
}
