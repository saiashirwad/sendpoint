#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="Sendpoint"
SRC="dist/${APP_NAME}.app"
DEST="/Applications/${APP_NAME}.app"

./build.sh

echo "==> Quitting any running copy"
pkill -x "Sendpoint" 2>/dev/null || true
for _ in $(seq 1 40); do
    pgrep -x "Sendpoint" >/dev/null 2>&1 || break
    sleep 0.1
done
if pgrep -x "Sendpoint" >/dev/null 2>&1; then
    echo "    Existing copy did not quit; stopping it now"
    pkill -KILL -x "Sendpoint"
fi

echo "==> Installing to ${DEST}"
rm -rf "$DEST"
cp -R "$SRC" "$DEST"

echo "==> Launching"
open -n "$DEST"
for _ in $(seq 1 40); do
    pgrep -x "Sendpoint" >/dev/null 2>&1 && break
    sleep 0.1
done
pgrep -x "Sendpoint" >/dev/null 2>&1 || {
    echo "Launch failed: Sendpoint did not start" >&2
    exit 1
}

echo
echo "Look for the ✎ in the menu bar."
