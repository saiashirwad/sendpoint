#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

CONFIGURATION="${1:-release}"
APP="dist/Sendpoint.app"

export PATH="$HOME/.moon/bin:$HOME/.local/share/mise/shims:$PATH"

if [ ! -d vendor/mbt-ui-native/.git ]; then
    scripts/fetch-vendor.sh
fi

if [ "$CONFIGURATION" == "release" ]; then
    cargo build --manifest-path asr/Cargo.toml --release
    ASR_LIB="asr/target/release/libsendpoint_asr.dylib"
else
    cargo build --manifest-path asr/Cargo.toml
    ASR_LIB="asr/target/debug/libsendpoint_asr.dylib"
fi

swift build --package-path bridge -c "$CONFIGURATION" --product SendpointBridge
BRIDGE_BIN_DIR=$(swift build --package-path bridge -c "$CONFIGURATION" --show-bin-path)

if [ "$CONFIGURATION" == "release" ]; then
    MBT_TARGET=macos moon build --target native --release macos
    MACOS_EXE="_build/native/release/build/texoport/sendpoint/macos/macos.exe"
else
    MBT_TARGET=macos moon build --target native macos
    MACOS_EXE="_build/native/debug/build/texoport/sendpoint/macos/macos.exe"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"

cp "$MACOS_EXE" "$APP/Contents/MacOS/Sendpoint"
cp "$BRIDGE_BIN_DIR/libSendpointBridge.dylib" "$APP/Contents/Frameworks/libSendpointBridge.dylib"
cp "$ASR_LIB" "$APP/Contents/Frameworks/libsendpoint_asr.dylib"

# Copy any bundles from bridge bin dir if present
for bundle in "$BRIDGE_BIN_DIR"/*.bundle; do
    if [ -d "$bundle" ]; then
        ditto "$bundle" "$APP/Contents/Resources/$(basename "$bundle")"
        ditto "$bundle" "$APP/Contents/Frameworks/$(basename "$bundle")"
    fi
done

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
mkdir -p "$APP/Contents/Resources/Fonts"
cp Resources/Fonts/*.ttf "$APP/Contents/Resources/Fonts/"

/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(git rev-list --count HEAD 2>/dev/null || echo 1)" "$APP/Contents/Info.plist"
if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi

install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/Sendpoint" 2>/dev/null || true

IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F '"' '/Developer ID Application|Apple Development/ { print $2; exit }')}"
SIGN_ID="${IDENTITY:-"-"}"
TIMESTAMP=--timestamp=none
[[ "$SIGN_ID" == "Developer ID Application"* ]] && TIMESTAMP=--timestamp
RUNTIME_OPTS=()
if [ "$SIGN_ID" != "-" ]; then
    RUNTIME_OPTS=(--options runtime)
fi

codesign --force ${RUNTIME_OPTS[@]+"${RUNTIME_OPTS[@]}"} --sign "$SIGN_ID" "$APP/Contents/Frameworks/libsendpoint_asr.dylib"
codesign --force ${RUNTIME_OPTS[@]+"${RUNTIME_OPTS[@]}"} --sign "$SIGN_ID" "$APP/Contents/Frameworks/libSendpointBridge.dylib"
codesign --force ${RUNTIME_OPTS[@]+"${RUNTIME_OPTS[@]}"} "$TIMESTAMP" \
    --entitlements Resources/Sendpoint.entitlements --sign "$SIGN_ID" "$APP"

scripts/check-app.sh "$APP"
echo "Built $APP (signed: ${IDENTITY:-ad-hoc})"
