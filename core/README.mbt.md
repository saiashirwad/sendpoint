# Sendpoint Core

Pure, platform-free state machine, settings, and the column forms of notes
and settings for Sendpoint. The database itself is `macos/store`.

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
    @core.Note::new(id=1L, anchor=Passage("let x = 1"), body="Check invariant"),
  ])
  assert_eq(fx, [@core.Save])
}
```

## Typed shortcuts and settings

```mbt check
///|
test "parse a shortcut and round-trip the settings rows" {
  let sc = @core.Shortcut::parse("ctrl+cmd+n")
  assert_eq(sc.label(), "⌃⌘N")
  assert_eq(sc.to_text(), "ctrl+cmd+n")
  let cfg = @core.Config::default().with_toggle(RemoveFillers, false)
  let mut back = @core.Config::default()
  for row in cfg.rows() {
    back = back.with_row(row.0, row.1).unwrap()
  }
  assert_eq(back, cfg)
}
```

## Note columns

```mbt check
///|
test "an anchor and its columns" {
  let anchor : @core.Anchor = Passage("quoted line")
  assert_eq(anchor.columns().kind, "passage")
  assert_eq(anchor.columns().anchor(), Some(anchor))
}
```
