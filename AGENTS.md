# Sendpoint Engine & Contribution Guide

Sendpoint is a native macOS scratchpad and voice note utility built with a clean **2-language architecture**: **MoonBit** and **Rust**.

## Workspace Layout

- **`core/`**: Pure MoonBit platform-free domain logic, deeply immutable `Config` (`FixedArray`), pure `StringBuilder` / `@string.parse_int` / `@string.parse_double`, TOML configuration parser, and Markdown stack storage.
- **`ui/`**: MoonBit `UiNative` components including `card_app` and `readout_app`.
- **`macos/`**: MoonBit `UiAppKit` host application implementing macOS AppKit panels, `NSTextView` note editor, `NSPasteboard` selection fallback, and `NSFileManager` / `NSProcessInfo` platform helpers in pure MoonBit via `opraying/objc2`. Also contains a tiny non-ARC C/ObjC stub `macos/native_stub.m` for Carbon hotkeys, AVAudioEngine 16kHz audio tap, AXUIElement selection read, CGEvent keystrokes, and `dlopen` background worker thread for `libsendpoint_asr.dylib`.
- **`asr/`**: Rust `sendpoint_asr` library utilizing pinned `qwen3_asr` with Candle Metal for local `Qwen3-ASR-1.7B` voice transcription, built with thin LTO release profile (`cdylib`).
- **`vendor/`**: Pinned MoonBit dependencies (excluding unused OS packages like `mbt-linux`, `mbt-jni`, `mbt-win32`).

## Architecture & State Machine

- Pure transition testing: Domain models and state transitions are exhaustively tested in MoonBit (`core/` and `ui/`).
- Configuration: Live-polled TOML configuration at `~/.config/sendpoint/config.toml`.
- Stacks: 4 persistent Markdown stacks stored under `~/Library/Application Support/Sendpoint/stack-1..4.md`.

## Verification Commands & Scripts

- **`./check.sh`**: Runs MoonBit static checks (native & js targets), test suites, and Rust checks concurrently (exporting `OBJC2_SDKROOT`).
- **`./build.sh`**: Builds the production bundle (`dist/Sendpoint.app`) concurrently, bundling native binaries, dylibs, frameworks, and resource bundles.
- **`./shots.sh`**: Renders offscreen Retina PNG screenshots into `.build/shots/` for visual regression testing.
- **`./scripts/fetch-vendor.sh`**: Fetches pinned vendor SHAs and strips unused OS packages.
- **`./scripts/smoke-app.sh`**: Executes app validation checks (`--bridge-check`, `--integration-smoke`, `--ui-smoke`).
- **`./install.sh`**: Builds, quits the running copy, installs to `/Applications/Sendpoint.app`, and relaunches it.

## After Every Change

Whenever you change the app and report the change to the user, first run `./install.sh` from the checkout or worktree you changed, so the user can try the new build right away. Do this without asking. If the install fails, report the failure instead of the change being ready.
