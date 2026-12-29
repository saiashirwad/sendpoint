///|
/// Tests for transcript cleanup in `transcript.mbt`.

///|
fn clean(
  text : String,
  config~ : @core.Config = @core.Config::default(),
) -> String {
  @core.transcript_text(text, heard=true, config)
}

///|
test "transcript cleanup: English models clean up, Qwen keeps the words" {
  let cfg = @core.Config::default().with_replacements([
    ("sendpoint", "Sendpoint"),
  ])
  assert_eq(
    clean("Um, so i think, uh, sendpoint ships. it works.", config=cfg),
    "So I think, Sendpoint ships. It works.",
  )
  assert_eq(
    clean("Um, i think.", config=cfg.with_toggle(RemoveFillers, false)),
    "Um, I think.",
  )
  // A short answer that was really spoken stays.
  assert_eq(clean("Okay."), "Okay.")
  let qwen = cfg.with_voice_model(Qwen3)
  assert_eq(
    clean("Er kommt um acht. i sendpoint", config=qwen),
    "Er kommt um acht. i Sendpoint",
  )
}
