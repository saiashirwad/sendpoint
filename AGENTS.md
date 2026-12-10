# Sendpoint Engine & Contribution Guide

Sendpoint is a native macOS scratchpad and voice note utility built in **MoonBit** with tiny C/ObjC stubs and `sherpa-onnx` for local voice transcription.

## Workspace Layout

- **`core/`**: Pure MoonBit platform-free domain logic, deeply immutable `Config` (`FixedArray`), pure `StringBuilder` / `@string.parse_int` / `@string.parse_double`, TOML configuration parser, Markdown stack storage, voice release-tail decisions (`voice_audio.mbt`), transcript cleanup (`transcript.mbt`), and pure geometry/state for panel motion (`motion.mbt`), voice tab (`underline.mbt`), and edge tally/slips (`tally.mbt`).
- **`ui/`**: MoonBit `UiNative` components (`card_app` and `slips_app`) covering the slim note, fallback voice capsules, settings, notice pill, and edge-tally slips.
- **`macos/`**: Split into `macos/sys/` (C/ObjC stubs, FFI, bounded Accessibility selection geometry in `selection_geometry.mbt`), `macos/host/` (AppKit panels: liquid-glass material (`glass.mbt`), floating note/card, selection capture (`rail.mbt`), voice tab, edge tally + slips, `NSTextView` editor, pasteboard fallback, `Host` trait, typed `IoError`), `macos/app/` (production executable), and `macos/smoke/` (standalone smoke/screenshot/probe runner).
- **`web/`**: The sendpoint.app website (Astro, static). The page plays one reading session as a DOM film (`src/scripts/film.ts`, content in `src/data/session.ts`): a cursor annotates a Claude Code reply with Sendpoint's note, voice tab, edge tally and slips, then pastes the notes back. Spoken notes are Gemini TTS clips in `public/voices/` made by `bun scripts/voices.ts` (needs `GEMINI_API_KEY`), with loudness envelopes in `src/data/voices.json`. `worker/index.js` serves it on Cloudflare and redirects `/download` to the newest release DMG; `public/appcast.xml` stays for the old Swift app's updates. The link preview card is `og/card.html`, rendered to `public/og.png` by `bun run og`. `bun run dev` previews, `bun run deploy` builds and deploys.
- **`dev.mbtx`**: MoonBit script-mode automation replacing all shell/Python build scripts.
- **`vendor/`**: Pinned MoonBit dependencies (excluding unused OS packages like `mbt-linux`, `mbt-jni`, `mbt-win32`) plus prebuilt macOS `sherpa-onnx` C API dylibs (`vendor/sherpa-onnx/`) for local INT8 `parakeet-unified-en-0.6b-int8` and `qwen3-asr-0.6b-int8` transcription.

## Architecture & State Machine

- Pure transition testing: Domain models and state transitions are exhaustively tested in MoonBit (`core/` and `ui/`).
- Surfaces:
  - **Material (`glass.mbt`)**: Every surface (note, voice tab, capsules, notice, settings, tally tab, slips) sits on one liquid-glass material: system glass (`NSGlassEffectView`, HUD blur before macOS 26) under a dark tint, top sheen and hairline rim. Offscreen shots cannot capture system blur, so there the tint is denser. UiNative trees use it through the host-registered `glass` custom view (`on_glass` in `ui/atoms.mbt`).
  - **Note (`panels.mbt`, `view_note.mbt`)**: One-row glass typing note under the selected passage (grows up to `config.lines`); falls back to under-pointer with a one-line excerpt when an app reports no selection bounds, or bottom centre with no selection. Nothing is drawn beside the passage; `rail.mbt` only captures and follows its geometry.
  - **Voice tab (`underline.mbt`)**: A glass pill hanging just under the passage's last line (for exact or usable approximate bounds): live dot + level bars + timer while recording, a shimmer across still bars while transcribing, a shake with `nothing heard` or the failure notice; while the model downloads it sits past the line's end (or above it near the screen edge) and fills. Falls back to the bottom-centre recording/transcribing/preview capsule and `Notice` pill when there are no usable passage bounds.
  - **Edge tally & slips (`tally.mbt`, `view_slips.mbt`)**: Right-edge tab with one tick per kept note; hovering (or `↑` / `⌘L` / menu Review) unfurls editable slips to the left; pasting/clearing switches ticks to hollow outlines with a `⌘Z` undo chip.
  - **Settings (`view_settings.mbt`)**: Plain shortcut/model list.
