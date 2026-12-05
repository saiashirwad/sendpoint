# Sendpoint Core

Pure, platform-free state machine, configuration parser, and lossless Markdown
stack persistence for Sendpoint.

## Quick start

```mbt check
///|
test "capture, edit, and commit a note" {
  let w0 = @core.World::default()
  let (w1, _) = @core.step(w0, @core.Capture(selection="let x = 1"))
  let (w2, _) = @core.step(w1, @core.Edit("Check invariant"))
  let (w3, fx) = @core.step(w2, @core.Commit)
  assert_eq(w3.mode, @core.Idle)
  assert_eq(w3.active_stack().notes, [
    { quote: "let x = 1", body: "Check invariant", },
  ])
  assert_eq(fx, [@core.Save])
}
```

## Typed shortcuts and config

```mbt check
///|
test "parse shortcut and round-trip config" {
  let sc = @core.Shortcut::parse("ctrl+cmd+n")
  assert_eq(sc.label(), "⌃⌘N")
  assert_eq(sc.to_toml(), "ctrl+cmd+n")
  let cfg = @core.Config::default()
  let (parsed, warnings) = @core.parse_config(@core.format_config(cfg))
  assert_eq(parsed, cfg)
  assert_true(warnings.is_empty())
}
```

## Lossless Markdown stack storage

```mbt check
///|
test "lossless stack document round-trip" {
  let notes : Array[@core.Note] = [
    { quote: "quoted line", body: "---\n_No notes yet._", },
  ]
  let doc = @core.stack_document(name="Ideas", notes~, prompt="Review:")
  let (prompt, parsed) = @core.parse_stack_document_full(doc)
  assert_eq(prompt, "Review:")
  assert_eq(parsed, notes)
}
```
