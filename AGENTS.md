# Sendpoint Engine & Contribution Guide

Sendpoint is a native macOS scratchpad and voice note utility built in **MoonBit** with tiny C/ObjC stubs and `sherpa-onnx` for local voice transcription.

## Workspace Layout

- **`core/`**: Pure MoonBit platform-free domain logic, deeply immutable `Config` (`FixedArray`), the settings and note column forms the database stores (`storage.mbt`), transcription history records (`history.mbt`), the read-only importers for the files before the database (`legacy.mbt`), speech preference mapping (`transcript.mbt`), and pure geometry/state for panel motion (`motion.mbt`), voice tab (`underline.mbt`), and edge tally/slips (`tally.mbt`).
- **`ui/`**: MoonBit `UiNative` components (`card_app` and `slips_app`) covering the slim note, fallback voice capsules, settings, notice pill, and edge-tally slips.
- **`macos/`**: Split into `macos/store/` (the SQLite database: schema and numbered migrations, one-time import of the old files, reads and writes; on `opraying/objc2/Sqlite3`, the system `libsqlite3`), `macos/sys/` (C/ObjC stubs, FFI, bounded Accessibility selection geometry in `selection_geometry.mbt`, the element under a point in `element_geometry.mbt` + `stub_element.m`), `macos/host/` (AppKit panels: Ceramic Light materials (`glass.mbt`), floating note/card, selection capture (`rail.mbt`), element ring (`ring.mbt`), voice tab, edge tally + slips, `NSTextView` editor, pasteboard fallback, `Host` trait, typed `IoError`), `macos/app/` (production executable), and `macos/smoke/` (standalone smoke/screenshot/probe runner).
- **`web/`**: The sendpoint.app website (Astro, static). The page plays one reading session as a DOM film (`src/scripts/film.ts`, content in `src/data/session.ts`): a cursor annotates a Claude Code reply with Sendpoint's note, voice tab, edge tally and slips, then pastes the notes back. Spoken notes are Gemini TTS clips in `public/voices/` made by `bun scripts/voices.ts` (needs `GEMINI_API_KEY`), with loudness envelopes in `src/data/voices.json`. `worker/index.js` serves it on Cloudflare and redirects `/download` to the newest release DMG; `public/appcast.xml` stays for the old Swift app's updates. The page wears the app's Ceramic Light materials (`src/styles/site.css`; light only, it does not follow dark mode), and the mark in the header, favicon and card is one file, `public/icon.svg`. The link preview card is `og/card.html`; `bun run og` renders it to `public/og.png` and the mark to `public/icon.png`. `bun run dev` previews, `bun run deploy` builds and deploys.
- **`vendor/mbt-speech/`**: Pinned `opraying/speech` library. SpeechMacOS owns the microphone, model cache, downloads and the session. SpeechSherpa owns native workers. SpeechDetection owns level gating, release tails and pause cuts. SpeechText renders final text. Develop the library in its own checkout and update the pin in `dev.mbtx`. Sendpoint retains UI, selections, settings and routing.
- **`dev.mbtx`**: MoonBit script-mode automation replacing all shell/Python build scripts.
- **`vendor/`**: Pinned MoonBit dependencies (excluding unused OS packages like `mbt-linux`, `mbt-jni`, `mbt-win32`) plus prebuilt macOS `sherpa-onnx` C API dylibs (`vendor/sherpa-onnx/`) for local INT8 `parakeet-unified-en-0.6b-int8` and `qwen3-asr-0.6b-int8` transcription.

## Architecture & State Machine

