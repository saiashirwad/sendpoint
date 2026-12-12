///|
/// Samples per tap buffer. `installTapOnBus` is asked for 1024.
let tap_frames : Int32 = 1024

///|
struct Resampler {
  name : String
  run : (FixedArray[Float], Int32) -> FixedArray[Float] raise
}

///|
/// The live path: the shipped tap callback and converter, buffer by buffer.
fn apple(pcm : FixedArray[Float], rate : Int32) -> FixedArray[Float] {
  tap_take(pcm, rate, 1, tap_frames, 0, [])
}

///|
/// The same path with the converter's two quality properties set.
fn apple_best(pcm : FixedArray[Float], rate : Int32) -> FixedArray[Float] {
  tap_take(pcm, rate, 1, tap_frames, 1, [])
}

///|
fn hermite(pcm : FixedArray[Float], rate : Int32) -> FixedArray[Float] raise {
  @WebAudio.AudioBuffer::from_planar([pcm], sample_rate=rate.to_double())
  .resample(16000.0)
  .get_channel_data(0)
}

///|
/// `AudioBuffer::resample` keeps no state, so a live take would call it per
/// tap buffer.
fn hermite_by_buffer(
  pcm : FixedArray[Float],
  rate : Int32,
) -> FixedArray[Float] raise {
  let out : Array[Float] = []
  for at = 0; at < pcm.length(); at = at + tap_frames {
    let n = (pcm.length() - at).min(tap_frames)
    for x in hermite(FixedArray::makei(n, i => pcm[at + i]), rate) {
      out.push(x)
    }
  }
  FixedArray::from_array(out)
}

///|
fn moonsrc(
  pcm : FixedArray[Float],
  rate : Int32,
  quality~ : @MoonSRC.Quality = Balanced,
  chunk~ : Int32 = tap_frames,
) -> FixedArray[Float] raise {
  guard @MoonSRC.Config::with_quality(rate, 16000, 1, quality) is Ok(config) else {
    fail("MoonSRC refuses \{rate} Hz")
  }
  let stream = @MoonSRC.Resampler::new(config)
  let input = FixedArray::makei(pcm.length(), i => pcm[i].to_double())
  let space = FixedArray::make(4096, 0.0)
  let out : Array[Float] = []
  let keep = n => {
    for i in 0..<n {
      out.push(Float::from_double(space[i]))
    }
  }
  for at = 0; at < input.length(); at = at + chunk {
    let end = (at + chunk).min(input.length())
    let mut from = at
    while from < end {
      guard stream.process(input[from:end], space) is Ok(step) else {
        fail("MoonSRC failed mid-stream")
      }
      keep(step.produced_frames)
      from += step.consumed_frames
    }
  }
  while !stream.is_finished() {
    guard stream.finish(space) is Ok(step) else {
      fail("MoonSRC failed to finish")
    }
    keep(step.produced_frames)
  }
  FixedArray::from_array(out)
}

///|
let resamplers : ReadOnlyArray[Resampler] = [
  { name: "AVAudioConverter (today)", run: (p, r) => apple(p, r), },
  { name: "AVAudioConverter, best quality", run: (p, r) => apple_best(p, r), },
  { name: "webaudio resample", run: hermite, },
  { name: "webaudio resample per buffer", run: hermite_by_buffer, },
  { name: "MoonSRC Balanced", run: (p, r) => moonsrc(p, r), },
  {
    name: "MoonSRC HighQuality",
    run: (p, r) => moonsrc(p, r, quality=HighQuality),
  },
]

///|
/// Amplitude at `freq` over the middle half second.
fn magnitude(pcm : FixedArray[Float], freq : Double) -> Double {
  let w = 2.0 * @math.PI * freq / 16000.0
  let mut re = 0.0
  let mut im = 0.0
  for i in 4000..<12000 {
    let x = pcm[i].to_double()
    re += x * @math.cos(w * i.to_double())
    im += x * @math.sin(w * i.to_double())
  }
  (re * re + im * im).sqrt() / 4000.0
}

