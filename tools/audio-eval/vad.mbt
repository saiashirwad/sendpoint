///|
let window : Int32 = 512

///|
/// Detector settings from SpeechSherpa/engine.c, as samples where sherpa uses
/// samples.
let threshold : Double = 0.4

///|
let min_speech : Int32 = 2560

///|
let min_silence : Int32 = 1600

///|
let max_speech : Int32 = 320000

///|
fn sherpa_spans(h : Engine, pcm : FixedArray[Float]) -> Array[@detect.Span] {
  let pairs = speech_detect(h, pcm)
  Array::makei(pairs.length() / 2, i => {
    start: pairs[2 * i],
    end: pairs[2 * i + 1],
  })
}

///|
fn pcm16_window(pcm : FixedArray[Float], index : Int32) -> FixedArray[Int16] {
  FixedArray::makei(window, i => {
    let x = pcm[index * window + i].to_double() * 32768.0
    Int16::from_int(x.round().to_int().max(-32768).min(32767))
  })
}

///|
/// Speech spans from `VadStream`. It reports frames to forward, not positions,
/// so this counts frames. `trim` removes the silence it waits through.
fn silero_spans(
  scorer : @silero.Scorer,
  config : @silero.VadConfig,
  trim~ : Int32,
  pcm : FixedArray[Float],
) -> Array[@detect.Span] raise {
  let stream = @silero.VadStream::new(config, scorer)
  let spans : Array[@detect.Span] = []
  let mut start = -1
  for i in 0..<(pcm.length() / window) {
    let step = stream.push(pcm16_window(pcm, i).iter().collect())
    if step.error is Some(e) {
      raise e
    }
    let tail = (i + 1) * window
    for event in step.events {
      match event {
        SpeechStarted => {
          // Pre-roll can reach back into the last segment, which
          // SpeechDetection.plan rejects.
          let last = if spans.last() is Some(s) { s.end } else { 0 }
          start = (tail - step.forwarded.length() * window).max(last)
        }
        SpeechEnded(_) => {
          spans.push({ start, end: tail - trim, })
          start = -1
        }
      }
    }
  }
  if start >= 0 {
    spans.push({ start, end: pcm.length(), })
  }
  spans
}

///|
/// The closest `VadConfig` comes to sherpa's settings. Its counters include the
/// window that starts a run, sherpa's do not, hence one extra window each.
let matched : @silero.VadConfig = {
  sample_rate: 16000,
  frame_samples: 512,
  threshold: 0.4,
  min_speech_ms: 192,
  min_silence_ms: 160,
  pre_roll_ms: 192,
}

///|
fn probabilities(
  scorer : @silero.Scorer,
  pcm : FixedArray[Float],
) -> Array[Double] raise {
  let h = FixedArray::make(128, Float::from_double(0.0))
  let c = FixedArray::make(128, Float::from_double(0.0))
  Array::makei(pcm.length() / window, i => {
    match scorer(pcm16_window(pcm, i), h, c) {
      Ok(p) => p.to_double()
      Err(e) => raise e
    }
  })
}

///|
/// Sherpa-onnx 2.0.4's segmentation over the same probabilities: a run opens
/// above the threshold, stays open down to 0.15 below it, and after 20 s needs
/// 0.9 to continue.
fn sherpa_rules(
  probabilities : ArrayView[Double],
  length : Int32,
) -> Array[@detect.Span] {
  let spans : Array[@detect.Span] = []
  let before = 2 * window + min_speech
  let mut head = 0
  let mut start = -1
  let mut open = false
  let mut rose = 0
  let mut fell = 0
  for i, p in probabilities {
    let on = if i * window - head > max_speech { 0.9 } else { threshold }
    let tail = (i + 1) * window
    if p > on {
      fell = 0
      if rose == 0 {
        rose = tail
      } else if !open && tail - rose >= min_speech {
        open = true
      }
    } else if !open {
      rose = 0
    } else if p <= on - 0.15 {
      if fell == 0 {
        fell = tail
      }
      if tail - fell >= min_silence {
        open = false
        rose = 0
        fell = 0
      }
    }
    if open {
      if start < 0 {
        start = (tail - before).max(head)
      }
    } else if start >= 0 {
      head = tail - min_silence
      spans.push({ start, end: head, })
      start = -1
    } else {
      head = head.max(tail - before)
    }
  }
  if start >= 0 {
    spans.push({ start, end: length, })
  }
  spans
}

///|
struct Detector {
  name : String
  spans : (FixedArray[Float]) -> Array[@detect.Span] raise
}

