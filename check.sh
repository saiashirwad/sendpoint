#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

export PATH="$HOME/.moon/bin:$HOME/.local/share/mise/shims:$PATH"

if [ ! -d vendor/mbt-ui-native/.git ]; then
    scripts/fetch-vendor.sh
fi

export OBJC2_SDKROOT="${OBJC2_SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"

PKGS=(core ui macos/sys macos/host macos/app macos/smoke)

pids=()

(
    moon fmt --check "${PKGS[@]}" &&
    MBT_TARGET=macos moon check --deny-warn --target native "${PKGS[@]}" &&
    MBT_TARGET=macos moon test --target native core ui &&
    MBT_TARGET=js moon check --deny-warn --target js core ui &&
    MBT_TARGET=js moon test --target js core ui &&
    MBT_TARGET=macos moon info --target native "${PKGS[@]}" &&
    if command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        mbti_files=()
        for p in "${PKGS[@]}"; do
            [ -f "$p/pkg.generated.mbti" ] && mbti_files+=("$p/pkg.generated.mbti")
        done
        if [ "${#mbti_files[@]}" -gt 0 ]; then
            if git ls-files --error-unmatch "${mbti_files[@]}" >/dev/null 2>&1; then
                git diff --exit-code -- "${mbti_files[@]}" || {
                    echo "Error: pkg.generated.mbti drifted; run 'moon info' and commit the update." >&2
                    exit 1
                }
            fi
        fi
    fi
) &
pids+=($!)

(
    mkdir -p .build
    cc -fsanitize=address,undefined -fno-omit-frame-pointer -Wall -Wextra -Werror \
        -DSP_TEST_NO_APPKIT -x c macos/sys/stub_events.m macos/sys/asan_test.c \
        -lpthread -o .build/asan_test &&
    .build/asan_test
) &
pids+=($!)

cargo check --manifest-path asr/Cargo.toml &
pids+=($!)

rc=0
for pid in "${pids[@]}"; do
    wait "$pid" || rc=1
done
exit "$rc"
