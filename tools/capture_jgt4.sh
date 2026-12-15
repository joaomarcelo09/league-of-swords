#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "Usage: bash tools/capture_jgt4.sh BASELINE_CHECKOUT CANDIDATE_CHECKOUT EXTERNAL_OUTPUT_DIR" >&2
  exit 2
fi
baseline="$(realpath -- "$1")"
candidate="$(realpath -- "$2")"
output="$(realpath -m -- "$3")"
for checkout in "$baseline" "$candidate"; do
  case "$output/" in
    "$checkout/"*|/)
      echo "Choose an output directory outside both checkouts." >&2
      exit 2
      ;;
  esac
done
if [[ -e "$output" && ( ! -d "$output" || -n "$(find "$output" -mindepth 1 -maxdepth 1 -print -quit)" ) ]]; then
  echo "Choose a new or empty output directory." >&2
  exit 2
fi

capture="$candidate/tools/capture_jgt4.gd"
mkdir -p -- "$output"
for revision in before after; do
  checkout="$baseline"
  if [[ "$revision" == after ]]; then
    checkout="$candidate"
  fi
  for terrain in grass path; do
    target="$output/$revision/$terrain"
    mkdir -p -- "$target"
    log="$target/godot.log"
    timeout --kill-after=5s 180s xvfb-run -a -s "-screen 0 1600x900x24" "$checkout/tools/godot" \
      --path "$checkout" --audio-driver Dummy --rendering-driver opengl3 --resolution 1280x720 --script "$capture" \
      -- "$terrain" "$target" 2>&1 | tee "$log"
    if grep -E 'ERROR:|Parse Error|Failed to (load|compile)' "$log" >/dev/null; then
      echo "Godot errors in $log" >&2
      exit 1
    fi
    for tick in {000..097}; do
      if [[ ! -s "$target/$tick.png" ]]; then
        echo "Missing frame $tick in $target" >&2
        exit 1
      fi
    done
    if [[ ! -s "$target/trace.json" ]]; then
      echo "Missing capture trace in $target" >&2
      exit 1
    fi
  done
done

python3 - "$output" <<'PY'
import sys
from pathlib import Path

output = Path(sys.argv[1])
for terrain in ("grass", "path"):
    before = output / "before" / terrain / "trace.json"
    after = output / "after" / terrain / "trace.json"
    try:
        matches = before.read_bytes() == after.read_bytes()
    except OSError as error:
        raise SystemExit(f"Cannot compare {terrain} traces: {error}")
    if not matches:
        raise SystemExit(f"Trace mismatch on {terrain}: {before} differs from {after}")
PY
