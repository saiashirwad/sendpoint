#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

export PATH="$HOME/.moon/bin:$HOME/.local/share/mise/shims:$PATH"

if [ ! -d vendor/mbt-ui-native/.git ]; then
    scripts/fetch-vendor.sh
fi

export OBJC2_SDKROOT="${OBJC2_SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"

pids=()

(
    MBT_TARGET=macos moon check --deny-warn --target native core ui macos &&
    MBT_TARGET=macos moon test --target native core ui &&
    MBT_TARGET=js moon check --deny-warn --target js core ui &&
    MBT_TARGET=js moon test --target js core ui
) &
pids+=($!)

cargo check --manifest-path asr/Cargo.toml &
pids+=($!)

rc=0
for pid in "${pids[@]}"; do
    wait "$pid" || rc=1
done
exit "$rc"
