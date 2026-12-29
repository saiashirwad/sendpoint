# Which audio libraries should Sendpoint use?

Answers #43, #44 and #38. Measured 12 December 2026 on an Apple M5 by `tools/audio-eval`, since removed (commit `a138747` has it); every table is in [audio-library-results.md](audio-library-results.md). All sound is synthetic, from macOS `say` voices and arithmetic.

| Issue | Decision |
|---|---|
| #43 `mbt-webaudio` for WAV, resampling, levels | Don't adopt. Its resampler has no low-pass filter and cannot run on a live stream, its WAV reader opens fewer files than today's, and its analyser adds nothing a short loop lacks. |
| #44 `moon-silero-vad` for voice detection | Don't adopt or fork. It can match today's cuts, but it is slightly slower, refuses the model file we ship, and adds C instead of removing it. |
| #38 a separate audio input library | Don't create one. `opraying/speech` already is that library, and nothing else needs its speech-specific parts. |

"Today" is `opraying/speech` at `88e2e64`, the version the app pins. The issues were written before the app moved onto it: the code they call `stub_speech.m` is now `SpeechMacOS/capture.m`.

## #43: mbt-webaudio

**Resampling.** `AudioBuffer::resample` interpolates without filtering first. From 48 kHz that means keeping every third sample, so a 9 kHz tone comes out at 7 kHz at full volume, where today's converter lowers it by 19 dB. It also keeps no state between calls. Run per microphone buffer, as a live take needs, it adds 0.2% extra samples and a break at each join.

Transcripts did not get measurably worse when it ran over whole clips: 44 word errors against 41 with Parakeet, over 1,120 words in four noise conditions. Qwen's results vary too much to rank resamplers. Moving today's audio by a single sample changes 11 of its 128 transcripts. So the reasons to say no are the missing streaming and the aliasing, not a proven loss of accuracy.

**WAV reading.** It is exact on PCM and float32, but refuses extensible headers, float64, WAVs written to a pipe, AIFF and M4A. `AVAudioFile` reads all of them, and `--transcribe-wav` needs the resampler next to it anyway.

**Level bars.** `AnalyserNode` returns samples, not loudness, so the caller still writes the RMS. Both ways match today's bars exactly, at 19 µs per buffer through the node and 1 µs for the loop alone. It cannot produce the 20 ms levels the release tail uses, because its window must be a power of two.

**If the converter is ever replaced,** `MoonSRC` is the one to use: it filters properly, streams, and gives the same output for any buffer size, at 138 ms per minute of audio. Its transcripts match today's in 127 of 128 Parakeet clips. There is no reason to switch yet.

## #44: moon-silero-vad

The package is a pure MoonBit state machine plus an ONNX Runtime scorer for Windows x64 only. It does not run the model in MoonBit. A 58-line `windows.h` stand-in was enough to build the scorer unmodified on macOS.

| | Segments overlap today's | Marks cut in the right pause | Word errors of 1,184, Parakeet / Qwen | Time per minute of audio |
|---|---|---|---|---|
| sherpa-onnx, today | – | 240 of 244 | 60 / 58 | 99 ms |
| its default settings | 0.89 to 0.99 | 92 of 244 | 1,322 / 1,326 | 117 ms |
| settings matched to ours | 0.95 to 1.00 | 240 of 244 | 62 / 56 | 118 ms |
| its scorer with sherpa's rules | 0.95 to 1.00 | 240 of 244 | 60 / 58 | 115 ms |

Overlap covers takes with speech or keyboard noise. Errors are scored per part, so a sentence that lands in the wrong note counts twice; that is what its defaults do, because they merge pauses shorter than half a second.

Matched, it is a workable detector. It still isn't worth adopting:

- **It would add C.** Recognition needs sherpa-onnx either way, and detection through it is about 60 lines of `engine.c`. The scorer is 480 lines.
- **It refuses our model file.** Sendpoint ships k2-fsa's 644 KB export of Silero v4, and the scorer only accepts the 1.8 MB upstream export of the same network.
- **It leaves work to us.** It reports frames to forward, not positions, and its pre-roll can overlap the previous segment, which `SpeechDetection.plan` rejects. It has no lower closing threshold and no limit on segment length.
- **It is very new.** Two commits, both on 30 November 2026, at version 0.1.0. The MIT licence is fine.

Revisit this if recognition ever leaves sherpa-onnx. In that case take the scorer idea and the 50-line `sherpa_rules` in `tools/audio-eval/vad.mbt` at `a138747`, which reproduces today's cuts to within 16 ms.

