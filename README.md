# Sendpoint

A small macOS tool for reading and responding to long text — especially AI agent outputs. Select a passage, talk or type over it, stack up a few comments as you read, and paste them all back at once.

![Sendpoint demo](docs/demo.webp)

## Usage

- `⌘E` — Speak over your current selection (tap to latch, hold to talk)
- `⌃⌘N` — Type a note over your current selection
- `⇧⌘S` — Live screen annotation while speaking (tap to start/stop, hold to draw over live apps; saves keyframes + contact sheet)
- `⌃⌘V` — Paste the stack as Markdown and clear it (`⌘Z` to undo)
- `⌘,` — Settings (shortcuts and voice model)

Voice transcription runs locally on-device using `sherpa-onnx` (Parakeet 0.6B, ~478 MB), downloaded once the first time you press `⌘E`.

## Download

Requires macOS 15+ (Apple Silicon). Grab the latest DMG from [GitHub Releases](https://github.com/saiashirwad/sendpoint-mbt/releases/latest), drag **Sendpoint.app** into `/Applications`, and clear the quarantine attribute once before first launch (builds are currently ad-hoc signed):

```sh
xattr -dr com.apple.quarantine /Applications/Sendpoint.app
```

## Build from Source

Requires [MoonBit](https://www.moonbitlang.com/) in addition to macOS 15+ (Apple Silicon).

```sh
moon run - fetch-vendor < dev.mbtx   # fresh clone
moon run dev.mbtx install            # build, sign, install to /Applications, and launch
moon run dev.mbtx package 0.1.0      # build dist/Sendpoint-0.1.0-arm64.dmg + SHA256SUMS.txt
```

- Stacks: `~/Library/Application Support/Sendpoint/stack-1..4.md`
- Config: `~/.config/sendpoint/config.toml`
- Voice models: `~/Library/Caches/app.sendpoint/models/`
- Dev commands: [AGENTS.md](AGENTS.md) and [dev.mbtx](dev.mbtx)
