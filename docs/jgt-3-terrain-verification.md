# JGT-3 terrain verification

Use two disposable Linux checkouts. The JGT-3 worktree stays on `8a437b3aed32717063a8f9430c0d88087607a494`. The external integration baseline is `818380c077e7286b430eb0f10cbd31e72f147e1e` and the candidate is the exact integrated head under review. Both checkouts need Git LFS and the pinned Godot binary used by `tools/godot`. Native capture also needs Xvfb with `xvfb-run`, Xauth, OpenGL, and GNU `timeout`. The report comparisons use Python 3 and the image comparison uses Pillow.

Use each checkout's own assets and runtime. The 64px meadow cells are row zero of the merged JGT-1 sheet. Both base atlases keep their 32px art and their existing generation inputs. The optional per-family entries in `data/tilesets/terrain_sources.json` replace only that family's ground. They use world tile coordinates for variant selection, with the three plain meadow cells weighted seven times each and the two flower cells once each. A missing or invalid entry leaves that family's legacy ground in place. The Guardian entrance keeps its original foundation tile.

## GUT

Run from the candidate checkout with `BEFORE` set to the disposable baseline checkout. Keep the test logs, XML and visual evidence in the external directory printed below.

The recorded integration baseline has 1170 passing tests out of 1194, 24 failures and 853 diagnostic markers. Retain the marker multiset and report additions and removals alongside the test identities.

```bash
set -euo pipefail
AFTER="$(pwd -P)"
BEFORE="$(realpath /absolute/path/to/baseline)"
OUT="$(mktemp -d /tmp/los-jgt3.XXXXXX)"
printf '%s\n' "$OUT"
test "$(git -C "$BEFORE" rev-parse HEAD)" = 818380c077e7286b430eb0f10cbd31e72f147e1e
git -C "$AFTER" merge-base --is-ancestor 4f80888efddb16f6ba9492bfb7b7fc89bbeafac0 HEAD
git -C "$AFTER" diff --exit-code 818380c -- \
  assets/tiles/jgt1_meadow.png assets/tiles/floor1_tiles.png assets/tiles/world_tiles.png \
  assets/characters/player_design data/zones/floor1

for tree in "$BEFORE" "$AFTER"; do
  (
    cd "$tree"
    git lfs pull
    tools/godot --version
  )
done

(
  cd "$AFTER"
  export XDG_DATA_HOME="$OUT/after-user"
  for suite in tileset_data world_tiles zone_view game_camera_bounds chunked_zone floor1_ruin entity_views; do
    tools/test.sh "test_${suite}.gd" | tee "$OUT/$suite.log"
  done
)

run_full() {
  local tree="$1" revision="$2" result=0
  (
    cd "$tree"
    export XDG_DATA_HOME="$OUT/$revision-user"
    tools/test.sh "" "-gjunit_xml_file=$OUT/$revision.xml"
  ) | tee "$OUT/$revision.log" || result=$?
  printf '%s\n' "$result" > "$OUT/$revision.exit"
  test -s "$OUT/$revision.xml"
  if rg -n 'Parse Error|Failed to load script|Failed to compile|Nothing was run' "$OUT/$revision.log"; then
    return 1
  fi
}

run_full "$BEFORE" before
run_full "$AFTER" after
python3 - "$OUT" <<'PY'
from collections import Counter
from pathlib import Path
import sys
import re
import xml.etree.ElementTree as ET

output = Path(sys.argv[1])
reports = {}
identities = {}
markers = {}
for revision, expected in (("before", 1194), ("after", 1200)):
    report = ET.parse(output / f"{revision}.xml")
    cases = report.findall(".//testcase")
    assert len(cases) == expected, (revision, len(cases), expected)
    assert not report.findall(".//skipped"), revision
    identities[revision] = Counter((case.attrib["classname"], case.attrib["name"]) for case in cases)
    failures = Counter(
        (case.attrib["classname"], case.attrib["name"])
        for case in cases if case.find("failure") is not None
    )
    assert sum(failures.values()) == 24, (revision, failures)
    reports[revision] = failures
    log = (output / f"{revision}.log").read_text()
    markers[revision] = Counter(re.findall(r"^\s*((?:SCRIPT ERROR|ERROR|WARNING):[^\n]+)", log, re.M))
    print(revision, sum(markers[revision].values()), "diagnostic markers")
    print(revision, f"{len(cases) - sum(failures.values())}/{len(cases)} passed")
    for script, name in sorted(failures):
        print(script, name)
assert reports["before"] == reports["after"], (
    reports["after"] - reports["before"], reports["before"] - reports["after"]
)
assert not identities["before"] - identities["after"], identities["before"] - identities["after"]
for label, delta in (("added", markers["after"] - markers["before"]), ("removed", markers["before"] - markers["after"])):
    for marker, count in sorted(delta.items()):
        print(label, count, marker)
PY
```

