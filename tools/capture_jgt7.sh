#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "Usage: bash tools/capture_jgt7.sh BASELINE_CHECKOUT CANDIDATE_CHECKOUT EXTERNAL_OUTPUT_DIR" >&2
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
if ! mkdir -- "$output"; then
  echo "Choose a new output directory." >&2
  exit 2
fi
scratch="$(mktemp -d -- "$output/.scratch.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

capture="$output/capture.gd"
helper="$candidate/tools/capture_jgt7.gd"
test -f "$helper"
test "$(realpath -e -- "$helper")" = "$helper"
cp -- "$helper" "$capture"

for revision in before after; do
  tree="$baseline"
  if [[ "$revision" == after ]]; then tree="$candidate"; fi
  for mode in configured fallback; do
    (
      run_dir="$scratch/$revision-$mode"
      project="$run_dir/project"
      python3 -B "$candidate/tools/verify_jgt7.py" stage "$tree" "$project" "$mode"
      cd "$project"
      export XDG_DATA_HOME="$run_dir/user" XDG_CONFIG_HOME="$run_dir/config" XDG_CACHE_HOME="$run_dir/cache"
      destination="$output/$revision-$mode"
      mkdir -- "$destination"
      import_log="$destination-import.log"
      import_status=0
      timeout --kill-after=5s 180s tools/godot --headless --audio-driver Dummy --import \
        2>&1 | tee "$import_log" || import_status=$?
      if rg -n 'ERROR:|Parse Error|Failed to (load|compile)' "$import_log" || [[ "$import_status" -ne 0 ]]; then
        echo "Scratch import failed. See $import_log." >&2
        exit 1
      fi
      check_log="$destination-check.log"
      check_status=0
      timeout --kill-after=5s 60s tools/godot --headless --audio-driver Dummy \
        --script "$capture" --check-only 2>&1 | tee "$check_log" || check_status=$?
      if rg -n 'ERROR:|Parse Error|Failed to (load|compile)' "$check_log" || [[ "$check_status" -ne 0 ]]; then
        echo "Scratch capture check failed. See $check_log." >&2
        exit 1
      fi
      log="$destination.log"
      capture_status=0
      timeout --kill-after=5s 240s xvfb-run -a -s '-screen 0 1600x900x24' \
        tools/godot --audio-driver Dummy --rendering-method gl_compatibility --rendering-driver opengl3 \
        --resolution 1280x720 --fixed-fps 30 --script "$capture" \
        -- "$destination" "$mode" "$revision" 2>&1 | tee "$log" || capture_status=$?
      if rg -n 'ERROR:|Parse Error|Failed to (load|compile)' "$log" || [[ "$capture_status" -ne 0 ]]; then
        echo "Capture failed in $destination. See $log." >&2
        exit 1
      fi
      test -s "$destination/trace.json"
    )
  done
done

python3 - "$output" <<'PYTHON'
from collections import Counter
from itertools import product
import json
from math import ceil, floor
from pathlib import Path
import re
import sys

from PIL import Image, ImageChops

output = Path(sys.argv[1])
region = (544, 272, 800, 448)
routes = ("east_exit", "seam_corner", "x6_y2_fork")


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def frame_image(directory, frame):
    with Image.open(directory / frame["image"]) as image:
        check(image.size == (1280, 720), (directory, frame))
        return image.convert("RGB")


def shift(box, x, y):
    return box[0] + x, box[1] + y, box[2] + x, box[3] + y


for mode in ("configured", "fallback"):
    before, after = (output / f"{revision}-{mode}" for revision in ("before", "after"))
    check((before / "trace.json").read_bytes() == (after / "trace.json").read_bytes(),
          f"{mode} has different tick, player, camera or pose traces")
    for suffix in (".log", "-import.log", "-check.log"):
        warnings = [
            Counter(re.findall(r"^\s*(WARNING:[^\n]+)", (output / (directory.name + suffix)).read_text(), re.M))
            for directory in (before, after)
        ]
        check(warnings[0] == warnings[1], (mode, suffix, warnings[1] - warnings[0], warnings[0] - warnings[1]))
    trace = json.loads((after / "trace.json").read_text())
    frames = trace["frames"]
    check(trace["size"] == [1280, 720] and trace["tick_hz"] == 30, mode)
    check(len(frames) == 551, (mode, len(frames)))
    for name in routes:
        walk = [frame for frame in frames if frame["image"].startswith(name + "-")]
        check([frame["world_tick"] for frame in walk] == list(range(151)), (mode, name))
        check(all(frame["zoom"] == 1.0 for frame in walk), (mode, name, "zoom"))
        check(walk[0]["player"] != walk[-1]["player"], (mode, name, "player"))
        check(walk[0]["camera"] != walk[-1]["camera"], (mode, name, "camera"))
        check(any(frame["pose"][0] == "walk" for frame in walk), (mode, name, "pose"))
        first = walk[0]
        check(ImageChops.difference(frame_image(before, first), frame_image(after, first)).getbbox(),
              (mode, name, "art did not change"))

    for directory in (before, after):
        check({p.name for p in directory.glob("*.png")} == {f["image"] for f in frames},
              (directory, "frame sequence"))
        print(f"{directory.name}: 453 follow-camera frames")
        for site, fork in (("east exit", False), ("fork", True)):
            pan = [frame for frame in frames if frame["image"].startswith("pan-")
                   and frame["image"].startswith("pan-fork-") == fork]
            check(len(pan) == 49, (directory, fork, len(pan)))
            reference = frame_image(directory, pan[0])
            ties = Counter()
            for frame in pan:
                delta = [a - b for a, b in zip(frame["camera"], pan[0]["camera"])]
                image = frame_image(directory, frame).crop(region)
                check((0, 255, 255) not in image.getdata(), (directory, frame["image"], "uncovered seam"))
                if "-tie-" in frame["image"]:
                    offsets = product(*(sorted({floor(d), ceil(d)}) for d in delta))
                    matches = [(dx, dy) for dx, dy in offsets
                               if ImageChops.difference(image, reference.crop(shift(region, dx, dy))).getbbox() is None]
                    ties["whole-pixel match" if matches else "mixed sampling"] += 1
                    print(f"{directory.name} {frame['image']} displacement={delta} matching shifts={matches}")
                    continue
                dx, dy = (floor(d + 0.5) for d in delta)
                expected = reference.crop(shift(region, dx, dy))
                check(ImageChops.difference(image, expected).getbbox() is None, (directory, frame["image"], delta))
            print(f"{directory.name} {site}: 37 integer/non-tie seam frames, 12 exact ties {dict(ties)}")
PYTHON
