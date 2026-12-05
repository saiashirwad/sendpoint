# Sendpoint Engine & Contribution Guide

Sendpoint is a native macOS scratchpad and voice note utility built with MoonBit, Rust, Swift, and Objective-C.

## Workspace Layout

- **`core/`**: Pure MoonBit platform-free domain logic, TOML configuration parser, Markdown stack storage and data transformations.
- **`ui/`**: MoonBit `UiNative` components including `card_app` and `readout_app`.
- **`macos/`**: MoonBit `UiAppKit` host application and Objective-C bridge stubs.
- **`bridge/`**: Swift `SendpointBridge` dylib handling Carbon global hotkeys, Accessibility (AX) text selection observation, and `AVAudioEngine` audio capture.
- **`asr/`**: Rust `sendpoint_asr` library utilizing Candle Metal for local `Qwen3-ASR-1.7B` voice transcription.

## Architecture & State Machine

- Pure transition testing: Domain models and state transitions are exhaustively tested in MoonBit (`core/` and `ui/`).
- Configuration: Live-polled TOML configuration at `~/.config/sendpoint/config.toml`.
- Stacks: 4 persistent Markdown stacks stored under `~/Library/Application Support/Sendpoint/stack-1..4.md`.

## Verification Commands

- **`./check.sh`**: Runs MoonBit static checks (native & js targets), test suites, Rust cargo check, and Swift build check.
- **`./build.sh`**: Builds the production bundle (`dist/Sendpoint.app`) including compiled native binaries, dylibs, frameworks, and resource bundles.
- **`./scripts/smoke-app.sh`**: Executes app validation checks (`--bridge-check`, `--integration-smoke`, `--ui-smoke`).
- **`./shots.sh`**: Renders screens for visual regression testing.
- **`./install.sh`**: Installs the built application.