## Native captures

Continue in the same shell. The capture script exercises the production chunk views, movement, door transition, and camera at 30 simulation ticks per second. It starts a fresh fixture for each walk and keeps saves out of the run. The forced fallback temporarily moves the configured tileset JSON in each disposable checkout and restores it on exit. The asset paths in the manifest and the frame traces must match across revisions for each mode.

```bash
cp "$AFTER/tools/capture_jgt3.gd" "$OUT/capture.gd"
capture_pair() {
  local count="$1" suffix="$2" revision tree mode destination
  shift 2
  for revision in before after; do
    tree="$BEFORE"
    if [[ "$revision" == after ]]; then tree="$AFTER"; fi
    for mode in configured fallback; do
      destination="$OUT/$revision-$mode$suffix"
      (
        cd "$tree"
        export XDG_DATA_HOME="$OUT/$revision-user"
        if [[ "$mode" == fallback ]]; then
          tileset=data/tilesets/floor1.json
          backup="$OUT/$revision-floor1.json"
          mv -- "$tileset" "$backup"
          trap 'mv -- "$backup" "$tileset"' EXIT
        fi
        timeout --kill-after=5s 180s xvfb-run -a -s '-screen 0 1600x900x24' \
          tools/godot --rendering-method gl_compatibility --rendering-driver opengl3 \
          --resolution 1280x720 --fixed-fps 30 --script "$OUT/capture.gd" \
          -- "$destination" "$mode" "$@" 2>&1 | tee "$destination.log"
        test -s "$destination/manifest.json"
        test "$(find "$destination" -maxdepth 1 -name '*.png' | wc -l)" -eq "$count"
        if rg -n 'SCRIPT ERROR|ERROR:' "$destination.log"; then exit 1; fi
      )
    done
  done
}

capture_pair 99 ""
for mode in configured fallback; do
  cmp "$OUT/before-$mode/manifest.json" "$OUT/after-$mode/manifest.json"
done
```

Review like-named frames at native size. Record the frame numbers and any render differences in the external evidence directory.

| Frames | Check |
| --- | --- |
| `seam-000.png` through `seam-072.png` | Start at camera center (6096, 2576) with the player visible. Walk east from (190, 80) to (194, 80) across world column 192, between `floor1_x5_y2` and `floor1_x6_y2`. Compare the meadow beside the existing path in the east chunk. Follow the player and grass edges at the seam for alignment, nearest sampling and stable motion. |
| `door-000.png` through `door-024.png` | Walk in from (78, 42) through Orrin's door. Check the interior tile origin, props, entrance cue, actor position and centered framing. |
| `edge-000.png` | Clamp to the northwest map corner. Check the first row and column against the screen edges and inspect the viewport for uncovered strips. |
| All frames from the fallback run | Check the `world_tiles.png` path under the same motion and camera framing. Compare that path with its own baseline. |

Record the Linux results and security review before requesting reviewer approval. Confirm green provider checks on the exact PR head.

## Static sampling at the chunk seam

Run the following in the same shell for 90 sampling frames per revision and mode. The probe centers at (7168, 2576) on the seam between `floor1_x6_y2` and `floor1_x7_y2`. It holds simulation at tick zero and hides actors and annotation cues. Production ground and TileMap overlays remain visible. It probes horizontal, vertical and diagonal offsets at native size and zoom 1.0. The guard comparison holds the camera still at zoom 1.25 and captures the same ground with and without the sampling material.