- Voice capture (`macos/sys/stub_speech.m`): the engine stays warm between takes (not for Bluetooth inputs) so a take keeps 450 ms of pre-roll; after key release `release_tail_frames` decides how much more to keep. A level gate and Silero VAD (downloaded next to the voice model) reject silence, and long takes are chunked at pauses. Mic start failure and a missing model arrive as `VoiceFailed` and show as notices.
- Configuration: Live-polled TOML configuration at `~/.config/sendpoint/config.toml`. Voice keys: `[voice] keep_mic_warm`, `[voice] remove_fillers` (English/Parakeet only), and a `[replacements]` table of whole-phrase corrections.
- Stacks: 4 persistent Markdown stacks stored under `~/Library/Application Support/Sendpoint/stack-1..4.md`.

## Seeing the UI

In a fresh clone or worktree, bootstrap vendored dependencies first with `moon run - fetch-vendor < dev.mbtx`.

Workflow for any UI change (all offscreen, never steals focus):

1. **Before editing:** run `moon run dev.mbtx shots baseline` and read `.build/shots/all-states.png` (12 states in context) and `.build/shots/all-screens.png` (21 isolated components).
2. **After editing:** run `moon run dev.mbtx shots compare` and read the changed side-by-side pairs in `.build/shots-compare/` (or `.build/shots-compare/all-changes.png`).
3. **Motion only:** run `moon run dev.mbtx film [all|demo|states]` only when animation timing or transitions matter.

The **voice tab under the selected text** (`state-02-voice-recording`, `card-line-recording`) is the default voice look; the **pill (capsule)** (`state-09-fallback-voice-pill`, `card-recording`) is only the fallback when an app reports no usable selection position.

| State / Component | Shots | Drawn by | `core/` layout & state |
|---|---|---|---|
| Note beside passage (empty, drafting, multi-line) | `state-01-note-beside-passage`, `card-empty`, `card-drafting`, `card-note-two-lines` | `ui/view_note.mbt`, `macos/host/editor.mbt`, `macos/host/panels.mbt`, `macos/host/glass.mbt` | `pin_for_passage`, `card_by_passage`, `PassageTie::classify` |
| Voice tab (recording, transcribing, nothing heard, model download) | `state-02-voice-recording`, `state-03-voice-transcribing`, `state-10-voice-download`, `card-line-*`, `card-voice-setup-note` | `macos/host/underline.mbt` (`UnderlineView`), `ui/view_note.mbt` | `underline_for`, `voice_tab_frame`, `voice_tab_bar_heights`, `voice_tab_shimmer_alpha`, `approx_underline_usable`, `PassageTie::uses_underline` |
| Voice transcript beside passage | `state-04-voice-transcript`, `card-voice-preview-note` | `ui/view_note.mbt`, `macos/host/panels.mbt` | `pin_for_passage`, `card_by_passage`, `PassageTie::uses_underline` |
| Edge tally & paste undo (`⌘Z`) | `state-05-edge-tally`, `state-07-tally-undo`, `card-tally`, `card-tally-undo` | `macos/host/tally.mbt` (`TallyView`) | `tally_for`, `tick_widths`, `tally_size`, `tally_frame`, `tally_tick_frame` |
| Edge-tally slips (hover, editing) | `state-06-slips`, `card-tally-slips`, `card-tally-slips-editing` | `ui/view_slips.mbt`, `macos/host/tally.mbt` | `slips_layout`, `slip_height`, `slips_bridge_frame`, `SlipsHoverState::step` |
| Pointer-fallback note (with excerpt) | `state-08-pointer-note`, `card-note-pointer` | `ui/view_note.mbt`, `macos/host/panels.mbt` | `PassageTie::classify`, `PassageTie::beside_passage`, `card_by_passage` |
| Fallback voice capsule, preview & setup (no usable bounds / mic denied) | `state-09-fallback-voice-pill`, `state-11-mic-denied`, `card-recording`, `card-transcribing`, `card-voice-preview`, `card-voice-setup` | `ui/view_capture.mbt`, `macos/host/panels.mbt` | `PassageTie::uses_underline`, `approx_underline_usable`, `Pin::rest` |
| Notice pill | `card-notice` | `ui/view_toast.mbt`, `macos/host/panels.mbt` | `Pin::rest`, `shake_offset` |
| Settings & shortcut recorder | `state-12-settings`, `card-settings`, `card-settings-recording` | `ui/view_settings.mbt`, `macos/host/panels.mbt` | `Pin::rest`, `plan_transition` |

## Verification Commands (`dev.mbtx`)

