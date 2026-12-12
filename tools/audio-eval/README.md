# Audio evaluation

Runs Sendpoint's shipped audio code and the candidate MoonBit libraries on the same synthetic sound, up to finished transcripts. Conclusions are in [docs/audio-library-evaluation.md](../../docs/audio-library-evaluation.md), the last full run in [RESULTS.md](RESULTS.md).

```sh
moon run dev.mbtx audio-eval                 # everything, writes RESULTS.md
moon run dev.mbtx audio-eval wav resample levels vad   # under a minute, writes .build/audio-eval/partial.md
```

It needs macOS with the `say` voices Samantha, Daniel, Karen and Rishi, both voice models and `silero_vad.onnx` already in Sendpoint's cache, and a bootstrapped `vendor/`. The first run fetches the pinned candidates and Silero's upstream v4.0 model into `.build/audio-eval/deps`. `asr` is the slow section.

Nothing opens a microphone, plays a sound, shows a window or uses a recording of a person.

- `native.m` includes mbt-speech's `capture.m` and feeds its tap callback buffers from memory, so "today" is the shipped code, not a copy.
- `compat/windows.h` maps the few Win32 names moon-silero-vad's ONNX Runtime scorer uses to POSIX, so that code builds here unmodified.
- `check_parity` fails the run if this tool's decode path stops matching `SpeechSherpa.Engine::transcribe`.
- This is its own module with its own `moon.work`. The app's workspace does not know the candidates exist.