```bash
capture_pair 90 -sampling sampling
python3 - "$OUT" <<'PY'
from math import floor
from pathlib import Path
import json
import sys

from PIL import Image, ImageChops

root = Path(sys.argv[1])
failed = []
for mode in ("configured", "fallback"):
    reference_frames = None
    for revision in ("before", "after"):
        name = f"{revision}-{mode}-sampling"
        directory = root / name
        manifest = json.loads((directory / "manifest.json").read_text())
        frames = manifest["frames"]
        assert len(frames) == 90 and len({frame["image"] for frame in frames}) == 90, name
        assert len(list(directory.glob("*.png"))) == 90, name
        assert all(frame["world_tick"] == 0 for frame in frames), name
        assert (manifest["sampling_layers"] > 0) == (revision == "after"), name
        if reference_frames is None:
            reference_frames = frames
        assert frames == reference_frames, name

        def load(frame):
            with Image.open(directory / frame) as image:
                assert image.size == (1280, 720), frame
                return image.convert("RGBA")

        reference = load("reference-000.png")
        assert frames[0]["camera"] == [7168, 2576] and frames[0]["zoom"] == 1.0, name
        samples = {"integer": [], "fractional non-tie": [], "half-pixel tie": []}
        for frame in frames[1:-2]:
            assert frame["zoom"] == 1.0, frame
            filename = frame["image"]
            offsets = [pos - start for pos, start in zip(frame["camera"], frames[0]["camera"])]
            if any(offset % 1 == 0.5 for offset in offsets):
                group = "half-pixel tie"
            elif all(offset % 1 == 0 for offset in offsets):
                group = "integer"
            else:
                group = "fractional non-tie"
            dx, dy = (floor(offset + 0.5) for offset in offsets)
            left, top = max(0, dx), max(0, dy)
            right, bottom = min(1280, 1280 + dx), min(720, 720 + dy)
            assert left < right and top < bottom, frame
            original = reference.crop((left, top, right, bottom))
            sample = load(filename).crop((left - dx, top - dy, right - dx, bottom - dy))
            diff = ImageChops.difference(original, sample)
            bands = diff.split()
            merged = ImageChops.lighter(ImageChops.lighter(bands[0], bands[1]), ImageChops.lighter(bands[2], bands[3]))
            changed = merged.width * merged.height - merged.histogram()[0]
            samples[group].append(changed)
            print(name, filename, frame["camera"], group, "changed overlap pixels", changed)
            requires_zero = group == "integer" or (revision == "after" and group == "fractional non-tie")
            if requires_zero and changed:
                failed.append((name, filename, changed))

        for group, counts in samples.items():
            assert counts, (name, group)
            changed_samples = sum(count > 0 for count in counts)
            print(name, group, f"{changed_samples}/{len(counts)} samples differed", "max changed pixels", max(counts))

        assert all(frame["zoom"] == 1.25 for frame in frames[-2:]), name
        assert frames[-2]["camera"] == frames[-1]["camera"], name
        if load("guard-on-000.png").tobytes() != load("guard-off-000.png").tobytes():
            failed.append((name, "nonmatching zoom changed with the sampling material"))
assert not failed, failed
PY
```

Require zero changed pixels for every integer translation in both revisions and both atlas modes, and for every fractional non-tie in the candidate. The checker classifies samples from the unrounded camera offsets on both axes, then trims the strips exposed by the rounded translation. Review the seam and the first and last texels of tile borders in the native frames for bleed. Godot's atlas padding supplies the edge texels for the UV adjustment. The adjustment leaves vertex positions and the legacy material path unchanged.

The unmodified production view inherits linear filtering. The earlier standalone diagnostics forced nearest filtering on both revisions. The checker reports unmodified fractional non-ties for comparison, with the number of samples that differ and the maximum changed pixels. An exact half-pixel offset on either axis is reported separately for each revision and atlas mode, since the rasterizer can select a different coverage edge even after alignment.
