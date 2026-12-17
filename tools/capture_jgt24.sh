#!/usr/bin/env bash
set -euo pipefail
if [[ $# -ne 3 ]]; then
  echo "Usage: bash tools/capture_jgt24.sh BASELINE CANDIDATE OUTPUT" >&2
  exit 2
fi
baseline="$(realpath -e -- "$1")"
candidate="$(realpath -e -- "$2")"
output="$(realpath -m -- "$3")"
[[ "$(git -C "$baseline" rev-parse HEAD)" == "3392eab30d410f11b71fe527ab48f9d850194761" ]]
for tree in "$baseline" "$candidate"; do
  case "$output/" in "$tree/"*|/) exit 2;; esac
done
mkdir -- "$output"
scratch="$(mktemp -d -- "$output/.scratch.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
for revision in before after; do
  tree="$baseline"
  if [[ "$revision" == after ]]; then tree="$candidate"; fi
  for mode in configured fallback; do
    run="$scratch/$revision-$mode"
    project="$run/project"
    python3 -B "$candidate/tools/verify_jgt7.py" stage "$tree" "$project" configured
    if [[ "$mode" == fallback ]]; then
      python3 -B -c 'import json, pathlib, sys; p = pathlib.Path(sys.argv[1]); data = json.loads(p.read_text()); data["atlas"] = "res://assets/tiles/world_tiles.png"; p.write_text(json.dumps(data, indent=2) + "\n")' "$project/data/tilesets/floor1.json"
    fi
    mkdir -p "$project/tools" "$run/user" "$run/config" "$run/cache"
    cp "$candidate/tools/capture_jgt11.gd" "$candidate/tools/capture_jgt11.gd.uid" "$candidate/tools/capture_jgt24.gd" "$candidate/tools/capture_jgt24.gd.uid" "$project/tools/"
    destination="$output/$revision-$mode"
    mkdir "$destination"
    (
      cd "$project"
      export XDG_DATA_HOME="$run/user" XDG_CONFIG_HOME="$run/config" XDG_CACHE_HOME="$run/cache"
      tools/godot --headless --audio-driver Dummy --import > "$output/$revision-$mode-import.log" 2>&1
      xvfb-run -a -s '-screen 0 1600x900x24' tools/godot --audio-driver Dummy --rendering-method gl_compatibility --rendering-driver opengl3 --resolution 1280x720 --fixed-fps 30 --script res://tools/capture_jgt24.gd -- "$destination" "$mode" "$revision" > "$output/$revision-$mode.log" 2>&1
    )
  done
done
python3 -B "$candidate/tools/verify_jgt24.py" captures "$output"
