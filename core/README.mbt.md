# Sendpoint Core

Pure, platform-free state machine, configuration parser, and JSON stack
storage for Sendpoint.

## Quick start

```mbt check
///|
test "capture, edit, and commit a note" {
  let w0 = @core.World::default()
  let (w1, _) = @core.step(w0, @core.Capture(selection="let x = 1", aim=Off))
  let (w2, _) = @core.step(w1, @core.Edit("Check invariant"))
  let (w3, fx) = @core.step(w2, @core.Commit)
  assert_eq(w3.mode, @core.Idle)
  assert_eq(w3.active_stack().notes, [
    @core.Note::new(anchor=Passage("let x = 1"), body="Check invariant"),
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

## Stack storage (JSON)

```mbt check
///|
test "stack JSON round-trip" {
  let notes : Array[@core.Note] = [
    @core.Note::new(anchor=Passage("quoted line"), body="---\n_No notes yet._"),
  ]
  assert_eq(@core.parse_stack_json(@core.stack_json(notes)), Ok(notes))
}
```
