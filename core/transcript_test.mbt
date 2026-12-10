///|
/// Tests for transcript cleanup in `transcript.mbt`.

///|
test "silence phrases drop only when no speech was heard" {
  for text in ["Thank you.", "thank you", "Okay.", "OK!", "Bye-bye.", "You"] {
    assert_eq(@core.transcript_text(text, heard=false), "")
  }
  assert_eq(@core.transcript_text("Okay.", heard=true), "Okay.")
  // Only the whole text: a real sentence with the phrase in it stays.
  assert_eq(
    @core.transcript_text("Thank you for the review.", heard=false),
    "Thank you for the review.",
  )
  assert_eq(@core.transcript_text("  Hello.  ", heard=false), "Hello.")
}