## #38: a separate library

| Piece | Where it is now | Another consumer? |
|---|---|---|
| Raw microphone frames | `PcmInputStream` in `mbt-objc2`, wrapped by `mbt-webaudio` | Yes: `mbt-caps` and Holt, already served |
| 16 kHz conversion, pre-roll, warm microphone, Bluetooth rule | `opraying/speech/SpeechMacOS` | None found |
| Level gate, release tail, pause cuts | `opraying/speech/SpeechDetection`, pure MoonBit | None found |
| Speech to text elsewhere | `mbt-caps-native` uses Apple's `SFSpeechRecognizer` with its own `AVAudioEngine` | Would use `opraying/speech` whole, not its audio half |

I checked the public and private `opraying` repositories through code search, then read `mbt-caps`, `mbt-caps-native` and `holt`, and searched the projects in `~/code`. A new library would have one user and would split `opraying/speech` in two. Split it out when a second project wants 16 kHz speech frames without recognition.

`PcmInputStream` could later replace `AVAudioEngine` inside `SpeechMacOS`. It does not resample, opens the default input once without following device changes, and has no Bluetooth check, so those parts of `capture.m` would stay. That needs a live microphone to verify and was not tried.

## What to do next

All of these belong in `opraying/speech`. None was changed here.

1. **Qwen loses long unbroken speech.** Past roughly 35 s without a pause the whole part is lost: 34 s transcribes, 38 s returns nothing and 42 s returns the word "language". The planner's 20 s limit only cuts at a detected pause. Confirmed with the library's own `transcribe` example. It needs a forced cut when there is no pause.
2. **File transcription drops the end of float32 WAVs.** `sp_read_audio_file` calls `readIntoBuffer` once and the first read comes back short, by up to 40 ms in the files tried. Reading until the end fixes it. Live takes are unaffected.
3. **Move the 20 ms level calculation from `capture.m` to `SpeechDetection`.** The nine-line MoonBit version agrees to within 1e-14 dB and gives the same release tail in all 605 releases tried.
4. **Try the converter's best quality on real recordings.** Today's default loses 5 dB at 7 kHz and lets 8.5 kHz through only 14 dB down. Two property calls make it flat to 7.5 kHz with no measurable aliasing, for 306 ms instead of 30 ms per minute. Synthetic speech showed no gain (45 Parakeet word errors against 41), so don't change it on this evidence.

Suggested issue outcomes: close #43 and #44 as evaluated, and close #38 in favour of `opraying/speech`, moving the four items above there.

## Limits

- `say` voices are clean, evenly paced and about 20 dB down above 8.5 kHz. Real microphones, rooms, accents and hesitant speech are untested, so this can rule out large differences between resamplers but not small ones.
- Each resampler was scored on 32 clips per condition, English only.
- The shipped tap callback and converter were fed from memory. Device changes, Bluetooth, pre-roll and real-time scheduling were not exercised.
- The default and matched settings were compared. No other tuning of `moon-silero-vad` was tried.
- The search for other consumers covered `opraying` and `~/code`. GitHub's rate limit cut off the search of the `saiashirwad` account.
- Timings are from one machine and vary by about 20% between runs.

## Reproducing the Qwen limit in Sendpoint

A second check used the public Parakeet test recording with silences trimmed and the clip repeated. This stresses continuous speech. The word counts indicate truncation, not accuracy. At 42 seconds sherpa reported a context length of 561 against a limit of 512 and dropped audio tokens. Qwen returned only “language” while Parakeet returned 176 words. At 38 seconds Qwen returned only “Well”. Even the 34-second result was short, so there is no reliable 35-second safety threshold.

After building the smoke runner and caching both models, run the following from the checkout with ffmpeg installed.

```sh
work=$(mktemp -d)
wav="$HOME/Library/Caches/app.sendpoint/models/parakeet-unified-en-0.6b-int8/test_wavs/0.wav"
smoke=_build/native/release/build/texoport/sendpoint/macos/smoke/smoke.exe
ffmpeg -loglevel error -i "$wav" -af 'silenceremove=start_periods=1:start_threshold=-42dB:stop_periods=-1:stop_duration=0.1:stop_threshold=-42dB' "$work/voice.wav"
for n in 34 38 42; do
  ffmpeg -loglevel error -stream_loop -1 -i "$work/voice.wav" -t "$n" "$work/$n.wav"
  for model in qwen3-asr-0.6b-int8 parakeet-unified-en-0.6b-int8; do
    "$smoke" --transcribe-wav "$work/$n.wav" "$model"
  done
done
```
