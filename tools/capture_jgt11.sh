#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "Usage: bash tools/capture_jgt11.sh BASELINE_CHECKOUT CANDIDATE_CHECKOUT EXTERNAL_OUTPUT_DIR" >&2
  exit 2
fi
baseline="$(realpath -e -- "$1")"
candidate="$(realpath -e -- "$2")"
output="$(realpath -m -- "$3")"
for tree in "$baseline" "$candidate"; do
  test -d "$tree"
  case "$output/" in
    "$tree/"*|/)
      echo "Choose an output directory outside both checkouts." >&2
      exit 2
      ;;
  esac
done
mkdir -p -- "$(dirname -- "$output")"
mkdir -- "$output"
scratch="$(mktemp -d -- "$output/.scratch.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

capture="$scratch/capture_jgt11.gd"
cp -- "$candidate/tools/capture_jgt11.gd" "$capture"
stone="$candidate/assets/tiles/stonework.png"
test "$(realpath -e -- "$stone")" = "$stone"

run_logged() {
  local log="$1" status=0
  shift
  "$@" 2>&1 | tee "$log" || status=$?
  if rg -n 'ERROR:|Parse Error|Failed to (load|compile)' "$log" || [[ "$status" -ne 0 ]]; then
    echo "Capture command failed. See $log." >&2
    return 1
  fi
}

for revision in before after; do
  tree="$baseline"
  if [[ "$revision" == after ]]; then tree="$candidate"; fi
  for mode in configured fallback; do
    (
      run_dir="$scratch/$revision-$mode"
      project="$run_dir/project"
      python3 -B "$candidate/tools/verify_jgt7.py" stage "$tree" "$project" "$mode"
      if [[ "$revision" == after ]]; then
        cp -- "$stone" "$project/assets/tiles/stonework.png"
      fi
      cd "$project"
      export XDG_DATA_HOME="$run_dir/user" XDG_CONFIG_HOME="$run_dir/config" XDG_CACHE_HOME="$run_dir/cache"
      destination="$output/$revision-$mode"
      mkdir -- "$destination"
      run_logged "$destination-import.log" timeout --kill-after=5s 180s         tools/godot --headless --audio-driver Dummy --import
      run_logged "$destination-check.log" timeout --kill-after=5s 60s         tools/godot --headless --audio-driver Dummy --script "$capture" --check-only
      run_logged "$destination.log" timeout --kill-after=5s 300s         xvfb-run -a -s '-screen 0 1600x900x24'         tools/godot --audio-driver Dummy --rendering-method gl_compatibility --rendering-driver opengl3         --resolution 1280x720 --fixed-fps 30 --script "$capture"         -- "$destination" "$mode" "$revision"
    )
  done
done

python3 -B "$candidate/tools/verify_jgt11.py" captures "$output"