///|
/// The shipped detector first, then the candidates.
fn detectors(h : Engine, scorer : @silero.Scorer) -> Array[Detector] {
  [
    { name: "sherpa (today)", spans: pcm => sherpa_spans(h, pcm), },
    {
      name: "moon-silero-vad defaults",
      spans: pcm => {
        silero_spans(scorer, @silero.VadConfig::silero_v4(), trim=8000, pcm)
      },
    },
    {
      name: "moon-silero-vad matched",
      spans: pcm => silero_spans(scorer, matched, trim=min_silence, pcm),
    },
    {
      name: "its scorer, sherpa's rules",
      spans: pcm => sherpa_rules(probabilities(scorer, pcm)[:], pcm.length()),
    },
  ]
}

///|
/// Shared time over combined time: 1 when the spans cover the same audio.
fn overlap(a : ArrayView[@detect.Span], b : ArrayView[@detect.Span]) -> Double {
  let mut both = 0
  for x in a {
    for y in b {
      both += (x.end.min(y.end) - x.start.max(y.start)).max(0)
    }
  }
  let mut total = -both
  for s in a {
    total += s.end - s.start
  }
  for s in b {
    total += s.end - s.start
  }
  if total == 0 {
    1.0
  } else {
    both.to_double() / total.to_double()
  }
}

///|
/// Where each user mark lands, through the shipped planner.
fn cuts(
  pcm : FixedArray[Float],
  spans : Array[@detect.Span],
  marks : ArrayView[Int32],
) -> Array[Int32] raise {
  guard @detect.plan(
      pcm.length(),
      @detect.level_gate(pcm[:]),
      Some(spans[:]),
      marks,
      Parakeet,
    )
    is Some(parts) else {
    fail("the planner rejected the spans")
  }
  Array::makei(marks.length(), i => parts[i].span.end)
}

///|
/// Ways a mark can miss the middle of the pause it belongs to, in ms.
let mark_offsets : ReadOnlyArray[Int32] = [-400, 0, 400, 800]

///|
fn Take::marks(self : Take, offset_ms : Int32) -> Array[Int32] {
  Array::makei((self.speech.length() - 1).max(0), i => {
    (self.speech[i].end + self.speech[i + 1].start) / 2 + offset_ms * 16
  })
}

///|
fn eval_vad(
  report : Report,
  found : ArrayView[Detector],
  takes : ArrayView[Take],
) -> Unit raise {
  let today = found[0]
  let rows = []
  let placed = found.map(_ => 0)
  let moved = found.map(_ => 0)
  let furthest = found.map(_ => 0)
  let mut marks = 0
  for take in takes {
    let pcm = apple(take.pcm, mic_rate)
    let reference = (today.spans)(pcm)
    let row = [take.name, "\{reference.length()}"]
    for d, detector in found {
      let spans = (detector.spans)(pcm)
      if d > 0 {
        row.push(
          "\{spans.length()} / \{fixed(overlap(reference[:], spans[:]), 3)}",
        )
      }
      for offset in mark_offsets {
        let at = take.marks(offset)
        let expected = cuts(pcm, reference, at[:])
        for i, cut in cuts(pcm, spans, at[:]) {
          if d == 0 {
            marks += 1
          }
          if cut >= take.speech[i].end && cut <= take.speech[i + 1].start {
            placed[d] += 1
          }
          let shift = (cut - expected[i]).abs()
          if shift > 160 {
            moved[d] += 1
          }
          furthest[d] = furthest[d].max(shift)
        }
      }
    }
    rows.push(row)
  }
  report.table(
    "Speech segments found / overlap with today's (1 is the same audio)",
    ["take", ..found.map(d => d.name)],
    rows,
  )
  report.table(
    "Where \{marks} user marks end up after snapping to a pause",
    [
      "detector", "cuts inside the intended pause", "cuts over 10 ms from today's",
      "furthest from today's, ms",
    ],
    Array::makei(found.length(), d => {
      [
        found[d].name,
        "\{placed[d]} of \{marks}",
        "\{moved[d]}",
        fixed(furthest[d].to_double() / 16.0, 0),
      ]
    }),
  )
  let minute = {
    let source = takes.iter().find_first(t => t.speech.length() > 8).unwrap()
    let pcm = apple(source.pcm, mic_rate)
    FixedArray::makei(16000 * 60, i => pcm[i % pcm.length()])
  }
  let speed = found.map(d => {
    [d.name, fixed(median_ms(() => (d.spans)(minute).length()), 0)]
  })
  report.table("One minute of speech", ["detector", "ms"], speed)
}
