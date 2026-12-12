///|
/// Raw text per part: SpeechSherpa's path after capture, with the speech spans
/// supplied from outside.
fn transcribe(
  h : Engine,
  model : @core.VoiceModel,
  pcm : FixedArray[Float],
  speech : Array[@detect.Span],
  marks~ : ArrayView[Int32] = [],
) -> Array[String] raise {
  let gate = @detect.level_gate(pcm[:])
  guard @detect.plan(
      pcm.length(),
      gate,
      if gate == Silent {
        None
      } else {
        Some(speech[:])
      },
      marks,
      model.policy(),
    )
    is Some(plan) else {
    fail("the planner rejected the spans")
  }
  let pad = if model == ParakeetEn { 6400 } else { 0 }
  plan.map(part => {
    part.chunks
    .map(span => {
      if speech_decode(h, pcm, span.start, span.end, pad, b"\x00") < 0 {
        fail("decoding failed")
      }
      @utf8.decode_lossy(speech_text(h, -1)[:]).trim().to_owned()
    })
    .filter(s => !s.is_empty())
    .join(" ")
  })
}

///|
/// Lower case, with everything but letters, digits and apostrophes as spaces.
fn words(text : String) -> Array[String] {
  let plain = StringBuilder()
  for c in text {
    if c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '\'') {
      plain.write_char(c.to_ascii_lowercase())
    } else if c == '’' {
      plain.write_char('\'')
    } else {
      plain.write_char(' ')
    }
  }
  plain
  .to_string()
  .split(" ")
  .filter(w => !w.is_empty())
  .map(w => w.to_owned())
  .collect()
}

///|
fn errors(expected : String, heard : String) -> @score.Score {
  @score.score(words(expected)[:], words(heard)[:])
}

///|
/// The same model on the same audio moved by one sample. Whatever this changes
/// is how sensitive the model is to nothing at all.
fn nudge(pcm : FixedArray[Float]) -> FixedArray[Float] {
  FixedArray::makei(pcm.length(), i => if i == 0 { 0.0 } else { pcm[i - 1] })
}

///|
fn eval_asr_resample(
  report : Report,
  log : StringBuilder,
  model : @core.VoiceModel,
  h : Engine,
  clips : ArrayView[Clip],
) -> Unit raise {
  let ways : Array[Resampler] = [
    resamplers[0],
    { name: "today, one sample later", run: (p, r) => nudge(apple(p, r)), },
    ..resamplers.iter().drop(1).take(4),
  ]
  let conditions = [Clean, Hiss(15.0), Hiss(5.0), Whine(-30.0)]
  let rows = ways.map(w => [w.name])
  for condition in conditions {
    let total = ways.map(_ => errors("", ""))
    let changed = ways.map(_ => 0)
    let lost = ways.map(_ => 0)
    for clip in clips {
      let pcm = condition.apply(
        build_take("", [clip], []).with_floor(-70.0).pcm,
      )
      let mut today : Array[String] = []
      for w, way in ways {
        let heard16 = (way.run)(pcm, mic_rate)
        let heard = transcribe(h, model, heard16, sherpa_spans(h, heard16))[0]
        if w == 0 {
          today = words(heard)
        } else if words(heard) != today {
          changed[w] += 1
        }
        if words(heard).iter().any(x => words(clip.text).contains(x)) {
          total[w] = total[w].combine(errors(clip.text, heard))
        } else {
          lost[w] += 1
        }
        log.write_string(
          "\{model.id()}\tresample\t\{condition.name()}\t\{way.name}\t\{clip.voice}\t\{clip.text}\t\{heard}\n",
        )
      }
    }
    for w in 0..<ways.length() {
      rows[w].push("\{total[w].errors} / \{changed[w]} / \{lost[w]}")
    }
  }
  let count = clips.iter().fold(init=0, (n, c) => n + words(c.text).length())
  report.table(
    "\{model.id()}: \{count} words in \{clips.length()} clips. Word errors / transcripts that differ from today's / transcripts with no right word, left out of the errors",
    ["resampler", ..conditions.map(c => c.name())],
    rows,
  )
}

///|
fn eval_asr_vad(
  report : Report,
  log : StringBuilder,
  model : @core.VoiceModel,
  h : Engine,
  found : ArrayView[Detector],
  takes : ArrayView[Take],
) -> Unit raise {
  let total = found.map(_ => errors("", ""))
  let run_on = found.map(_ => errors("", ""))
  let changed = found.map(_ => 0)
  let invented = found.map(_ => 0)
  let mut parts = 0
  for take in takes {
    let pcm = apple(take.pcm, mic_rate)
    let marked = !take.marks(0).is_empty()
    for offset in (if marked { [0, 800] } else { [0] } : Array[Int32]) {
      let marks = take.marks(offset)
      let mut today : Array[String] = []
      for d, detector in found {
        let heard = transcribe(
          h,
          model,
          pcm,
          (detector.spans)(pcm),
          marks=marks[:],
        )
        if d == 0 {
          today = heard
        }
        for i, text in heard {
          if d == 0 {
            parts += 1
          } else if words(text) != words(today[i]) {
            changed[d] += 1
          }
          let expected = take.texts.get(i).unwrap_or("")
          let score = errors(expected, text)
          if expected.is_empty() {
            invented[d] += score.errors
          } else if marked {
            total[d] = total[d].combine(score)
          } else {
            run_on[d] = run_on[d].combine(score)
          }
          log.write_string(
            "\{model.id()}\tvad\t\{take.name} \{offset} ms\t\{detector.name}\t\{i}\t\{expected}\t\{text}\n",
          )
        }
      }
    }
  }
  report.table(
    "\{model.id()}: \{parts} parts",
    [
      "detector",
      "word errors of \{total[0].reference_words} in marked takes",
      "of \{run_on[0].reference_words} in 40 s without a pause",
      "parts that differ from today's",
      "words from takes with no speech",
    ],
    Array::makei(found.length(), d => {
      [
        found[d].name,
        "\{total[d].errors}",
        "\{run_on[d].errors}",
        "\{changed[d]}",
        "\{invented[d]}",
      ]
    }),
  )
}

///|
/// The evaluation decodes through the C entry points. Check that this is still
/// the path the app ships.
fn check_parity(
  assets : Assets,
  model : @core.VoiceModel,
  h : Engine,
  take : Take,
) -> Unit raise {
  let engine = match
    @sherpa.Engine::open(
      library=assets.library,
      model=assets.folder(model),
      policy=model.policy(),
      vad=assets.vad(),
    ) {
    Ok(engine) => engine
    Err(e) => fail("SpeechSherpa: \{@debug.to_string(e)}")
  }
  defer engine.close()
  let pcm = apple(take.pcm, mic_rate)
  let marks = take.marks(0)
  guard engine.transcribe(pcm, marks=marks[:]) is Ok(shipped) else {
    fail("SpeechSherpa could not transcribe")
  }
  let here = transcribe(h, model, pcm, sherpa_spans(h, pcm), marks=marks[:])
  if shipped.parts.map(p => p.text()) != here {
    fail("the evaluation's decode path no longer matches SpeechSherpa")
  }
}
