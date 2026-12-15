#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
if [[ $# -ne 1 || -z "$1" ]]; then
  echo "Usage: bash tools/capture_jgt1.sh /tmp/los-jgt1" >&2
  exit 2
fi
output="$(realpath -m -- "$1")"
case "$output/" in
  "$repo/"*|/)
    echo "Choose an output directory outside the worktree." >&2
    exit 2
    ;;
esac
if [[ -e "$output" ]]; then
  if [[ ! -d "$output" || -n "$(find "$output" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
    echo "Choose a new or empty output directory." >&2
    exit 2
  fi
fi
"$repo/tools/godot" --version
command -v xvfb-run >/dev/null || { echo "xvfb-run is required." >&2; exit 1; }
python3 -c 'from PIL import Image' || { echo "Pillow is required for native-size pairs." >&2; exit 1; }
mkdir -p -- "$output"
for mode in baseline a b; do
  timeout --kill-after=5s 180s xvfb-run -a -s "-screen 0 1600x900x24" "$repo/tools/godot" \
    --path "$repo" --rendering-driver opengl3 --resolution 1280x720 res://scenes/jgt1_preview.tscn \
    -- --jgt1-output="$output/$mode" --jgt1-mode="$mode"
done
python3 "$repo/tools/pair_jgt1.py" "$output"
