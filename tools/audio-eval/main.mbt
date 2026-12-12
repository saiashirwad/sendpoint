///|
/// audio-eval OUT_FILE [wav] [resample] [levels] [vad] [asr]
/// Run from the repository root; all sections when none is named. Opens no
/// microphone, plays nothing and downloads nothing.
async fn main {
  let args = @env.args()
  guard args.length() >= 2 else {
    println("usage: audio-eval OUT_FILE [wav] [resample] [levels] [vad] [asr]")
    @env.exit(2)
  }
  let wanted = args[2:]
  let runs = name => wanted.is_empty() || wanted.contains(name)
  let dir = ".build/audio-eval/work"
  @fs.mkdir(dir, recursive=true, allow_existing=true)
  let assets = {
    library: @fs.realpath("vendor/sherpa-onnx/lib"),
    models: @env.get_env_var("HOME").unwrap_or("") +
    "/Library/Caches/app.sendpoint/models",
  }
  let report = { out: StringBuilder(), }
  let log = StringBuilder()

  let clips = make_clips(dir)
  let takes = make_takes(clips[:])
  let chip = @process.run(
    "sysctl",
    ["-n", "machdep.cpu.brand_string"],
    stdout=Collect,
  )
  report.line("# Audio evaluation results")
  report.line("")
  report.line(
    "Written by `moon run dev.mbtx audio-eval`. Fixtures: \{clips.length()} `say` clips, fingerprint `\{fingerprint(clips[:])}`. Machine: \{chip.stdout_text().trim()}.",
  )
  let speech = clips
    .iter()
    .fold(init=([] : Array[Float]), (all, c) => {
      all.append(c.pcm.iter().collect())
      all
    })
  let speech = FixedArray::from_array(speech)

  if runs("resample") {
    eval_resample(report, speech)
  }
  if runs("levels") {
    eval_levels(report, speech)
  }
  if runs("wav") || runs("vad") || runs("asr") {
    let runtime = assets.library + "/libonnxruntime.dylib"
    let scorer = match @scorer.SileroScorer::open(runtime, upstream_silero) {
      Ok(scorer) => scorer
      Err(e) => raise e
    }
    let models : Array[@core.VoiceModel] = if runs("asr") {
      [ParakeetEn, Qwen3]
    } else {
      [ParakeetEn]
    }
    for i, model in models {
      let h = assets.open(model)
      let found = detectors(h, scorer.scorer())
      if i == 0 {
        if runs("wav") {
          eval_wav(report, dir, h, apple(clips[0].pcm, mic_rate))
        }
        if runs("vad") {
          let shipped = match
            @scorer.SileroScorer::open(runtime, assets.vad()) {
            Ok(scorer) => {
              scorer.destroy()
              "opens"
            }
            Err(e) => "refuses (`\{e}`)"
          }
          report.heading("Voice detection and cuts")
          report.line("")
          report.line(
            "moon-silero-vad \{shipped} the Silero file Sendpoint ships, k2-fsa's export. Its rows use the upstream v4.0 export of the same network.",
          )
          eval_vad(report, found[:], takes[:])
        }
        if runs("asr") {
          report.heading("Effect on transcripts")
        }
      }
      if runs("asr") {
        check_parity(assets, model, h, takes[0])
        eval_asr_resample(report, log, model, h, clips[:])
        eval_asr_vad(report, log, model, h, found[:], takes[:])
      }
      speech_close(h)
    }
    scorer.destroy()
  }
  @fs.write_text(args[1], report.out.to_string(), create_mode=CreateOrTruncate)
  @fs.write_text(
    ".build/audio-eval/transcripts.tsv",
    log.to_string(),
    create_mode=CreateOrTruncate,
  )
}

///|
/// Fetched by `moon run dev.mbtx audio-eval`.
let upstream_silero : String = ".build/audio-eval/deps/silero_vad_v4.onnx"

///|
fn make_takes(clips : ArrayView[Clip]) -> Array[Take] {
  let takes = []
  let per = sentences.length()
  for v, voice in voices {
    let own = clips[v * per:(v + 1) * per]
    let take = build_take("\{voice}, pauses 200 to 1200 ms", own[:6], [
      1200, 500, 800, 350, 200,
    ])
    takes.push(take.with_floor(-70.0))
    if v == 0 {
      takes.push({ ..take.with_floor(-45.0), name: "\{voice}, loud room", })
      let quiet = build_take(
        "\{voice}, 30 dB quieter",
        own[:6],
        [1200, 500, 800, 350, 200],
        gain=0.0316,
      )
      takes.push(quiet.with_floor(-85.0))
    }
  }
  takes.push(
    build_take(
      "four voices, about 80 s, cut off while talking",
      clips,
      [400, 250, 700, 150],
      tail_ms=0,
    ).with_floor(-70.0),
  )
  let run_on = build_take("", clips[:2 * per], [40]).with_floor(-70.0)
  takes.push({
    name: "two voices, about 40 s without a pause",
    pcm: run_on.pcm,
    // No pause to cut at, so one part.
    speech: [],
    texts: [run_on.texts.iter().join(" ")],
  })
  takes.push({
    name: "keyboard only, 8 s",
    pcm: keyboard(8),
    speech: [],
    texts: [],
  })
  let silence : Take = {
    name: "room floor only, 8 s",
    pcm: FixedArray::make(8 * mic_rate, 0.0),
    speech: [],
    texts: [],
  }
  takes.push(silence.with_floor(-45.0))
  takes
}