**Focus rule:** Nothing a developer or agent runs may activate an app, make a window key, steal keyboard focus, or move the pointer. Stick to offscreen `shots`, `smoke`, and read-only `--selection-query-probe` / `--selection-rects` (never run on-screen demos or probes unattended).

- **`moon run dev.mbtx check`**: Runs `moon fmt --check`, MoonBit static checks & tests (native & js), and `.mbti` drift check (the last gate fails while `.mbti` edits are uncommitted; that one failure is expected).
- **`moon run dev.mbtx build [release|debug]`**: Builds the production bundle (`dist/Sendpoint.app`), bundling native binaries, dylibs, frameworks, and resources.
- **`moon run dev.mbtx shots [baseline|compare]`**: Renders offscreen Retina PNG screenshots into `.build/shots/` — 21 isolated component shots + `all-screens.png`, and 12 in-context state shots (`state-01-note-beside-passage.png` .. `state-12-settings.png`) + `all-states.png`:
  - In-context states (`macos/smoke/states_stage.mbt`): `state-01-note-beside-passage.png`, `state-02-voice-recording.png`, `state-03-voice-transcribing.png`, `state-04-voice-transcript.png`, `state-05-edge-tally.png`, `state-06-slips.png`, `state-07-tally-undo.png`, `state-08-pointer-note.png`, `state-09-fallback-voice-pill.png`, `state-10-voice-download.png`, `state-11-mic-denied.png`, `state-12-settings.png`
  - Isolated components: `card-empty.png`, `card-drafting.png`, `card-note-two-lines.png`, `card-note-pointer.png`, `card-recording.png`, `card-transcribing.png`, `card-voice-preview.png`, `card-voice-setup.png`, `card-notice.png`, `card-line-recording.png`, `card-line-transcribing.png`, `card-line-nothing-heard.png`, `card-line-voice-setup.png`, `card-voice-setup-note.png`, `card-voice-preview-note.png`, `card-tally.png`, `card-tally-undo.png`, `card-tally-slips.png`, `card-tally-slips-editing.png`, `card-settings.png`, `card-settings-recording.png`
  - `shots baseline` saves `.build/shots/` to `.build/shots-baseline/`; `shots compare` re-renders, reports changed/new/missing shots, and writes labelled side-by-side pairs plus `all-changes.png` to `.build/shots-compare/`.
- **`moon run dev.mbtx smoke`**: Executes app validation checks (`--bridge-check`, `--integration-smoke`, `--ui-smoke`).
- **`macos/smoke` probe flags** (`_build/native/release/build/texoport/sendpoint/macos/smoke/smoke.exe`):
  - `--selection-query-probe <pid>` (read-only): Times one AX selection capture followed by cached-element follow refreshes against `<pid>`.
  - `--selection-rects` (read-only): Prints the frontmost app's selection `bounds` and `last_line` rects.
  - `--transcribe-wav PATH [MODEL]` (offscreen): Runs an audio file through the post-capture path (level gate, VAD, pause chunks, decode, cleanup) and prints `heard speech`, `raw` and `final`. Downloads the model and VAD into `~/Library/Caches/app.sendpoint/models` if missing.
  - `--recording-query-probe`, `--frame-pacing`, `--margin-demo`, `--capsule-demo` (on-screen/manual only — show windows on screen; do not run unattended).
- **`moon run dev.mbtx fetch-vendor`**: Fetches pinned vendor SHAs and the pinned `sherpa-onnx` release (re-fetched when `sherpa_version` changes), strips unused OS packages, and generates objc2's Apple bindings locally (upstream has not published them for the pinned commit; about 10 minutes on first run, needs Xcode with the iOS, tvOS, visionOS and watchOS simulator SDKs). **Bootstrap on a fresh clone or worktree:** `moon run - fetch-vendor < dev.mbtx` (plain `moon run dev.mbtx ...` fails while `vendor/*` workspace members are missing).
- **`moon run dev.mbtx film [all|demo|states]`**: Records `docs/demo.webp` and `docs/states.webp` offscreen (windows parked at -30000,-30000; needs `img2webp`; reuses the same states stage as `shots`). Use only when motion matters.
- **`moon run dev.mbtx install`**: Builds, quits the running copy, installs to `/Applications/Sendpoint.app`, and relaunches it.

## After Every Change

Whenever you change the app and report the change to the user, first run `moon run dev.mbtx install` from the checkout or worktree you changed, so the user can try the new build right away. Do this without asking. If the install fails, report the failure instead of the change being ready.
