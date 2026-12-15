#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "Usage: bash tools/capture_jgt6.sh BASELINE_CHECKOUT CANDIDATE_CHECKOUT EXTERNAL_OUTPUT_DIR" >&2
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
helper="$candidate/tools/capture_jgt6.gd"
test -f "$helper"
test "$(realpath -e -- "$helper")" = "$helper"
cp -- "$helper" "$capture"

stage_project() {
  python3 - "$1" "$2" "$3" <<'PY'
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

tree, project = map(Path, sys.argv[1:3])
mode = sys.argv[3]


def copy(relative, target=None):
    source = tree / relative
    if source.resolve(strict=True) != source or not source.is_file():
        raise SystemExit(f"Expected a regular project file: {source}")
    target = project / relative if target is None else target
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, target)
    return target


allowed = {".gd", ".gdshader", ".import", ".json", ".map", ".png", ".svg", ".tscn", ".uid"}
tracked = subprocess.check_output([
    "git", "-C", str(tree), "ls-files", "-z", "--", "assets", "data", "scenes", "src",
])
for entry in filter(None, tracked.split(b"\0")):
    path = Path(os.fsdecode(entry))
    if path.suffix not in allowed:
        continue
    if any(part.lower().startswith((".", "credentials", "id_rsa")) for part in path.parts):
        continue
    if mode == "fallback" and path == Path("data/tilesets/floor1.json"):
        continue
    copy(path)

copy("project.godot")
copy("tools/godot").chmod(0o700)
pin = copy("tools/godot-version.txt").read_text()
version = re.search(r"^GODOT_VERSION=([0-9]+\.[0-9]+(?:\.[0-9]+)?-stable)$", pin, re.M)
if version is None:
    raise SystemExit("Invalid pinned Godot version")
copy(f".tools/godot/Godot_v{version[1]}_linux.x86_64").chmod(0o700)
copy("data/tilesets/floor1.json", project.parent / "fixture-floor1.json")
PY
}

for revision in before after; do
  tree="$baseline"
  if [[ "$revision" == after ]]; then tree="$candidate"; fi
  for mode in configured fallback; do
    (
      run_dir="$scratch/$revision-$mode"
      project="$run_dir/project"
      stage_project "$tree" "$project" "$mode"
      fixture_tileset="$run_dir/fixture-floor1.json"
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
        -- "$destination" "$mode" "$fixture_tileset" 2>&1 | tee "$log" || capture_status=$?
      if rg -n 'ERROR:|Parse Error|Failed to (load|compile)' "$log" || [[ "$capture_status" -ne 0 ]]; then
        echo "Capture failed in $destination. See $log." >&2
        exit 1
      fi
      for site in x0_y0 x6_y2 x7_y2 props; do
        for tick in {000..105}; do
          test -s "$destination/$site-$tick.png"
        done
      done
      for tick in {000..004}; do
        test -s "$destination/seam-$tick.png"
      done
      test -s "$destination/trace.json"
    )
  done
done

python3 - "$output" <<'PY'
from collections import Counter
import json
from math import floor
from pathlib import Path
import re
import sys

from PIL import Image, ImageChops

output = Path(sys.argv[1])
for mode in ("configured", "fallback"):
    before, after = (output / f"{revision}-{mode}" for revision in ("before", "after"))
    assert (before / "trace.json").read_bytes() == (after / "trace.json").read_bytes(), mode
    warning_counts = []
    for directory in (before, after):
        log = directory.with_suffix(".log").read_text()
        warning_counts.append(Counter(re.findall(r"^\s*(WARNING:[^\n]+)", log, re.M)))
    old_warnings, new_warnings = warning_counts
    assert old_warnings == new_warnings, (mode, new_warnings - old_warnings, old_warnings - new_warnings)
    for directory in (before, after):
        trace = json.loads((directory / "trace.json").read_text())
        assert len(trace["frames"]) == 429, directory
        assert trace["size"] == [1280, 720] and trace["tick_hz"] == 30, directory
        for name in ("x0_y0", "x6_y2", "x7_y2", "props"):
            frames = [frame for frame in trace["frames"] if frame["image"].startswith(name + "-")]
            assert [frame["world_tick"] for frame in frames] == list(range(106)), (directory, name)
            assert all(frame["zoom"] == 1.0 for frame in frames), (directory, name)
            assert frames[0]["player"] != frames[-1]["player"], (directory, name)
            assert any(frame["pose"][0] == "walk" for frame in frames), (directory, name)
        seam = [frame for frame in trace["frames"] if frame["image"].startswith("seam-")]
        with Image.open(directory / seam[0]["image"]) as image:
            reference = image.convert("RGB")
        for frame in seam[1:]:
            dx = floor(frame["camera"][0] - seam[0]["camera"][0] + 0.5)
            region = (608, 216, 672, 500)
            with Image.open(directory / frame["image"]) as image:
                compare = image.convert("RGB").crop(region)
            expected = reference.crop((region[0] + dx, region[1], region[2] + dx, region[3]))
            assert ImageChops.difference(compare, expected).getbbox() is None, (directory, frame)
        print(f"{directory.name}: 429 frames, moving player and stable seam")
PY
