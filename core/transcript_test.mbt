///|
/// Tests for transcript cleanup in `transcript.mbt`.

///|
fn clean(
  text : String,
  heard~ : Bool = true,
  config~ : @core.Config = @core.Config::default(),
) -> String {
  @core.transcript_text(text, heard~, config)
}

///|
test "silence phrases drop only when no speech was heard" {
  for text in ["Thank you.", "thank you", "Okay.", "OK!", "Bye-bye.", "You"] {
    assert_eq(clean(text, heard=false), "")
  }
  assert_eq(clean("Okay.", heard=true), "Okay.")
  // Only the whole text: a real sentence with the phrase in it stays.
  assert_eq(
    clean("Thank you for the review.", heard=false),
    "Thank you for the review.",
  )
  assert_eq(clean("  Hello.  ", heard=false), "Hello.")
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
  let qwen = cfg.with_voice_model(Qwen3)
  assert_eq(
    clean("Er kommt um acht. i sendpoint", config=qwen),
    "Er kommt um acht. i Sendpoint",
  )
}
