# Sendpoint Engine & Contribution Guide

Sendpoint is a native macOS scratchpad and voice note utility built in **MoonBit** with tiny C/ObjC stubs and `sherpa-onnx` for local voice transcription.

## Workspace Layout

- **`core/`**: Pure MoonBit platform-free domain logic, deeply immutable `Config` (`FixedArray`), pure `StringBuilder` / `@string.parse_int` / `@string.parse_double`, TOML configuration parser, Markdown stack storage, and pure geometry/state for panel motion (`motion.mbt`), voice underline (`underline.mbt`), and edge tally/slips (`tally.mbt`).
- **`ui/`**: MoonBit `UiNative` components (`card_app` and `slips_app`) covering the slim note, fallback voice capsules, settings, notice pill, and edge-tally slips.
- **`macos/`**: Split into `macos/sys/` (C/ObjC stubs, FFI, bounded Accessibility selection geometry in `selection_geometry.mbt`, and screen annotation), `macos/host/` (AppKit panels: floating note/card, bracket rail, voice underline, edge tally + slips, `NSTextView` editor, pasteboard fallback, `Host` trait, typed `IoError`), `macos/app/` (production executable), and `macos/smoke/` (standalone smoke/screenshot/probe runner).
- **`dev.mbtx`**: MoonBit script-mode automation replacing all shell/Python build scripts.
- **`vendor/`**: Pinned MoonBit dependencies (excluding unused OS packages like `mbt-linux`, `mbt-jni`, `mbt-win32`) plus prebuilt macOS `sherpa-onnx` C API dylibs (`vendor/sherpa-onnx/`) for local INT8 `parakeet-unified-en-0.6b-int8` and `qwen3-asr-0.6b-int8` transcription.

## Architecture & State Machine

- Pure transition testing: Domain models and state transitions are exhaustively tested in MoonBit (`core/` and `ui/`).
- Surfaces:
  - **Note & bracket (`panels.mbt`, `rail.mbt`, `view_note.mbt`)**: One-row typing note under the selected passage (grows up to `config.lines`), bracketed by a 2.5 pt ember bar on the left; falls back to under-pointer with a one-line excerpt when an app reports no selection bounds, or bottom centre with no selection.
  - **Voice underline (`underline.mbt`)**: Live ember waveform, transcribing dash, `nothing heard` shake, or model-download progress bar directly under the passage's last line; falls back to the bottom-centre recording/transcribing/preview capsule and `Notice` pill when there are no passage bounds.
  - **Edge tally & slips (`tally.mbt`, `view_slips.mbt`)**: Right-edge tab with one tick per kept note; hovering (or `↑` / `⌘L` / menu Review) unfurls editable slips to the left; pasting/clearing switches ticks to hollow outlines with a `⌘Z` undo chip.
  - **Settings & annotation (`view_settings.mbt`, `annotate.mbt`)**: Plain shortcut/model list and live screen annotation overlay + HUD.
- Configuration: Live-polled TOML configuration at `~/.config/sendpoint/config.toml`.
- Stacks: 4 persistent Markdown stacks stored under `~/Library/Application Support/Sendpoint/stack-1..4.md`.

## Verification Commands (`dev.mbtx`)

**Focus rule:** Nothing a developer or agent runs may activate an app, make a window key, steal keyboard focus, or move the pointer. Stick to offscreen `shots`, `smoke`, and read-only `--selection-query-probe` / `--selection-rects` (never run on-screen demos or probes unattended).

- **`moon run dev.mbtx check`**: Runs `moon fmt --check`, MoonBit static checks & tests (native & js), and `.mbti` drift check (the last gate fails while `.mbti` edits are uncommitted; that one failure is expected).
- **`moon run dev.mbtx build [release|debug]`**: Builds the production bundle (`dist/Sendpoint.app`), bundling native binaries, dylibs, frameworks, and resources.
- **`moon run dev.mbtx shots`**: Renders offscreen Retina PNG screenshots into `.build/shots/` plus the combined `all-screens.png` sheet:
  - Note: `card-empty.png`, `card-drafting.png`, `card-note-two-lines.png`, `card-note-pointer.png`
  - Fallback voice & notice: `card-recording.png`, `card-transcribing.png`, `card-voice-preview.png`, `card-voice-setup.png`, `card-notice.png`
  - Voice beside a passage: `card-line-recording.png`, `card-line-transcribing.png`, `card-line-nothing-heard.png`, `card-line-voice-setup.png`, `card-voice-setup-note.png`, `card-voice-preview-note.png`
  - Tally, slips, settings & annotate: `card-tally.png`, `card-tally-undo.png`, `card-tally-slips.png`, `card-tally-slips-editing.png`, `card-settings.png`, `card-settings-recording.png`, `card-annotate-hud.png`
- **`moon run dev.mbtx smoke`**: Executes app validation checks (`--bridge-check`, `--integration-smoke`, `--ui-smoke`).
- **`macos/smoke` probe flags** (`_build/native/release/build/texoport/sendpoint/macos/smoke/smoke.exe`):
  - `--selection-query-probe <pid>` (read-only): Times one AX selection capture followed by cached-element follow refreshes against `<pid>`.
  - `--selection-rects` (read-only): Prints the frontmost app's selection `bounds` and `last_line` rects.
  - `--recording-query-probe`, `--frame-pacing`, `--margin-demo`, `--rail-demo`, `--capsule-demo` (on-screen/manual only — show windows on screen; do not run unattended).
- **`moon run dev.mbtx fetch-vendor`**: Fetches pinned vendor SHAs and strips unused OS packages. **Bootstrap on a fresh clone:** `moon run - fetch-vendor < dev.mbtx` (plain `moon run dev.mbtx ...` fails while `vendor/*` workspace members are missing).
- **`moon run dev.mbtx film [all|demo|states]`**: Records `docs/demo.webp` and `docs/states.webp` offscreen (windows parked at -30000,-30000; needs `img2webp`).
- **`moon run dev.mbtx install`**: Builds, quits the running copy, installs to `/Applications/Sendpoint.app`, and relaunches it.

## After Every Change

Whenever you change the app and report the change to the user, first run `moon run dev.mbtx install` from the checkout or worktree you changed, so the user can try the new build right away. Do this without asking. If the install fails, report the failure instead of the change being ready.
