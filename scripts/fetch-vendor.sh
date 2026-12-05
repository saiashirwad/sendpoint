#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p vendor
REPOS=(
  mbt-ui-native
  mbt-ui
  mbt-reactive
  mbt-reconciler
  mbt-taffy
  mbt-tailwind
  mbt-fabric
  mbt-objc2
  mbt-linux
  mbt-jni
  mbt-win32
  mbt-js
)

pids=()
for repo in "${REPOS[@]}"; do
  if [ ! -d "vendor/$repo/.git" ]; then
    echo "Cloning opraying/$repo..."
    git clone --depth 1 --recurse-submodules --shallow-submodules "https://github.com/opraying/${repo}.git" "vendor/${repo}" &
    pids+=($!)
  elif [ -f "vendor/$repo/.gitmodules" ]; then
    git -C "vendor/$repo" submodule update --init --depth 1 &
    pids+=($!)
  fi
done

for pid in "${pids[@]+"${pids[@]}"}"; do
  wait "$pid"
done
