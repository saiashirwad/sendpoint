# Sendpoint

Sendpoint is a fast, native macOS utility for capturing notes, excerpts, and voice transcripts into persistent Markdown stacks.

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

- `./check.sh`: Run typechecks and unit tests across MoonBit, Rust, and Swift.
- `./build.sh`: Build and sign `dist/Sendpoint.app`.
- `./scripts/smoke-app.sh`: Run automated integration and UI smoke tests.
- `./install.sh`: Install the application.
