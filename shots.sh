#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p .build/shots
if [ ! -x dist/Sendpoint.app/Contents/MacOS/Sendpoint ]; then
    CODESIGN_IDENTITY=- ./build.sh release
fi

dist/Sendpoint.app/Contents/MacOS/Sendpoint --ui-smoke --screenshot .build/shots
ls -lh .build/shots
