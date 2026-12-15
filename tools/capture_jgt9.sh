#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "Usage: bash tools/capture_jgt9.sh BASELINE_CHECKOUT CANDIDATE_CHECKOUT EXTERNAL_OUTPUT_DIR" >&2
  exit 2
fi

baseline="$(realpath -e -- "$1")"
candidate="$(realpath -e -- "$2")"
output="$(realpath -m -- "$3")"
for tree in "$baseline" "$candidate"; do
  case "$output/" in
    "$tree/"*|/)
      echo "Choose an output directory outside both checkouts." >&2
      exit 2
      ;;
  esac
done
mkdir -- "$output"
scratch="$(mktemp -d -- "$output/.scratch.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

stage_project() {
  python3 - "$1" "$2" "$candidate" <<'PY'
from pathlib import Path
import os
import re
import shutil
import subprocess
import sys

tree, project, candidate = map(Path, sys.argv[1:])


def copy(source, target, executable=False):
    if not source.is_file() or source.resolve(strict=True) != source:
        raise SystemExit(f"Expected a regular project file: {source}")
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, target)
    if executable:
        target.chmod(0o700)
    return target


allowed = {".gd", ".gdshader", ".import", ".json", ".map", ".png", ".svg", ".tscn", ".uid"}
tracked = subprocess.check_output([
    "git", "-C", str(tree), "ls-files", "-z", "--", "assets", "data", "scenes", "src",
])
for entry in filter(None, tracked.split(b"\0")):
    path = Path(os.fsdecode(entry))
    if path.suffix in allowed and not any(part.lower().startswith((".", "credentials", "id_rsa")) for part in path.parts):
        copy(tree / path, project / path)

copy(tree / "project.godot", project / "project.godot")
copy(tree / "tools/godot", project / "tools/godot", executable=True)
pin = copy(tree / "tools/godot-version.txt", project / "tools/godot-version.txt").read_text()
version = re.search(r"^GODOT_VERSION=([0-9]+\.[0-9]+(?:\.[0-9]+)?-stable)$", pin, re.M)
if version is None:
    raise SystemExit("Invalid pinned Godot version")
binary = Path(f".tools/godot/Godot_v{version[1]}_linux.x86_64")
copy(tree / binary, project / binary, executable=True)
capture = Path("tools/capture_jgt9.gd")
copy(candidate / capture, project / capture)
PY
}

check_log() {
  if rg -n 'ERROR:|Parse Error|Failed to (load|compile)' "$1"; then
    echo "Godot reported an error in $1" >&2
    exit 1
  fi
}

for revision in before after; do
  tree="$baseline"
  if [[ "$revision" == after ]]; then tree="$candidate"; fi
  git -C "$tree" rev-parse HEAD > "$output/$revision.sha"
  run_dir="$scratch/$revision"
  project="$run_dir/project"
  stage_project "$tree" "$project"
  (
    cd "$project"
    export XDG_DATA_HOME="$run_dir/user" XDG_CONFIG_HOME="$run_dir/config" XDG_CACHE_HOME="$run_dir/cache"
    mkdir -p -- "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
    import_log="$output/$revision-import.log"
    timeout --kill-after=5s 180s tools/godot --headless --audio-driver Dummy --import 2>&1 | tee "$import_log"
    check_log "$import_log"
    for site in road grass; do
      for facing in up left down right; do
        target="$output/$revision/$site/$facing"
        mkdir -p -- "$target"
        log="$target/godot.log"
        timeout --kill-after=5s 180s xvfb-run -a -s '-screen 0 1600x900x24' \
          tools/godot --audio-driver Dummy --rendering-method gl_compatibility --rendering-driver opengl3 \
          --resolution 1280x720 --fixed-fps 30 --script res://tools/capture_jgt9.gd \
          -- "$site" "$facing" "$target" 2>&1 | tee "$log"
        check_log "$log"
      done
    done
  )
done

python3 - "$output" <<'PY'
import json
from pathlib import Path
import struct
import sys

output = Path(sys.argv[1])
for site in ("grass", "road"):
    for facing in ("up", "left", "down", "right"):
        runs = [output / revision / site / facing for revision in ("before", "after")]
        before, after = [json.loads((run / "trace.json").read_text()) for run in runs]
        if before != after:
            raise SystemExit(f"Replay mismatch for {site} {facing}")
        if before["size"] != [1280, 720] or before["zoom"] != [1, 1]:
            raise SystemExit(f"Wrong framing for {site} {facing}")
        frames = before["frames"]
        ticks = list(range(before["removal"] + 1))
        if [frame["tick"] for frame in frames] != ticks:
            raise SystemExit(f"Missing replay ticks for {site} {facing}")
        for run in runs:
            for tick in ticks:
                path = run / f"{tick:03}.png"
                with path.open("rb") as image:
                    header = image.read(24)
                if header[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR" or struct.unpack(">II", header[16:]) != (1280, 720):
                    raise SystemExit(f"Invalid native frame {path}")
        print(f"{site} {facing}: {len(ticks)} matched ticks")
PY
