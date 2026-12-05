#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p .build/shots
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}" ./build.sh release

dist/Sendpoint.app/Contents/MacOS/Sendpoint --ui-smoke --screenshot .build/shots
ls -lh .build/shots
