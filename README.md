# Sendpoint

Sendpoint is a fast, native macOS utility for capturing notes, excerpts, and voice transcripts into persistent Markdown stacks.

## Architecture

Sendpoint features a clean **2-language architecture**:
- **MoonBit (`core`, `ui`, `macos`)**: Handles UI panels, `NSTextView` note editor, `NSPasteboard` selection fallback, platform helpers (`NSFileManager`, `NSProcessInfo`) in pure MoonBit via `opraying/objc2`, deeply immutable `Config` (`FixedArray`), and pure parsing (`StringBuilder`, `@string.parse_int`, `@string.parse_double`). A tiny non-ARC C/ObjC stub (`macos/native_stub.m`) handles Carbon hotkeys, AVAudioEngine 16kHz audio tap, AXUIElement selection read, CGEvent keystrokes, and `dlopen` background worker thread for `libsendpoint_asr.dylib`.
- **Rust (`asr/`)**: Wraps pinned `qwen3_asr` with Candle Metal for local Qwen3-ASR-1.7B voice transcription, built as a dynamic library with a thin LTO release profile.

## How It Works

- **Stacks**: Four persistent stacks saved as Markdown files under `~/Library/Application Support/Sendpoint/stack-1..4.md`.
- **Configuration**: Live-polled configuration file located at `~/.config/sendpoint/config.toml`. Changes apply immediately upon saving.
- **Export Preamble**: Optional single-line or multi-line `"""` preamble configured via `[export] preamble` which is prepended only when exporting/pasting the stack.
- **Voice Transcription**: Powered by the local Rust/Candle Metal ASR engine (`[voice] model = "Qwen/Qwen3-ASR-1.7B"`), performing batch transcription biased with the currently selected text passage context.

## Shortcuts & Keybindings

Configurable via `[keys]` in `config.toml`:
- `note` (`cmd+g`): Capture selected text or type a note.
- `speak` (`cmd+e`): Record and transcribe voice notes.
- `paste` (`ctrl+cmd+v`): Paste the current stack as Markdown, then clear it.
- `open` (`ctrl+cmd+s`): Open the current stack as a Markdown file.
- `stack1`..`stack4` (`opt+h`, `opt+j`, `opt+k`, `opt+l`): Switch active stacks.

## Development & Commands

- `./check.sh`: Run parallel checks for MoonBit and Rust (exporting `OBJC2_SDKROOT`).
- `./build.sh`: Build and sign `dist/Sendpoint.app` using parallel MoonBit and Rust compilation.
- `./shots.sh`: Render offscreen Retina PNG screenshots into `.build/shots/`.
- `./scripts/fetch-vendor.sh`: Fetch pinned vendor repository SHAs and remove unused OS packages (`mbt-linux`, `mbt-jni`, `mbt-win32`).
- `./scripts/smoke-app.sh`: Run automated integration and UI smoke tests.
- `./install.sh`: Install the application.