- Pure transition testing: Domain models and state transitions are exhaustively tested in MoonBit (`core/` and `ui/`).
- Surfaces:
  - **Themes**: Sendpoint is light or dark (`@ui.Theme`) per the Appearance row in Settings (system, light or dark). `system` reads the global `AppleInterfaceStyle` setting (`system_theme`; the app's own `effectiveAppearance` can disagree with it), via `Panels::sync_theme` on every render and once a second from `macos/app/main.mbt`. Inks come from `Theme::inks()` (`ui/theme.mbt`); views read them from `CardModel.theme`, and the `glass` and `note-editor` custom views take a `theme` prop. Light is Ceramic Light below, with everything light: smoked glass becomes a pale frost (`frost_finish`) with graphite type. Dark casts the same materials dark: charcoal ceramic, dark keys and wells, smoked glass, a lighter smoke for clear glass, bone type.
  - **Materials (`glass.mbt`, "Ceramic Light")**: Four materials, each with one job, named by `@ui.Material` and drawn by `GlassView`. **Ceramic** holds (note, transcript note, slips, tally tab, settings, notice, setup/mic-denied cards): an opaque warm alabaster plate lit from the top left, a lighter raised lip with an engraved groove, a hairline warm rim and a warm cast shadow; no system blur. **Graphite** (`ink_primary` #2C2C2E, secondary/tertiary inks) marks type, the caret and tally ticks. **Smoked glass** acts (voice tab and fallback capsule while the mic is open, the `⌘Z Undo` chip, the slips' `Clear` pill): a dark warm tint under a bright top sheen with a light hairline rim, bone (#F7F4EE) type; on screen the system glass (`NSGlassEffectView`, HUD blur before macOS 26) sits under it. **Clear glass** is the voice tab/capsule once the mic closes (graphite type). **Crimson** is one glossy sphere: the live dot, and the chosen voice model in settings. Small cast parts: `Key` (raised keys: shortcut keycaps, buttons, the note's `↩`) and `Well` (recessed: an unset shortcut, the model track). Inks live in `ui/theme.mbt`, gradients and shadows in `glass.mbt`; `@ui.card_material` picks the card's material. Offscreen shots cannot capture system blur, so there smoked and clear tints are denser. UiNative trees use the materials through the host-registered `glass` custom view (`on_glass` / `keycap` / `sphere` / `smoke_pill` in `ui/atoms.mbt`).
  - **Note (`panels.mbt`, `view_note.mbt`)**: One-row ceramic typing note under the selected passage (grows up to `note_max_lines`, three; the note size, font and width are constants in `ui/view_note.mbt`, not config); falls back to under-pointer with a one-line excerpt when an app reports no selection bounds, or bottom centre with no selection. Nothing is drawn beside the passage; `rail.mbt` only captures and follows its geometry.
  - **Voice tab (`underline.mbt`)**: A pill hanging just under the passage's last line (for exact or usable approximate bounds): smoked glass with the crimson sphere (lit while you talk, dimmed between words: `voice_dot_opacity`) + bone level bars + timer while recording, then clear glass with a shimmer across still graphite bars while transcribing, then a ceramic pill that shakes with `nothing heard` or the failure notice; while the model downloads it sits past the line's end (or above it near the screen edge) and fills. Falls back to the bottom-centre recording/transcribing/preview capsule and `Notice` pill when there are no usable passage bounds.
  - **Edge tally & slips (`tally.mbt`, `view_slips.mbt`)**: Right-edge ceramic tab, flared into the screen edge by concave fillets, with one graphite tick per kept note; hovering (or `↑` / `⌘L` / menu Review) unfurls editable ceramic slips to the left with a smoked-glass `Clear` pill; pasting/clearing switches ticks to hollow graphite outlines with a smoked-glass `⌘Z Undo` chip.
  - **Settings (`view_settings.mbt`)**: Ceramic shortcut/model list: one raised keycap per key, an unset shortcut is a recessed `off` well, the model track is a well whose chosen segment is a raised key with the crimson sphere.
- Voice capture (`vendor/mbt-speech/SpeechMacOS`, integrated via `macos/host/host.mbt` and `macos/sys/speech.mbt`): the engine stays warm between takes (not for Bluetooth inputs) so a take keeps 450 ms of pre-roll; after key release `release_tail_frames` decides how much more to keep. A level gate and Silero VAD (downloaded next to the voice model) reject silence, and long takes are chunked at pauses. Mic start failure and a missing model arrive as `VoiceFailed` and show as notices.
- Element notes (`core/element.mbt`, `macos/sys/element_geometry.mbt` + `stub_element.m`, `macos/host/ring.mbt`, aim loop in `macos/host/panels.mbt`): Point speak (⌘`, held or latched like Speak) and Point note (⌥⌃⌘N) ignore the selection and note the UI element under the pointer; they never fall back to a plain note. The draft's `Target` is `Free`/`Passage` for every other note, `Seeking` until an element answers (a "Looking for an element…" chip follows the pointer and the aim loop retries every tick), then `Target::Element(anchor)`. The hit-test walks `CGWindowList` front to back under the point (up to 8 apps), skipping Sendpoint's own windows, the cursor layer (macOS draws the pointer there while the screen is recorded), Window Server windows (it stops at the menu bar) and overlays that answer with only a window; then `AXUIElementCopyElementAtPosition` on that app and one `AXUIElementCopyMultipleAttributeValues` per node up to the `AXWindow` (no overall deadline, each AX call keeps its own short IPC timeout; `AXManualAccessibility` for Electron, `AXEnhancedUserInterface` for a Chromium page with no tree yet). `@core.element_anchor` names it. A bone ring with a dark hairline and a smoked chip (`button "Share"`) circles the element, the same in both themes. A voice take re-aims every 66 ms while the pointer moves (`AimElement`) and locks on the first word (the newest quarter second over the speech gate); the voice tab hangs under the element (`element_tab_line`, floor when it is too big or still seeking), a typed point note's card sits by it as by an approximate passage (no rail, no follow).
- Dictation (`core/dictate.mbt`, `macos/host/dictate.mbt`): holding right ⌥ alone types speech into the focused app. A global `flagsChanged`/`keyDown` monitor feeds the pure `DictateKeyState` (right ⌥ is told apart by its device bit `0x40`; any other key or modifier during the hold cancels the take, so ⌥ shortcuts still work). Takes run as `Recording`/`Transcribing` with `dest=IntoApp`, show the voice tab floating at the bottom centre of the screen (`TabAnchor::Floor`, `floats_voice_tab`) instead of the capsule (as does any take with no selected text, e.g. Speak with nothing selected); while transcribing it stays the same smoked tab at the same size (`Underline::Busy`: a spinner in the sphere's place, bars and timer held still), and end in `PasteText` (or `CopyText` plus a notice with no text field focused). A quick tap latches like Speak. Settings turns it on and off.
- One take, many notes (`core/reselect.mbt`, `core/step.mbt`, `vendor/mbt-speech/SpeechDetection/plan.mbt`, the watcher and hop in `macos/host/panels.mbt`): during a latched Speak take, selecting different text closes the open part at that audio frame and opens a new one quoted with the new selection; when the take ends each part becomes its own note (empty parts drop silently, the preview shows the last). Held Speak, dictation, Speak inside an open note and point takes (`Target` `Seeking`/`Element`) never split, and a take with no selection change is exactly as before. Cuts never land mid-speech: the speech library snaps each to the midpoint of the longest VAD gap overlapping `[cut - 2 s, cut + 1 s]` (the nearest gap's midpoint when none overlaps; the mark itself with no VAD), and a part with no VAD segment in it decodes to nothing. The closed parts live in the take's `Recording`/`Transcribing` mode (`closed`, the open draft is the last part); a transcript count that does not match the parts makes no note, copies the joined text and shows a notice. `@core.SelectionWatch` dates a change to its first read and fires only once two reads agree, so a drag splits once.
- Settings: stored in the database's `settings` table, one row per setting with a JSON value (`Config::rows` / `Config::with_row` in `core/storage.mbt`; a new setting needs no migration). There is no settings file to edit. Global shortcuts: `note`, `speak`, `paste`, `clear`, `point_note` (⌥⌃⌘N), `point_speak` (⌘`); one table in `core/config.mbt` (`Action` → name, default) drives storage, defaults and names, and `Config::set` is the single duplicate policy (the newest assignment wins and the action that held the shortcut is cleared). The voice model is `core.VoiceModel`, re-exported from `opraying/speech/SpeechCore`. The Settings card holds shortcuts, dictate, voice model and appearance; everything else is in the menu bar (`macos/host/status_menu.mbt`): **More Settings** (keep the mic ready, remove fillers, exact positions in browsers, Edit Replacements…) and **History** (keep it, delete it), with the two dialogs in `macos/host/dialogs.mbt`.
- State (`core/model.mbt`): `World.record` (`Record { stacks, config }`) is all that is persisted; every other `World` field is session state (mode, active queue, meter, take, voice, `undo : Undo?` as the only copy of the last paste/clear). `VoicePreview` holds a locator (`stack`, `index`) into its queue, never a copy of the note (`World::preview_note`); changing that queue's notes ends the preview.
- Notes: 4 fixed queues, rows of the `notes` table; a queue's name ("Queue N") comes from its slot. A note gets its `id` when it lands in a queue (`World::keep_notes`, from `World.next_note`, which the store starts past every id the database mentions) and keeps it when reopened for editing. Markdown is only the paste/export form (`core/markdown.mbt`).

## Database & Transcription History

`~/Library/Application Support/Sendpoint/sendpoint.db` (SQLite, WAL) is the app's only store, owned by `macos/store`. Schema changes are new entries in `migrations` (`macos/store/schema.mbt`); `PRAGMA user_version` counts them. Never edit a shipped entry.

- **Never replace what failed to load.** A database that cannot be opened or read, is from a newer version or is not ours is left untouched and not written for the rest of the run. A row that cannot be read is reported and left in place. Saves write only the difference from what was read or written, in one transaction, and a failed save is retried with the next write. Every failure is on stderr, in a notice, and in the menu bar (`World.storage_problem`).
- **Import.** The first launch imports `config.toml` (`$XDG_CONFIG_HOME` or `~/.config`, under `sendpoint/`) and `stack-1..4.json` once, in the transaction that creates the schema; those files are only ever read. `imports` records the files that are done. A file that cannot be parsed is reported, left alone, and tried again at the next launch (its notes then go after the ones kept since; settings changed since win over `config.toml`).
- **History is opt-in** (`history.keep`, off by default; menu bar → History → Keep Transcription History). While it is on, every finished take is kept as text, whether or not it became a note, dictation into other apps included. It stays on this Mac and there is never any audio. Turning it off keeps what is there; **Delete History…** erases the three history tables and zeroes the text in the file. `core/history.mbt` derives what to record by comparing the world before and after an event, so the state machine does not know about it.

| Table | One row per | Columns |
|---|---|---|
| `settings` | setting | `key`, `value` (JSON) |
| `notes` | note waiting in a queue (gone once pasted, cleared or deleted) | `id`, `stack` (0–3), `position`, `anchor_kind`, `quote`, `element`, `body`, `created_at`, `updated_at` |
| `takes` | finished voice take (history) | `id`, `started_at`, `duration_ms`, `model`, `dest` (`note` = into an open note, `queue`, `dictation`), `heard` (0/1), `outcome` (`kept`, `drafted` = into an open note, `pasted`, `copied`, `empty`, `failed`), `app` (in front when it started) |
| `take_parts` | part of a take; a take splits when the selection changes (history) | `take_id`, `idx`, `anchor_kind`, `quote`, `element`, `raw` (as the model gave it), `final` (after cleanup and replacements), `note_id` (the note it was saved in) |
| `note_events` | thing that happened to a note, typed or spoken (history) | `id`, `note_id`, `at`, `kind` (`created`, `edited`, `deleted`, `pasted`, `copied`, `cleared`, `undone`), `app` (in front at the time: the paste target for `pasted`) |
| `imports` | old file that is done | `source`, `imported_at`, `found` (0/1) |

`anchor_kind` is `free`, `passage` (`quote` is the text) or `element` (`element` is JSON: `app`, `role`, `label`, `window`, `page`, `link`, `file`, `dom`, `frame`). Times are Unix milliseconds. `note_events` never holds note text, and cancelled takes leave no row. `note_id` outlives its `notes` row.

Query it read-only, also while the app runs:

```sh
db=~/Library/Application\ Support/Sendpoint/sendpoint.db

# The last 20 things said, where, and about what
sqlite3 -readonly -box "$db" "
  SELECT datetime(t.started_at / 1000, 'unixepoch', 'localtime') AS at, t.app, t.outcome, p.quote, p.final
  FROM takes t JOIN take_parts p ON p.take_id = t.id
  ORDER BY t.started_at DESC, p.idx LIMIT 20"

# Search everything said
sqlite3 -readonly "$db" "SELECT final FROM take_parts WHERE final LIKE '%deploy%'"

# Takes and minutes spoken per app
sqlite3 -readonly -box "$db" "
  SELECT app, count(*) AS takes, round(sum(duration_ms) / 60000.0, 1) AS minutes
  FROM takes GROUP BY app ORDER BY takes DESC"

# What became of spoken notes: the last event of each
sqlite3 -readonly -box "$db" "
  SELECT e.kind, count(*) AS notes FROM note_events e
  WHERE e.id IN (SELECT max(id) FROM note_events GROUP BY note_id)
    AND e.note_id IN (SELECT note_id FROM take_parts)
  GROUP BY e.kind"

# Per model: how often nothing came back, and how often cleanup changed the text
sqlite3 -readonly -box "$db" "
  SELECT t.model, count(DISTINCT t.id) AS takes,
    count(DISTINCT t.id) FILTER (WHERE t.outcome IN ('empty', 'failed')) AS no_text,
    count(*) FILTER (WHERE p.raw <> p.final) AS changed
  FROM takes t LEFT JOIN take_parts p ON p.take_id = t.id GROUP BY t.model"
```

Tests for all of this (`macos/store/*_test.mbt`, `--integration-smoke`) use temporary directories; never point one at the real database.

## Seeing the UI

In a fresh clone or worktree, bootstrap vendored dependencies first with `moon run - fetch-vendor < dev.mbtx`.

Workflow for any UI change (all offscreen, never steals focus):

1. **Before editing:** run `moon run dev.mbtx shots baseline` and read `.build/shots/all-states.png` (12 states in context) and `.build/shots/all-screens.png` (26 isolated components).
2. **After editing:** run `moon run dev.mbtx shots compare` and read the changed side-by-side pairs in `.build/shots-compare/` (or `.build/shots-compare/all-changes.png`).
3. **Motion only:** run `moon run dev.mbtx film [all|demo|states]` only when animation timing or transitions matter.

The **voice tab under the selected text** (`state-02-voice-recording`, `card-line-recording`) is the default voice look; the **pill (capsule)** (`state-09-fallback-voice-pill`, `card-recording`) is only the fallback when an app reports no usable selection position.

| State / Component | Shots | Drawn by | `core/` layout & state |
|---|---|---|---|
| Note beside passage (empty, drafting, multi-line) | `state-01-note-beside-passage`, `card-empty`, `card-drafting`, `card-note-two-lines` | `ui/view_note.mbt`, `macos/host/editor.mbt`, `macos/host/panels.mbt`, `macos/host/glass.mbt` | `pin_for_passage`, `card_by_passage`, `PassageTie::classify` |
| Voice tab (recording, transcribing, nothing heard, model download) | `state-02-voice-recording`, `state-03-voice-transcribing`, `state-10-voice-download`, `card-line-*`, `card-dictate-*`, `card-voice-setup-note` | `macos/host/underline.mbt` (`UnderlineView`), `ui/view_note.mbt` | `underline_for`, `voice_tab_frame`, `TabAnchor`, `floats_voice_tab`, `voice_tab_bar_heights`, `voice_tab_shimmer_alpha`, `approx_underline_usable`, `PassageTie::uses_underline` |
| Voice transcript beside passage | `state-04-voice-transcript`, `card-voice-preview-note` | `ui/view_note.mbt`, `macos/host/panels.mbt` | `pin_for_passage`, `card_by_passage`, `PassageTie::uses_underline` |
| Edge tally & paste undo (`⌘Z`) | `state-05-edge-tally`, `state-07-tally-undo`, `card-tally`, `card-tally-undo` | `macos/host/tally.mbt` (`TallyView`) | `tally_for`, `tick_widths`, `tally_size`, `tally_frame`, `tally_tick_frame` |
| Edge-tally slips (hover, editing) | `state-06-slips`, `card-tally-slips`, `card-tally-slips-editing` | `ui/view_slips.mbt`, `macos/host/tally.mbt` | `slips_layout`, `slip_height`, `slips_bridge_frame`, `SlipsHoverState::step` |
| Pointer-fallback note (with excerpt) | `state-08-pointer-note`, `card-note-pointer` | `ui/view_note.mbt`, `macos/host/panels.mbt` | `PassageTie::classify`, `PassageTie::beside_passage`, `card_by_passage` |
| Fallback voice capsule, preview & setup (no usable bounds / mic denied) | `state-09-fallback-voice-pill`, `state-11-mic-denied`, `card-recording`, `card-transcribing`, `card-voice-preview`, `card-voice-setup` | `ui/view_capture.mbt`, `macos/host/panels.mbt` | `PassageTie::uses_underline`, `approx_underline_usable`, `Pin::rest` |
| Notice pill | `card-notice` | `ui/view_toast.mbt`, `macos/host/panels.mbt` | `Pin::rest`, `shake_offset` |
| Element ring & chip (point notes) | `card-element-ring`, `card-element-voice` | `macos/host/ring.mbt` (`ElementRing`), `macos/host/underline.mbt` | `element_anchor`, `ElementAnchor::chip`, `approx_underline_usable` (via `element_tab_line`) |
| Settings & shortcut recorder | `state-12-settings`, `card-settings`, `card-settings-recording` | `ui/view_settings.mbt`, `macos/host/panels.mbt` | `Pin::rest`, `plan_transition` |

## Verification Commands (`dev.mbtx`)

**Focus rule:** Nothing a developer or agent runs may activate an app, make a window key, steal keyboard focus, or move the pointer. Stick to offscreen `shots`, `smoke`, and read-only `--selection-query-probe` / `--selection-rects` (never run on-screen demos or probes unattended).

- **`moon run dev.mbtx check`**: Runs `moon fmt --check`, MoonBit static checks & tests (native & js; `macos/store` native only), and `.mbti` drift check (the last gate fails while `.mbti` edits are uncommitted; that one failure is expected).
- **`moon run dev.mbtx build [release|debug]`**: Builds the production bundle (`dist/Sendpoint.app`), bundling native binaries, dylibs, frameworks, and resources.
- **`moon run dev.mbtx shots [baseline|compare]`**: Renders offscreen Retina PNG screenshots into `.build/shots/` (and the same set in Dark Mode into `.build/shots/dark/`, via the smoke runner's `--theme dark`; `compare` diffs both) — 26 isolated component shots + `all-screens.png`, and 12 in-context state shots (`state-01-note-beside-passage.png` .. `state-12-settings.png`) + `all-states.png`:
  - In-context states (`macos/smoke/states_stage.mbt`): `state-01-note-beside-passage.png`, `state-02-voice-recording.png`, `state-03-voice-transcribing.png`, `state-04-voice-transcript.png`, `state-05-edge-tally.png`, `state-06-slips.png`, `state-07-tally-undo.png`, `state-08-pointer-note.png`, `state-09-fallback-voice-pill.png`, `state-10-voice-download.png`, `state-11-mic-denied.png`, `state-12-settings.png`
  - Isolated components: `card-empty.png`, `card-drafting.png`, `card-note-two-lines.png`, `card-note-pointer.png`, `card-recording.png`, `card-transcribing.png`, `card-voice-preview.png`, `card-voice-setup.png`, `card-notice.png`, `card-line-recording.png`, `card-line-transcribing.png`, `card-line-nothing-heard.png`, `card-line-voice-setup.png`, `card-dictate-recording.png`, `card-dictate-paused.png`, `card-dictate-transcribing.png`, `card-voice-setup-note.png`, `card-voice-preview-note.png`, `card-element-ring.png`, `card-element-voice.png`, `card-tally.png`, `card-tally-undo.png`, `card-tally-slips.png`, `card-tally-slips-editing.png`, `card-settings.png`, `card-settings-recording.png`
  - `shots baseline` saves `.build/shots/` to `.build/shots-baseline/`; `shots compare` re-renders, reports changed/new/missing shots, and writes labelled side-by-side pairs plus `all-changes.png` to `.build/shots-compare/`.
- **`moon run dev.mbtx smoke`**: Executes app validation checks (`--bridge-check`, `--integration-smoke`, `--ui-smoke`).
- **`macos/smoke` probe flags** (`_build/native/release/build/texoport/sendpoint/macos/smoke/smoke.exe`):
  - `--selection-query-probe <pid>` (read-only): Times one AX selection capture followed by cached-element follow refreshes against `<pid>`.
  - `--element-at X Y [--pid P] [--tries N]` / `--element-under-pointer` (read-only): Hit-tests the element at a point (top-left global points; `--pid` asks that app alone, e.g. a window behind others) and prints timing, each chain node's attributes, the `headline()`, `paste_lines()` and frame.
  - `--appearance-probe` (read-only): Prints the app's `effectiveAppearance` and the theme `system_theme` picks.
  - `--selection-rects` (read-only): Prints the frontmost app's selection `bounds` and `last_line` rects.
  - `--transcribe-wav PATH [MODEL] [--cuts S1,S2,...]` (offscreen): Runs an audio file through the post-capture path (level gate, VAD, pause chunks, decode, cleanup), splitting at `--cuts` (seconds), and prints `heard speech` plus each part's `raw[i]` and `final[i]`. Downloads the model and VAD into `~/Library/Caches/app.sendpoint/models` if missing.
  - `--recording-query-probe`, `--frame-pacing`, `--margin-demo`, `--capsule-demo` (on-screen/manual only — show windows on screen; do not run unattended).
- **`moon run dev.mbtx fetch-vendor`**: Fetches pinned vendor SHAs and the pinned `sherpa-onnx` release (re-fetched when `sherpa_version` changes), strips unused OS packages, and generates objc2's Apple bindings locally (upstream has not published them for the pinned commit; about 10 minutes on first run, needs Xcode with the iOS, tvOS, visionOS and watchOS simulator SDKs). **Bootstrap on a fresh clone or worktree:** `moon run - fetch-vendor < dev.mbtx` (plain `moon run dev.mbtx ...` fails while `vendor/*` workspace members are missing).
- **`moon run dev.mbtx film [all|demo|states]`**: Records `docs/demo.webp` and `docs/states.webp` offscreen (windows parked at -30000,-30000; needs `img2webp`; reuses the same states stage as `shots`). Use only when motion matters.
- **`moon run dev.mbtx install`**: Builds, quits the running copy, installs to `/Applications/Sendpoint.app`, and relaunches it.

## After Every Change

Whenever you change the app and report the change to the user, first run `moon run dev.mbtx install` from the checkout or worktree you changed, so the user can try the new build right away. Do this without asking. If the install fails, report the failure instead of the change being ready.
