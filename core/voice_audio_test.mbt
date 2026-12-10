///|
/// Tests for the adaptive release tail in `voice_audio.mbt`.

///|
/// Frame levels: room noise at -80 dBFS with speech (-20 dBFS) in `[from, to)`.
fn levels(n : Int32, speech : Array[(Int32, Int32)]) -> Array[Double] {
  Array::makei(n, fn(i) {
    if speech.iter().any(fn(r) { i >= r.0 && i < r.1 }) {
      -20.0
    } else {
      -80.0
    }
  })
}

///|
fn tail(
  ls : Array[Double],
  press~ : Int32 = 0,
  release~ : Int32,
  waited_ms~ : Int32 = 0,
) -> Int32? {
  @core.release_tail_frames(ls[:], press~, release~, waited_ms~)
}

///|
test "release tail: silence keeps the 200 ms base once it arrives" {
  assert_eq(tail(levels(13, []), release=4), None)
  assert_eq(tail(levels(14, []), release=4), Some(10))
}

///|
test "release tail: a stalled microphone finishes with the bound after the grace" {
  let ls = levels(8, [])
  assert_eq(tail(ls, release=4, waited_ms=299), None)
  assert_eq(tail(ls, release=4, waited_ms=300), Some(10))
}

///|
test "release tail: speech running past the release grows the tail until quiet" {
  // Speech from frame 20 to 70, released at 50: 8 quiet frames end at 78.
  let speech = [(20, 70)]
  assert_eq(tail(levels(75, speech), release=50), None)
  assert_eq(tail(levels(78, speech), release=50), Some(28))
  // Without the quiet arriving, the grown wait ends at 600 ms plus grace.
  assert_eq(tail(levels(75, speech), release=50, waited_ms=699), None)
  assert_eq(tail(levels(75, speech), release=50, waited_ms=700), Some(30))
}

///|
test "release tail: never longer than 600 ms" {
  assert_eq(tail(levels(81, [(20, 120)]), release=50), Some(30))
}

///|
test "release tail: verified quiet before and after the release shortens it" {
  // Speech ends 10 frames before the release: the tail shrinks to 40 ms.
  let speech = [(20, 40)]
  assert_eq(tail(levels(52, speech), release=50), None)
  assert_eq(tail(levels(53, speech), release=50), Some(2))
  // 4 quiet frames before the release take 80 ms off the 200 ms tail.
  assert_eq(tail(levels(57, [(20, 46)]), release=50), Some(6))
}

///|
test "release tail: no shortening without enough audio or with renewed energy" {
  let speech = [(20, 40)]
  // Fewer than 250 ms since the press.
  assert_eq(tail(levels(60, speech), press=40, release=50), Some(10))
  // Sound right after the release.
  assert_eq(tail(levels(60, [(20, 40), (51, 52)]), release=50), Some(10))
  // Never heard speech at all: quiet is not evidence of a finished phrase.
  assert_eq(tail(levels(53, []), release=50), None)
}

///|
test "release tail: a click at the release does not grow the tail" {
  // Speech stops 40 ms before the release: too little quiet to shorten.
  assert_eq(tail(levels(60, [(20, 48), (57, 59)]), release=50), Some(10))
}
