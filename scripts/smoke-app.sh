#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

export PATH="$HOME/.moon/bin:$HOME/.local/share/mise/shims:$PATH"
export OBJC2_SDKROOT="${OBJC2_SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"

APP="${1:-dist/Sendpoint.app}"
scripts/check-app.sh "$APP"

MBT_TARGET=macos moon build --target native --release macos/smoke
SMOKE_BIN="_build/native/release/build/texoport/sendpoint/macos/smoke/smoke.exe"

python3 - "$SMOKE_BIN" <<'PY'
import subprocess
import sys

def run_test(flag, expected_phrase):
    try:
        result = subprocess.run(
            [sys.argv[1], flag],
            capture_output=True, text=True, timeout=20,
        )
    except subprocess.TimeoutExpired:
        sys.exit(f"{flag} exceeded runner's 20-second timeout")
    print(result.stdout, end="")
    print(result.stderr, end="", file=sys.stderr)
    if result.returncode != 0:
        sys.exit(f"{flag} exited with status {result.returncode}")
    if expected_phrase not in result.stdout:
        sys.exit(f"{flag} exited without expected report '{expected_phrase}'")

run_test("--bridge-check", "Bridge check: passed")
run_test("--integration-smoke", "Integration smoke: passed (")
run_test("--ui-smoke", "UI smoke: passed")
PY
