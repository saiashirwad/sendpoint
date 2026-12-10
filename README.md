# Sendpoint

A small macOS tool for reading and responding to long text — especially AI agent outputs. Select a passage, talk or type over it, stack up a few comments as you read, and paste them all back at once.

![Sendpoint demo](docs/demo.webp)

## Usage

- `⌃⌘N` — Type a note directly under the selected passage (`↩` saves, `Esc` cancels)
- `⌘E` — Speak over your current selection (tap to latch, hold to talk); a small glass tab under the passage shows your voice live and previews the transcript in a note below it (`Space` to edit)
- **Kept notes** appear as ticks on the right edge of the screen; hover the ticks (or press `↑` in a note) to unfurl, edit, or delete notes
- `⌃⌘V` — Paste the stack as Markdown and clear it; ticks turn hollow with a `⌘Z` chip to undo
- `⌘,` — Settings (shortcuts and voice model)

In apps that report a selection without its screen position (such as Ghostty), the note opens at the pointer with a one-line excerpt. Voice transcription runs locally on-device using `sherpa-onnx` (Parakeet 0.6B, ~478 MB), downloaded once the first time you press `⌘E`.

In Chromium-based browsers, Sendpoint enables macOS enhanced accessibility on demand so notes can upgrade from an approximate position to the exact selection, and restores the setting when Sendpoint quits. This uses more browser CPU and memory while Sendpoint runs and can make some window-management tools animate slowly; set `enhanced_accessibility = false` under `[browser]` in `~/.config/sendpoint/config.toml` to keep approximate positioning only.

Once voice is ready, Sendpoint keeps the microphone open between takes (macOS shows the microphone indicator) so each take keeps the half second before you pressed `⌘E`, and keeps recording briefly after you let go while you are still talking. Bluetooth microphones are never kept open, since that degrades the headset's audio. Set `keep_mic_warm = false` under `[voice]` to open the microphone only while recording.

English transcripts (Parakeet) drop filler words such as "um" and "uh" (set `remove_fillers = false` under `[voice]` to keep them) and get basic casing fixes. To correct words the model keeps getting wrong, add a `[replacements]` table; each phrase matches as whole words, ignoring case:

```toml
[replacements]
"git hub" = "GitHub"
sendpoint = "Sendpoint"
```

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
