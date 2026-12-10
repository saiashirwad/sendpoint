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
test "fillers leave with their commas and spaces" {
  assert_eq(@core.remove_fillers("So, um, we should go."), "So, we should go.")
  assert_eq(
    @core.remove_fillers("I think uh we should go."),
    "I think we should go.",
  )
  assert_eq(@core.remove_fillers("I think, um."), "I think.")
  assert_eq(@core.remove_fillers("Well umm... maybe"), "Well maybe")
  assert_eq(@core.remove_fillers("It was, er, erm, fine"), "It was, fine")
  assert_eq(@core.remove_fillers("Done, uh"), "Done")
  assert_eq(@core.remove_fillers("(um, aside)"), "(aside)")
  assert_eq(@core.remove_fillers("Well uh\u{2026} maybe"), "Well maybe")
}

///|
test "a filler that started a sentence hands on its capital" {
  assert_eq(@core.remove_fillers("Um, so I think"), "So I think")
  assert_eq(
    @core.remove_fillers("Hello. Uh, we left. Ah. Then"),
    "Hello. We left. Then",
  )
  assert_eq(@core.remove_fillers("Uh, um, okay"), "Okay")
}

///|
test "filler removal keeps line breaks and other words" {
  assert_eq(
    @core.remove_fillers("First line.\nUm, second"),
    "First line.\nSecond",
  )
  assert_eq(@core.remove_fillers("one um\ntwo"), "one\ntwo")
  for
    text in [
      "The umbrella is ahead of the error.", "Uhura said uh-huh.", "Take him to the ER.",
      "UM is a university.", "drum, Ahab, ermine", "Plain text, nothing to do.",
      "",
    ] {
    assert_eq(@core.remove_fillers(text), text)
  }
}

///|
test "english casing: pronoun i and sentence starts" {
  assert_eq(
    @core.english_casing("i think i'm right, and i\u{2019}ll say so."),
    "I think I'm right, and I\u{2019}ll say so.",
  )
  assert_eq(
    @core.english_casing("done. next up? yes! ok"),
    "done. Next up? Yes! Ok",
  )
  assert_eq(
    @core.english_casing("he said \"no.\" then left"),
    "he said \"no.\" Then left",
  )
  // Not the pronoun, and not a sentence end.
  for
    text in [
      "a[i] and i++", "pi is 3.14 now", "e.g. this one", "use vs. code", "wait... what",
      "see example.com today", "iOS and imac",
    ] {
    assert_eq(@core.english_casing(text), text)
  }
}

///|
test "replacements match whole words ignoring case, longest first" {
  let rules : FixedArray[(String, String)] = [
    ("git hub", "GitHub"),
    ("hub", "HUB"),
    ("teh", "the"),
    ("c++", "C++"),
  ]
  assert_eq(
    @core.apply_replacements(
      "Git Hub and the hub, teh end. Tehran stays", rules,
    ),
    "GitHub and the HUB, the end. Tehran stays",
  )
  assert_eq(@core.apply_replacements("I like c++!", rules), "I like C++!")
  assert_eq(@core.apply_replacements("unchanged", []), "unchanged")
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
    clean("Um, i think.", config=cfg.with_remove_fillers(false)),
    "Um, I think.",
  )
  let qwen = cfg.with_voice_model("qwen3-asr-0.6b-int8")
  assert_eq(
    clean("Er kommt um acht. i sendpoint", config=qwen),
    "Er kommt um acht. i Sendpoint",
  )
}