///|
/// Below 8 kHz: level of the tone that should survive. Above: everything that
/// came out, since all of it is an alias.
fn response(resampler : Resampler, rate : Int32, freq : Double) -> Double raise {
  let out = (resampler.run)(tone(freq, 0.5, rate, rate), rate)
  if freq < 8000.0 {
    db(magnitude(out, freq) / 0.5)
  } else {
    db(rms(out[4000:12000]) * 2.0.sqrt() / 0.5)
  }
}

///|
/// Samples `b` lags behind `a`, and what is left of `b` after lining it up, as
/// decibels below `a`.
fn compare(a : FixedArray[Float], b : FixedArray[Float]) -> (Int32, Double) {
  let n = a.length().min(b.length())
  let mut lag = 0
  let mut best = -1.0e300
  for d in -80..<=80 {
    let mut sum = 0.0
    for i in 80..<(n - 80) {
      sum += (a[i] * b[i + d]).to_double()
    }
    if sum > best {
      best = sum
      lag = d
    }
  }
  let rest = FixedArray::makei(n - 160, i => a[i + 80] - b[i + 80 + lag])
  (lag, db(rms(rest[:]) / rms(a[:])))
}

///|
fn largest_gap(a : FixedArray[Float], b : FixedArray[Float]) -> String {
  guard a.length() == b.length() else {
    return "\{a.length()} and \{b.length()} samples"
  }
  let mut worst = 0.0
  for i, x in a {
    worst = worst.max((x - b[i]).to_double().abs())
  }
  if worst == 0.0 {
    "identical"
  } else {
    "\{fixed(db(worst), 0)} dBFS"
  }
}

///|
fn eval_resample(report : Report, speech : FixedArray[Float]) -> Unit raise {
  report.heading("Resampling to 16 kHz")
  for rate in [48000, 44100] {
    let freqs = [
      1000.0, 4000.0, 6000.0, 7000.0, 7500.0, 8500.0, 9000.0, 10000.0, 12000.0, 15000.0,
      20000.0,
    ]
    report.table(
      "Tone level out, dB, from \{rate} Hz. Through 7.5 kHz 0 is ideal; from 8.5 kHz up everything is alias and lower is better",
      ["resampler", ..freqs.map(f => "\{fixed(f / 1000.0, 1)} kHz")],
      Array::makei(resamplers.length(), i => {
        let r = resamplers[i]
        [r.name, ..freqs.map(f => fixed(response(r, rate, f), 1))]
      }),
    )
  }
  let reference = apple(speech, mic_rate)
  let rows = []
  for r in resamplers {
    let out = (r.run)(speech, mic_rate)
    let ms = median_ms(() => (r.run)(speech, mic_rate).length())
    let (lag, rest) = compare(reference, out)
    rows.push([
      r.name,
      "\{out.length() - speech.length() / 3}",
      "\{lag}",
      if rest <= -200.0 {
        "identical"
      } else {
        fixed(rest, 1)
      },
      fixed(ms * 60.0 / (speech.length().to_double() / 48000.0), 1),
    ])
  }
  report.table(
    "Synthetic speech, 48 kHz",
    [
      "resampler", "extra samples", "lag, samples", "difference from today, dB",
      "ms per minute of audio",
    ],
    rows,
  )
  report.table(
    "Does the size of the tap buffer change the output?",
    ["resampler", "512 against 1024 frames", "4800 against 1024 frames"],
    [
      [
        "AVAudioConverter (today)",
        largest_gap(reference, tap_take(speech, mic_rate, 1, 512, 0, [])),
        largest_gap(reference, tap_take(speech, mic_rate, 1, 4800, 0, [])),
      ],
      [
        "MoonSRC Balanced",
        largest_gap(
          moonsrc(speech, mic_rate),
          moonsrc(speech, mic_rate, chunk=512),
        ),
        largest_gap(
          moonsrc(speech, mic_rate),
          moonsrc(speech, mic_rate, chunk=4800),
        ),
      ],
    ],
  )
}
