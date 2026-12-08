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
    .with_key(1, Some(opt_space))
    .with_voice_model("qwen3-asr-0.6b-int8")
    .with_browser_enhanced_accessibility(false)
  let formatted = @core.format_config(cfg)
  inspect(
    formatted,
    content=(
      #|[keys]
      #|note = "ctrl+cmd+n"
      #|speak = "opt+space"
      #|paste = "ctrl+cmd+v"
      #|annotate = "shift+cmd+s"
      #|clear = ""
      #|
      #|[voice]
      #|model = "qwen3-asr-0.6b-int8"
      #|
      #|[browser]
      #|enhanced_accessibility = false
      #|
    ),
  )
  let (parsed, warnings) = @core.parse_config(formatted)
  assert_eq(parsed, cfg)
  assert_true(warnings.is_empty())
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
test "parse_config ignores legacy stacks and reports warnings for bad lines and duplicates" {
  let raw =
    #|# leading comment
    #|[keys]
    #|note = "cmd+k" # inline comment
    #|speak = "cmd+k" # duplicate should be cleared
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
      #|      Some({ code: 40, mods: Mods(256) }),
      #|      None,
      #|      None,
      #|      Some({ code: 1, mods: Mods(768) }),
      #|      None,
      #|    ]>,
      #|  "parakeet-unified-en-0.6b-int8",
      #|  [
      #|    { line: 6, message: "missing '=' in bad_line_without_equals" },
      #|    { line: 7, message: "unknown key 'unknown_key' in section 'keys'" },
      #|    { line: 0, message: "duplicate shortcut cmd+k cleared on speak" },
      #|  ],
      #|)
    ),
  )
}

///|
test "stack_document and parse_stack_document round-trip with typed frames" {
  let notes : Array[@core.Note] = [
    @core.Note::new(
      quote="line one\n\n  indented",
      body="thought\n\nsecond paragraph",
    ),
    @core.Note::new(
      body="Check alignment",
      frames=[
        @core.Frame::new(path="/tmp/f1.png", elapsed="0:00", label="start"),
        @core.Frame::new(path="/tmp/f2.png", elapsed="0:02", label="marked"),
      ],
      contact_sheet="/tmp/sheet.png",
    ),
    @core.Note::new(quote="just a quote"),
  ]
  let doc = @core.stack_document(name="Queue", notes~)
  inspect(
    doc,
    content=(
      #|# Queue
      #|
      #|> line one
      #|>
      #|>   indented
      #|
      #|thought
      #|
      #|second paragraph
      #|
      #|---
      #|
      #|Check alignment
      #|
      #|Contact sheet: /tmp/sheet.png
      #|- #1 (0:00) [start] — /tmp/f1.png
      #|- #2 (0:02) [marked] — /tmp/f2.png
      #|
      #|---
      #|
      #|> just a quote
      #|
    ),
  )
  let parsed = @core.parse_stack_document(doc)
  assert_eq(parsed, notes)
}

///|
test "stack_document lossless round-trip for --- placeholder and leading >" {
  let notes : Array[@core.Note] = [
    @core.Note::new(body="---\n\\---\n_No notes yet._"),
    @core.Note::new(body="_No notes yet._"),
    @core.Note::new(body="> not a quote\nsecond line"),
    @core.Note::new(quote="real quote", body="---"),
  ]
  let doc = @core.stack_document(name="Queue", notes~)
  let parsed = @core.parse_stack_document(doc)
  assert_eq(parsed, notes)
}

///|
test "parse_stack_document migrates legacy prompt comments and image markers" {
  let legacy =
    #|# Reading notes
    #|<!-- sendpoint-prompt: Keep it short -->
    #|
    #|> quoted line
    #|
    #|body text
    #|
    #|---
    #|
    #|Fix padding
    #|
    #|![Annotation](/tmp/shot.png)
    #|
  let parsed = @core.parse_stack_document(legacy)
  assert_eq(parsed, [
    @core.Note::new(quote="quoted line", body="body text"),
    @core.Note::new(body="Fix padding", frames=[
      @core.Frame::new(path="/tmp/shot.png"),
    ]),
  ])
}

///|
test "stack_document empty queue" {
  let doc = @core.stack_document(name="Queue", notes=[])
  inspect(
    doc,
    content=(
      #|# Queue
      #|
      #|_No notes yet._
      #|
    ),
  )
  let parsed = @core.parse_stack_document(doc)
  assert_eq(parsed, [])
}
