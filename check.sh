#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

export PATH="$HOME/.moon/bin:$HOME/.local/share/mise/shims:$PATH"

if [ ! -d vendor/mbt-ui-native/.git ]; then
    scripts/fetch-vendor.sh
fi

MBT_TARGET=macos moon check --deny-warn --target native core ui macos
MBT_TARGET=js moon check --deny-warn --target js core ui
MBT_TARGET=macos moon test --target native core ui
MBT_TARGET=js moon test --target js core ui
cargo check --manifest-path asr/Cargo.toml
swift build --package-path bridge
