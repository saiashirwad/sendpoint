///|
/// `sp_frame_level_db` from capture.m: DC-removed RMS in dBFS. Nothing about
/// it needs Objective-C.
fn frame_level(frame : ArrayView[Float]) -> Double {
  let n = frame.length().to_double()
  let mut sum = 0.0
  for x in frame {
    sum += x.to_double()
  }
  let mean = sum / n
  let mut energy = 0.0
  for x in frame {
    let d = x.to_double() - mean
    energy += d * d
  }
  10.0 * @math.log10((energy / n).max(1.0e-18))
}

///|
/// The voice tab's bar height for a level, as `sp_tap_buffer` maps it.
fn bar(level_db : Double) -> Double {
  ((level_db + 55.0) / 45.0).max(0.0).min(1.0)
}

///|
fn eval_levels(report : Report, speech : FixedArray[Float]) -> Unit raise {
  report.heading("Levels")
  // Web Audio renders in 128-frame quanta, so feed it whole tap buffers.
  let taps = speech.length() / tap_frames
  let pcm = FixedArray::makei(taps * tap_frames, i => speech[i])
  let shipped = FixedArray::make(taps, 0.0)
  let pcm16 = tap_take(pcm, mic_rate, 1, tap_frames, 0, shipped)

  let graph = @WebAudio.AudioGraph::new(
    sample_rate=mic_rate.to_double(),
    channels=1,
  )
  let source = graph.create_buffer_source()
  source.set_buffer(
    Some(
      @WebAudio.AudioBuffer::from_planar(
        [pcm],
        sample_rate=mic_rate.to_double(),
      ),
    ),
  )
  let analyser = graph.create_analyser()
  analyser.set_fft_size(tap_frames)
  source.connect(analyser)
  source.start()
  let window = FixedArray::make(tap_frames, Float::from_double(0.0))
  let (web, web_ms) = timed(() => {
    Array::makei(taps, _ => {
      for _ in 0..<(tap_frames / 128) {
        ignore(graph.render_quantum_planar())
      }
      analyser.get_float_time_domain_data(window)
      // The node stops at samples; loudness is still the caller's sum.
      bar(db(rms(window[:])))
    })
  })
  let (direct, direct_ms) = timed(() => {
    Array::makei(taps, t => {
      bar(db(rms(pcm[t * tap_frames:(t + 1) * tap_frames])))
    })
  })
  let worst = (levels : Array[Double]) => {
    let mut d = 0.0
    for i, x in levels {
      d = d.max((x - shipped[i]).abs())
    }
    fixed(d, 7)
  }
  let each = ms => fixed(ms * 1000.0 / taps.to_double(), 1)
  report.table(
    "Voice tab level per 1024-frame buffer, \{taps} buffers",
    ["how", "worst bar difference from today (0 to 1)", "µs per buffer"],
    [
      ["AnalyserNode samples, then RMS here", worst(web), each(web_ms)],
      ["RMS in MoonBit, no library", worst(direct), each(direct_ms)],
    ],
  )

  let frames = pcm16.length() / 320
  let c = FixedArray::make(frames, 0.0)
  ignore(frame_levels(c, frames))
  let (ours, ms) = timed(() => {
    FixedArray::makei(frames, f => frame_level(pcm16[f * 320:(f + 1) * 320]))
  })
  let mut off = 0.0
  for i, x in ours {
    off = off.max((x - c[i]).abs())
  }
  let mut disagree = 0
  let mut asked = 0
  for release = 20; release + 40 < frames; release = release + 7 {
    asked += 1
    let tail = (levels : ArrayView[Double]) => {
      @detect.release_tail_frames(levels, press=0, release~, waited_ms=700)
    }
    if tail(ours[:release + 35]) != tail(c[:release + 35]) {
      disagree += 1
    }
  }
  report.line("")
  report.line(
    "20 ms frame levels: a nine-line MoonBit function differs from capture.m by at most \{off} dB over \{frames} frames, takes \{fixed(ms * 1000.0 / frames.to_double(), 2)} µs per frame, and gives a different release tail in \{disagree} of \{asked} releases. AnalyserNode cannot do this one: its window must be a power of two and the frame is 320 samples.",
  )
}
