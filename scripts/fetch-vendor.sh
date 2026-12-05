#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p vendor

# Pinned commits for reproducible builds (Mac/JS subset; excludes linux/jni/win32).
REPOS=(
  "mbt-ui-native|f2e171435326da67bd05c9115174267d6dfd8770"
  "mbt-ui|4cb90988a54bf97435f3ad777e0238ca2201699e"
  "mbt-reactive|3ad250c1b55d257f25c9a27b3ce9a4872e52bdb5"
  "mbt-reconciler|8c075f0d0e9e479814d6b9055d6f7273730e7b3d"
  "mbt-taffy|d086ef345be9d960618c321b6eda14eb5769e492"
  "mbt-tailwind|25b72569de9c107311c939a9307ee63663ee9b02"
  "mbt-fabric|5fcd9092296ba21350016468c2a6f62ac50c530a"
  "mbt-objc2|3fd4e36f32fb817c7a134a130c9ea0dc97969dc7"
  "mbt-js|20bb779d454e574d76085d6204a8a90ba9970d7f"
)
OBJC2_GENERATED_SHA="3d87f9cae70a6e270ad80371773f2ca43db6a490"

clone_pinned() {
  local repo="$1"
  local sha="$2"
  local dir="vendor/$repo"
  if [ ! -d "$dir/.git" ]; then
    echo "Cloning opraying/$repo ($sha)..."
    git init -q "$dir"
    git -C "$dir" remote add origin "https://github.com/opraying/${repo}.git"
  fi
  if [ "$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)" != "$sha" ]; then
    git -C "$dir" fetch --depth 1 origin "$sha"
    git -C "$dir" checkout -q --detach "$sha"
  fi
  if [ "$repo" = "mbt-objc2" ]; then
    git -C "$dir" submodule sync -q
    if [ ! -d "$dir/generated/.git" ] && [ ! -f "$dir/generated/.git" ]; then
      git -C "$dir" submodule update --init --depth 1 generated
    fi
    if [ "$(git -C "$dir/generated" rev-parse HEAD 2>/dev/null || true)" != "$OBJC2_GENERATED_SHA" ]; then
      git -C "$dir/generated" fetch --depth 1 origin "$OBJC2_GENERATED_SHA"
      git -C "$dir/generated" checkout -q --detach "$OBJC2_GENERATED_SHA"
    fi
  fi
}

pids=()
for entry in "${REPOS[@]}"; do
  IFS='|' read -r repo sha <<< "$entry"
  clone_pinned "$repo" "$sha" &
  pids+=($!)
done

for pid in "${pids[@]+"${pids[@]}"}"; do
  wait "$pid"
done

# Drop unused Linux/Android/Windows vendor checkouts & deps so moon never spawns
# their Node prebuild scripts on every native/js check.
rm -rf vendor/mbt-linux vendor/mbt-jni vendor/mbt-win32
rm -rf \
  vendor/mbt-ui-native/UiGtk \
  vendor/mbt-ui-native/UiAndroid \
  vendor/mbt-ui-native/UiWin32 \
  vendor/mbt-ui-native/examples/notebook/linux \
  vendor/mbt-ui-native/examples/notebook/android \
  vendor/mbt-ui-native/examples/notebook/windows \
  vendor/mbt-ui-native/examples/notebook/win32

python3 - <<'PY'
from pathlib import Path
mod_path = Path("vendor/mbt-ui-native/moon.mod")
if mod_path.exists():
    lines = mod_path.read_text().splitlines(keepends=True)
    filtered = [
        l for l in lines
        if not any(dep in l for dep in ('"opraying/linux@', '"opraying/jni@', '"opraying/win32@'))
    ]
    new_txt = "".join(filtered)
    if new_txt != "".join(lines):
        mod_path.write_text(new_txt)
PY
