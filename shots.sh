#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

export PATH="$HOME/.moon/bin:$HOME/.local/share/mise/shims:$PATH"
export OBJC2_SDKROOT="${OBJC2_SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"

mkdir -p .build/shots
MBT_TARGET=macos moon build --target native --release macos/smoke
_build/native/release/build/texoport/sendpoint/macos/smoke/smoke.exe --ui-smoke --screenshot .build/shots
ls -lh .build/shots
