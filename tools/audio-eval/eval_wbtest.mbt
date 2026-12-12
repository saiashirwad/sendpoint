///|
fn run_of(p : Double, windows : Int32) -> Array[Double] {
  Array::make(windows, p)
}

///|
test "sherpa's rules open after six windows and reach back seven" {
  let p = [..run_of(0.0, 20), ..run_of(0.9, 10), ..run_of(0.0, 20)]
  // Opens at window 25 (tail 26 * 512), backdated by 2 windows + 2560 samples.
  // Closes five quiet windows after 29, less the 1600 samples of silence.
  assert_eq(sherpa_rules(p[:], 50 * 512), [
    { start: 26 * 512 - 3584, end: 35 * 512 - 1600, },
  ])
}

///|
test "sherpa's rules ignore short bursts and hold through soft speech" {
  let burst = [..run_of(0.0, 5), ..run_of(0.9, 5), ..run_of(0.0, 5)]
  assert_eq(sherpa_rules(burst[:], 15 * 512), [])
  // 0.3 is under the threshold but over the closing level.
  let soft = [..run_of(0.9, 8), ..run_of(0.3, 10), ..run_of(0.9, 8)]
  assert_eq(sherpa_rules(soft[:], 26 * 512), [{ start: 0, end: 26 * 512, }])
}

///|
test "VadStream closes on the same soft speech" {
  let p = [..run_of(0.9, 8), ..run_of(0.3, 10), ..run_of(0.9, 8)]
  let next : Ref[Int32] = { val: 0, }
  let scorer : @silero.Scorer = (_, _, _) => {
    next.val += 1
    Ok(Float::from_double(p[next.val - 1]))
  }
  let pcm = FixedArray::make(26 * 512, Float::from_double(0.0))
  assert_eq(silero_spans(scorer, matched, trim=min_silence, pcm).length(), 2)
}

///|
test "overlap is shared time over combined time" {
  let a : Array[@detect.Span] = [{ start: 0, end: 100, }]
  let b : Array[@detect.Span] = [{ start: 50, end: 150, }]
  assert_eq(overlap(a[:], a[:]), 1.0)
  assert_eq(overlap(a[:], b[:]), 50.0 / 150.0)
  assert_eq(overlap([], []), 1.0)
}

///|
test "compare finds a delay and nothing else" {
  let noise = Noise::{ state: 3UL, }
  let a = FixedArray::makei(4000, _ => Float::from_double(noise.next()))
  let late : FixedArray[Float] = FixedArray::makei(4000, i => {
    if i < 7 {
      0.0
    } else {
      a[i - 7]
    }
  })
  assert_eq(compare(a, late), (7, -200.0))
}

///|
test "the shipped tap path keeps length and ignores buffer size" {
  let pcm = tone(440.0, 0.5, mic_rate, 48000)
  let whole = apple(pcm, mic_rate)
  assert_eq(whole.length(), 16000)
  assert_eq(
    largest_gap(whole, tap_take(pcm, mic_rate, 1, 511, 0, [])),
    "identical",
  )
}

///|
test "the fixture writer round-trips through webaudio" {
  let mono = tone(440.0, 0.5, 16000, 1600)
  for one in [WavCase::pcm(""), WavCase::pcm("", bits=24, odd_chunk=true)] {
    let read = @WebAudio.decode_wav_bytes(one.bytes(mono[:])[:])
    assert_true(compare(mono, read.get_channel_data(0)).1 < -80.0)
  }
}

///|
test "word errors ignore case and punctuation" {
  assert_eq(errors("Don't stop, please.", "don’t stop please").errors, 0)
  assert_eq(errors("ship it today", "ship it").errors, 1)
}

///|
test "fixed rounds without a negative zero" {
  assert_eq(fixed(-0.04, 1), "0.0")
  assert_eq(fixed(-12.96, 1), "-13.0")
  assert_eq(fixed(1.05, 2), "1.05")
}

///|
test "marks sit between sentences, and a take without pauses has none" {
  let take : Take = {
    name: "",
    pcm: [],
    speech: [{ start: 0, end: 1000, }, { start: 3000, end: 4000, }],
    texts: [],
  }
  assert_eq(take.marks(0), [2000])
  assert_eq(take.marks(100), [3600])
  assert_eq({ ..take, speech: [], }.marks(800), [])
}
