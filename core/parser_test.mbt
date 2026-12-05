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
    .with_name(0, "Inbox")
    .with_key(1, Some(opt_space))
  let cfg2 = { ..cfg, voice_model: "qwen3-asr-0.6b-int8", }
  let formatted = @core.format_config(cfg2)
  inspect(
    formatted,
    content=(
      #|[keys]
      #|note = "ctrl+cmd+n"
      #|speak = "opt+space"
      #|paste = "ctrl+cmd+v"
      #|annotate = "shift+cmd+s"
      #|clear = "ctrl+cmd+delete"
      #|
      #|[voice]
      #|model = "qwen3-asr-0.6b-int8"
      #|
      #|[stacks]
      #|1 = "Inbox"
      #|2 = "Ideas"
      #|3 = "Questions"
      #|4 = "Scratch"
      #|
    ),
  )
  let (parsed, warnings) = @core.parse_config(formatted)
  assert_eq(parsed, cfg2)
  assert_true(warnings.is_empty())
}

///|
test "parse_config reports warnings for bad lines, unknown keys, and duplicates" {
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
    (cfg.keys, cfg.names, cfg.voice_model, warnings),
    content=(
      #|(
      #|  <FixedArray:
      #|    [
      #|      Some({ code: 40, mods: Mods(256) }),
      #|      None,
      #|      None,
      #|      Some({ code: 1, mods: Mods(768) }),
      #|      Some({ code: 51, mods: Mods(4352) }),
      #|    ]>,
      #|  <FixedArray:
      #|    ["Reading notes", "Work \"Notes\"", "Questions", "Scratch"]>,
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
test "stack_document and parse_stack_document_full round-trip" {
  let notes : Array[@core.Note] = [
    { quote: "line one\n\n  indented", body: "thought\n\nsecond paragraph", },
    { quote: "", body: "just a body", },
    { quote: "just a quote", body: "", },
  ]
  let doc = @core.stack_document(name="Ideas", notes~, prompt="Line 1\nLine 2")
  inspect(
    doc,
    content=(
      #|# Ideas
      #|<!-- sendpoint-prompt: Line 1\nLine 2 -->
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
      #|just a body
      #|
      #|---
      #|
      #|> just a quote
      #|
    ),
  )
  let (p, parsed) = @core.parse_stack_document_full(doc)
  assert_eq(p, "Line 1\nLine 2")
  assert_eq(parsed, notes)
}

///|
test "stack_document lossless round-trip for --- placeholder and leading >" {
  let notes : Array[@core.Note] = [
    { quote: "", body: "---\n\\---\n_No notes yet._", },
    { quote: "", body: "_No notes yet._", },
    { quote: "", body: "> not a quote\nsecond line", },
    { quote: "real quote", body: "---", },
  ]
  let prompt = "Check --> edge case\nLine 2"
  let doc = @core.stack_document(name="Edge", notes~, prompt~)
  inspect(
    doc,
    content=(
      #|# Edge
      #|<!-- sendpoint-prompt: Check --\> edge case\nLine 2 -->
      #|
      #|\---
      #|\\---
      #|\_No notes yet._
      #|
      #|---
      #|
      #|\_No notes yet._
      #|
      #|---
      #|
      #|\> not a quote
      #|second line
      #|
      #|---
      #|
      #|> real quote
      #|
      #|\---
      #|
    ),
  )
  let (p, parsed) = @core.parse_stack_document_full(doc)
  assert_eq(p, prompt)
  assert_eq(parsed, notes)
}

///|
test "parse_stack_document_full reads legacy unescaped files" {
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
    #|second note
    #|
  let (p, parsed) = @core.parse_stack_document_full(legacy)
  debug_inspect(
    (p, parsed),
    content=(
      #|(
      #|  "Keep it short",
      #|  [
      #|    { quote: "quoted line", body: "body text" },
      #|    { quote: "", body: "second note" },
      #|  ],
      #|)
    ),
  )
}

///|
test "stack_document empty stack" {
  let doc = @core.stack_document(name="Scratch", notes=[])
  inspect(
    doc,
    content=(
      #|# Scratch
      #|
      #|_No notes yet._
      #|
    ),
  )
  let (p, parsed) = @core.parse_stack_document_full(doc)
  assert_eq(p, "")
  assert_eq(parsed, [])
}
