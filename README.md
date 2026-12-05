# Sendpoint

A small macOS tool for reading and responding to long text — especially AI agent outputs. Select a passage, talk or type over it, stack up a few comments as you read, and paste them all back at once.

![Sendpoint demo](docs/demo.svg)

## Usage

- `⌘E` — Speak over your current selection (tap to latch, hold to talk)
- `⌃⌘N` — Type a note over your current selection
- `⌃⌘V` — Paste the stack as Markdown and clear it (`⌘Z` to undo)
- `⌘,` — Settings (shortcuts and voice model)

Voice transcription runs locally on-device using `sherpa-onnx` (Parakeet 0.6B, ~478 MB), downloaded once the first time you press `⌘E`.

## Build & Install

Requires macOS 15+ (Apple Silicon) and [MoonBit](https://www.moonbitlang.com/).

```sh
moon run - fetch-vendor < dev.mbtx   # fresh clone
moon run dev.mbtx install            # build, sign, install to /Applications, and launch
```

Stacks are plain Markdown files in `~/Library/Application Support/Sendpoint/stack-1..4.md`. Config is at `~/.config/sendpoint/config.toml`, and downloaded voice models live in `~/Library/Caches/app.sendpoint/models/`. See [AGENTS.md](AGENTS.md) and [dev.mbtx](dev.mbtx) for dev commands.
