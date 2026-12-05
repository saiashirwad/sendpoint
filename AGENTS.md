# Sendpoint Engine & Contribution Guide

Sendpoint is a native macOS scratchpad and voice note utility built with a clean **2-language architecture**: **MoonBit** and **Rust**.

## Workspace Layout

- **`core/`**: Pure MoonBit platform-free domain logic, deeply immutable `Config` (`FixedArray`), pure `StringBuilder` / `@string.parse_int` / `@string.parse_double`, TOML configuration parser, and Markdown stack storage.
- **`ui/`**: MoonBit `UiNative` components including `card_app` and `readout_app`.
- **`macos/`**: Split into `macos/sys/` (C/ObjC stubs & FFI), `macos/host/` (AppKit panels, `NSTextView` editor, pasteboard fallback, `Host` trait, typed `IoError`), `macos/app/` (production executable), and `macos/smoke/` (standalone smoke/screenshot runner).
- **`dev.mbtx`**: MoonBit script-mode automation replacing all shell/Python build scripts.
- **`asr/`**: Rust `sendpoint_asr` library utilizing pinned `qwen3_asr` with Candle Metal for local `Qwen3-ASR-1.7B` voice transcription, built with thin LTO release profile (`cdylib`).
- **`vendor/`**: Pinned MoonBit dependencies (excluding unused OS packages like `mbt-linux`, `mbt-jni`, `mbt-win32`).

## Architecture & State Machine

- Pure transition testing: Domain models and state transitions are exhaustively tested in MoonBit (`core/` and `ui/`).
- Configuration: Live-polled TOML configuration at `~/.config/sendpoint/config.toml`.
- Stacks: 4 persistent Markdown stacks stored under `~/Library/Application Support/Sendpoint/stack-1..4.md`.

## Verification Commands (`dev.mbtx`)

- **`moon run dev.mbtx check`**: Runs `moon fmt --check`, MoonBit static checks & tests (native & js), `.mbti` drift check, C stub ASan/UBSan test, and `cargo check` concurrently.
- **`moon run dev.mbtx build [release|debug]`**: Builds the production bundle (`dist/Sendpoint.app`) concurrently, bundling native binaries, dylibs, frameworks, and resource bundles.
- **`moon run dev.mbtx shots`**: Renders offscreen Retina PNG screenshots into `.build/shots/` for visual regression testing.
- **`moon run dev.mbtx fetch-vendor`**: Fetches pinned vendor SHAs and strips unused OS packages. **Bootstrap on a fresh clone:** `moon run - fetch-vendor < dev.mbtx` (plain `moon run dev.mbtx ...` fails while `vendor/*` workspace members are missing).
- **`moon run dev.mbtx film`**: Records `docs/demo.svg` + `docs/demo.mp4` offscreen (windows parked at -30000,-30000, no focus steal; MP4 needs `ffmpeg`).
- **`moon run dev.mbtx smoke`**: Executes app validation checks (`--bridge-check`, `--integration-smoke`, `--ui-smoke`).
- **`moon run dev.mbtx install`**: Builds, quits the running copy, installs to `/Applications/Sendpoint.app`, and relaunches it.

## After Every Change

Whenever you change the app and report the change to the user, first run `moon run dev.mbtx install` from the checkout or worktree you changed, so the user can try the new build right away. Do this without asking. If the install fails, report the failure instead of the change being ready.
