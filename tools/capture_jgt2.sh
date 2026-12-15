#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
if [[ $# -ne 1 || -z "$1" ]]; then
  echo "Usage: bash tools/capture_jgt2.sh /tmp/los-jgt2" >&2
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
mkdir -p -- "$output"
for site in meadow town; do
  for mode in current prototype staged; do
    log="$output/$site-$mode.log"
    timeout --kill-after=5s 600s xvfb-run -a -s "-screen 0 1600x900x24" "$repo/tools/godot" \
      --path "$repo" --rendering-driver opengl3 --resolution 1280x720 res://scenes/jgt2_preview.tscn \
      -- --jgt2-output="$output/$site/$mode" --jgt2-mode="$mode" --jgt2-site="$site" 2>&1 | tee "$log"
    if grep -E 'SCRIPT ERROR|Parse Error|Failed to (load|compile) script' "$log" >/dev/null; then
      echo "Godot script error in $site/$mode. See $log." >&2
      exit 1
    fi
  done
done
python3 - "$output" <<'PY'
import json
import math
import sys
from pathlib import Path

directions = {"south": (0, 1), "north": (0, -1), "east": (1, 0), "west": (-1, 0)}
routes = set(directions) | {"east-west"}
position_tolerance_px = 0.05


def verify_route(directory, route, frames, center, step):
    turn = route == "east-west"
    walk_end = 119 if turn else 78
    if len(frames) != walk_end + 8:
        raise SystemExit(f"Incomplete route {directory / route}")
    x, y = center
    distance = 0.0
    site, mode = directory.parent.name, directory.name
    for tick, sample in enumerate(frames):
        if not turn:
            heading = route
        elif tick < 78:
            heading = "east"
        else:
            heading = "west"
        walking = 37 <= tick < walk_end
        action = "walk" if walking else "idle"
        if walking:
            dx, dy = directions[heading]
            x += dx * step
            y += dy * step
            distance += step
        frame_count = 8 if walking else 5
        px, py = sample["player_world"]
        location = f"{site}/{mode}/{route} tick {tick}"
        if sample["tick"] != tick:
            raise SystemExit(f"Invalid sample tick for {location}: got {sample['tick']}")
        if sample["direction"] != heading:
            raise SystemExit(f"Invalid direction for {location}: expected {heading}")
        if sample["action"] != action:
            raise SystemExit(f"Invalid action for {location}: expected {action}")
        if not 0 <= sample["frame"] < frame_count:
            raise SystemExit(f"Invalid frame for {location}: expected 0 to {frame_count - 1}")
        if not 0 <= sample["current_frame"] < frame_count:
            raise SystemExit(f"Invalid current_frame for {location}: expected 0 to {frame_count - 1}")
        if not math.isclose(px, x, rel_tol=0, abs_tol=position_tolerance_px):
            raise SystemExit(f"Invalid player_world x for {location}: expected {x} px, got {px} px")
        if not math.isclose(py, y, rel_tol=0, abs_tol=position_tolerance_px):
            raise SystemExit(f"Invalid player_world y for {location}: expected {y} px, got {py} px")
        if not math.isclose(sample["distance_tiles"] * 32, distance, rel_tol=0, abs_tol=1e-6):
            raise SystemExit(f"Invalid distance_tiles for {location}: expected {distance / 32}")
        if mode == "staged" and not sample.get("pose"):
            raise SystemExit(f"Missing staged pose for {location}")
        path = directory / route / f"{tick:03d}.png"
        if not path.is_file():
            raise SystemExit(f"Missing native frame {path}")
        sample.pop("pose", None)
        sample.pop("frame")


root = Path(sys.argv[1])
for site in ("meadow", "town"):
    reference = None
    for mode in ("current", "prototype", "staged"):
        directory = root / site / mode
        manifest = json.loads((directory / "manifest.json").read_text())
        if manifest.pop("mode") != mode:
            raise SystemExit(f"Invalid manifest mode for {site}/{mode}: expected {mode}")
        if manifest["site"] != site:
            raise SystemExit(f"Invalid manifest site for {site}/{mode}: expected {site}")
        if manifest["viewport"] != [1280, 720]:
            raise SystemExit(f"Invalid manifest viewport for {site}/{mode}: expected 1280x720")
        if manifest["zoom"] != 1:
            raise SystemExit(f"Invalid manifest zoom for {site}/{mode}: expected 1")
        if manifest["tile_px"] != 32:
            raise SystemExit(f"Invalid manifest tile_px for {site}/{mode}: expected 32")
        if manifest["tick_hz"] != 30:
            raise SystemExit(f"Invalid manifest tick_hz for {site}/{mode}: expected 30")
        if set(manifest["routes"]) != routes:
            raise SystemExit(f"Invalid manifest routes for {site}/{mode}: expected {', '.join(sorted(routes))}")
        for route, frames in manifest["routes"].items():
            verify_route(directory, route, frames, manifest["camera_center"], 4 * 32 / 30)
        if reference is None:
            reference = manifest
        elif reference != manifest:
            raise SystemExit(f"Framing or tick mismatch for {site}/{mode}")
PY
