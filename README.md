# Sendpoint

Sendpoint is a fast, native macOS utility for capturing notes, excerpts, and voice transcripts into persistent Markdown stacks.

## Architecture

Sendpoint features a clean **MoonBit + C/ObjC** native architecture:
- **MoonBit (`core`, `ui`, `macos`)**: Handles UI panels, `NSTextView` note editor, `NSPasteboard` selection fallback, platform helpers (`NSFileManager`, `NSProcessInfo`) in pure MoonBit via `opraying/objc2`, deeply immutable `Config` (`FixedArray`), and pure parsing (`StringBuilder`, `@string.parse_int`, `@string.parse_double`). Tiny non-ARC C/ObjC stubs (`macos/sys/stub_*.m`) handle Carbon hotkeys, AVAudioEngine 16 kHz audio tap, AXUIElement selection read, CGEvent keystrokes, `NSURLSession` model downloading with progress, and `dlopen` worker execution for `sherpa-onnx`.
- **Voice Engine (`sherpa-onnx`)**: Prebuilt macOS `libsherpa-onnx-c-api.dylib` + `libonnxruntime.dylib` fetched by `dev.mbtx fetch-vendor`, running INT8 quantized `parakeet-unified-en-0.6b-int8` (default, ~478 MB) or `qwen3-asr-0.6b-int8` on-device.

## How It Works

- **Stacks**: Four persistent stacks saved as Markdown files under `~/Library/Application Support/Sendpoint/stack-1..4.md`.
- **Configuration**: Live-polled configuration file located at `~/.config/sendpoint/config.toml`. Changes apply immediately upon saving.
- **Export Preamble**: Optional single-line or multi-line `"""` preamble configured via `[export] preamble` which is prepended only when exporting/pasting the stack.
- **Voice Transcription**: Powered by on-device `sherpa-onnx` (`[voice] model = "parakeet-unified-en-0.6b-int8"` by default, or `"qwen3-asr-0.6b-int8"`). Downloaded lazily on first Speak into `~/Library/Caches/app.sendpoint/models/` with live inline progress.

## Shortcuts & Keybindings

Configurable via `[keys]` in `config.toml`:
- `note` (`cmd+g`): Capture selected text or type a note.
- `speak` (`cmd+e`): Record and transcribe voice notes.
- `paste` (`ctrl+cmd+v`): Paste the current stack as Markdown, then clear it.
- `open` (`ctrl+cmd+s`): Open the current stack as a Markdown file.
- `stack1`..`stack4` (`opt+h`, `opt+j`, `opt+k`, `opt+l`): Switch active stacks.

## Development & Commands

All project automation lives in `dev.mbtx` (MoonBit script mode):

- `moon run dev.mbtx check`: Run `moon fmt --check`, MoonBit native/JS checks & tests, `.mbti` drift check, C stub ASan/UBSan test, and `cargo check` concurrently.
- `moon run dev.mbtx build [release|debug]`: Build and sign `dist/Sendpoint.app` using parallel MoonBit and Rust compilation.
- `moon run dev.mbtx shots`: Render offscreen Retina PNG screenshots into `.build/shots/`.
- `moon run dev.mbtx fetch-vendor`: Fetch pinned vendor repository SHAs and remove unused OS packages (`mbt-linux`, `mbt-jni`, `mbt-win32`).
  **First run on a fresh clone** (no `vendor/` yet): use `moon run - fetch-vendor < dev.mbtx` instead. `moon.work` lists `./vendor/*`, so `moon run dev.mbtx ...` cannot start until the members exist; reading the script from stdin avoids the workspace.
- `moon run dev.mbtx film`: Records `docs/demo.svg` and `docs/demo.mp4` offscreen (the MP4 needs `ffmpeg`).
- `moon run dev.mbtx smoke`: Run automated bridge, integration, and UI smoke tests.
- `moon run dev.mbtx install`: Build, quit any running copy, install to `/Applications/Sendpoint.app`, and relaunch.
- `moon run dev.mbtx uninstall`: Reset installed app, notes, config, defaults, and TCC permissions.
- `moon run dev.mbtx package <VERSION>`: Build, optionally notarize, and package `dist/Sendpoint-<VERSION>.dmg`.
