# JGT-6 meadow verification

Both input arguments are disposable Linux checkouts. Use `7a160d97be46ad7ee0194432d2445a5485ad3307` for the baseline and the exact candidate head integrated over that merge for the candidate. The baseline includes JGT-3 merge `027e5aa` and JGT-5 merge `7a160d9`. Use Git LFS, the pinned Godot wrapper and installed Linux binary in each checkout, Python 3 with Pillow, and Xvfb with Xauth, OpenGL and GNU timeout. Keep logs and images outside both checkouts.

## Regenerate and import

Start in the candidate checkout. Set `BEFORE` to the baseline checkout. Both PNG generators use the standard library. The configured atlas takes its six dungeon cells from the baseline Floor 1 PNG. The legacy grass and props are nearest samples of the native drawings.

```bash
set -euo pipefail
AFTER="$(pwd -P)"
BEFORE="$(realpath /absolute/path/to/baseline)"
OUT="$(mktemp -d /tmp/los-jgt6.XXXXXX)"
printf '%s\n' "$OUT"
test "$(git -C "$BEFORE" rev-parse HEAD)" = 7a160d97be46ad7ee0194432d2445a5485ad3307
git -C "$AFTER" merge-base --is-ancestor 7a160d9 HEAD
git -C "$AFTER" merge-base --is-ancestor 027e5aa HEAD

for tree in "$BEFORE" "$AFTER"; do
  (cd "$tree" && git lfs pull && tools/godot --version)
done

mkdir "$OUT/regenerated"
python3 -B tools/gen_world_tiles.py --out "$OUT/regenerated/world_tiles.png" --meadow-dir "$OUT/regenerated"
python3 -B tools/gen_world_tiles.py --out "$OUT/regenerated/floor1_tiles.png" \
  --floor1-base "$BEFORE/assets/tiles/floor1_tiles.png"
python3 - "$OUT/regenerated" "$AFTER/assets/tiles" <<'PY'
from pathlib import Path
import sys

generated, checked_in = map(Path, sys.argv[1:])
for name in ("world_tiles.png", "floor1_tiles.png", "meadow.png", "foliage.png"):
    assert (generated / name).read_bytes() == (checked_in / name).read_bytes(), name
PY

python3 - "$BEFORE" "$AFTER" <<'PY'
from pathlib import Path
import sys
from PIL import Image

before, after = (Path(path) / "assets" / "tiles" for path in sys.argv[1:])
updated = {(2, 0), (0, 1), (1, 1), (6, 1), (7, 1), (0, 2)}
for name in ("world_tiles.png", "floor1_tiles.png"):
    with Image.open(before / name) as old, Image.open(after / name) as new:
        assert old.size == new.size == (256, 224)
        changed = set()
        for y in range(7):
            for x in range(8):
                cell = (32 * x, 32 * y, 32 * (x + 1), 32 * (y + 1))
                if old.crop(cell).tobytes() != new.crop(cell).tobytes():
                    changed.add((x, y))
        assert changed == updated, (name, changed)
PY

for revision in before after; do
  tree="$BEFORE"
  if [[ "$revision" == after ]]; then tree="$AFTER"; fi
  (
    cd "$tree"
    export XDG_DATA_HOME="$OUT/$revision-user"
    timeout --kill-after=5s 180s tools/godot --headless --audio-driver Dummy --import
  ) 2>&1 | tee "$OUT/$revision-import.log"
  if rg -n 'ERROR:|Parse Error|Failed to (load|compile)' "$OUT/$revision-import.log"; then exit 1; fi
done
```

Compare the PNGs directly. Godot's generated `.import` sidecars are outside the source comparison. Check that the JGT-1 prototype, the JGT-3 capture tooling, and the authored Floor 1 maps are identical to the baseline.

## GUT

Run the same commands in both checkouts. The focused set includes the chunk seam and entity draw order suites because they reference the foliage source. Headless Godot uses dummy audio. The recorded baseline is 1186/1210 with 24 existing failures. The pre-summary count is 853 markers. The separate warning-inclusive total is 869 diagnostics. The added determinism case brings the expected candidate result to 1187/1211 with the same 24 failure identities.

```bash
run_gut() {
  local tree="$1" revision="$2" suite="$3" filter="$4" result=0
  local stem="$OUT/$revision-$suite"
  (
    cd "$tree"
    export XDG_DATA_HOME="$OUT/$revision-user"
    tools/test.sh "$filter" "-gjunit_xml_file=$stem.xml"
  ) 2>&1 | tee "$stem.log" || result=$?
  printf '%s\n' "$result" > "$stem.exit"
  test -s "$stem.xml"
  if rg -n 'Parse Error|Failed to (load|compile)|Nothing was run' "$stem.log"; then return 1; fi
}

suites=(world_tiles tileset_data zone_view floor1_eastern_circuit floor1_grid entity_draw_order)
for suite in "${suites[@]}"; do
  run_gut "$BEFORE" before "$suite" "test_$suite.gd"
  run_gut "$AFTER" after "$suite" "test_$suite.gd"
done
run_gut "$BEFORE" before full ""
run_gut "$AFTER" after full ""

python3 - "$OUT" "$BEFORE" "$AFTER" "${suites[@]}" full <<'PY'
from collections import Counter
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

output = Path(sys.argv[1])
for suite in sys.argv[4:]:
    reports = []
    for revision, checkout in zip(("before", "after"), sys.argv[2:4]):
        stem = output / f"{revision}-{suite}"
        xml = ET.parse(stem.with_suffix(".xml"))
        cases = xml.findall(".//testcase")
        assert cases and not xml.findall(".//skipped"), stem
        assert not xml.findall(".//error"), stem
        identities = Counter((case.get("classname"), case.get("name")) for case in cases)
        failures = Counter((case.get("classname"), case.get("name")) for case in cases
                           if case.find("failure") is not None)
        status = int(stem.with_suffix(".exit").read_text())
        assert status == (1 if failures else 0), (stem, status, failures)
        log = stem.with_suffix(".log").read_text()
        log = log.replace(checkout, "<checkout>").replace(f"{output}/{revision}-user", "<user-data>")
        diagnostics = Counter(re.findall(r"^\s*((?:SCRIPT ERROR|ERROR|WARNING):[^\n]+)", log, re.M))
        reports.append((identities, failures, diagnostics))
        print(f"{revision} {suite}: {len(cases) - failures.total()}/{len(cases)} passed, "
              f"{diagnostics.total()} diagnostics")
    (old_cases, old_fail, old_diag), (new_cases, new_fail, new_diag) = reports
    if suite == "full":
        assert (old_cases.total(), old_fail.total(), new_cases.total()) == (1210, 24, 1211)
    for label, delta in (("added diagnostic", new_diag - old_diag), ("removed diagnostic", old_diag - new_diag)):
        for marker, count in sorted(delta.items()):
            print(label, count, marker)
    for identity in sorted(new_fail):
        print("existing failure", *identity)
    assert not old_cases - new_cases, old_cases - new_cases
    assert new_fail == old_fail, (new_fail - old_fail, old_fail - new_fail)
    assert not new_diag - old_diag, new_diag - old_diag
PY
```

Record any newer verified integration baseline with its exact SHA, counts and same-command identities if the candidate is tested against it.

## Native gameplay evidence

```bash
bash "$AFTER/tools/capture_jgt6.sh" "$BEFORE" "$AFTER" "$OUT/native"
```

The capture runner reads both checkouts and creates a unique external scratch project per revision and atlas mode. Use a fresh output path. Each project imports copies of the tracked game files with that checkout's pinned Godot and checks the candidate's capture script before running it. The fallback project omits `floor1.json` and keeps a separate copy for the authored prop fixture. Both source tileset files stay in place. The fallback exercises the built-in atlas and shows legacy grass and props in the isolated fixture.

The runner keeps logs and 429 frames per revision and mode. Each walk uses production chunk streaming, player art, movement commands, and the follow camera with an identical RNG seed. It captures 106 frames per walk at 30 Hz with dummy audio and a 1280×720 viewport at gameplay zoom 1. It compares warning identities and traces between revisions for each mode and checks the seam frames for each run.

### Verify source preservation on interruption

Record input hashes before the normal capture to verify source preservation on both normal exit and forced interruption. After the normal capture, start a second run and kill its runner when the fallback capture log appears. SIGKILL can leave external scratch files and a child capture that is still under its timeout. Keep the interruption directory for inspection until the child exits.

```bash
sha256sum -- "$BEFORE/data/tilesets/floor1.json" "$AFTER/data/tilesets/floor1.json" > "$OUT/tilesets.sha256"
bash "$AFTER/tools/capture_jgt6.sh" "$BEFORE" "$AFTER" "$OUT/native-preservation"
sha256sum --check "$OUT/tilesets.sha256"

interrupt="$OUT/native-interrupt"
bash "$AFTER/tools/capture_jgt6.sh" "$BEFORE" "$AFTER" "$interrupt" > "$OUT/native-interrupt.log" 2>&1 &
runner=$!
deadline=$((SECONDS + 600))
until [[ -f "$interrupt/before-fallback.log" ]]; do
  if ! kill -0 "$runner" 2>/dev/null; then
    wait "$runner" || true
    echo "Runner exited before the fallback capture. See $OUT/native-interrupt.log." >&2
    exit 1
  fi
  if (( SECONDS >= deadline )); then
    kill -TERM "$runner"
    wait "$runner" || true
    echo "Timed out waiting for the fallback capture." >&2
    exit 1
  fi
  sleep 1
done
sha256sum --check "$OUT/tilesets.sha256"
kill -KILL "$runner"
status=0
wait "$runner" || status=$?
test "$status" -eq 137
sha256sum --check "$OUT/tilesets.sha256"
```

| Frames | Inspect |
| --- | --- |
| `x0_y0-000.png` through `x0_y0-105.png` | The open plains around (20, 14) to (24, 14). Look for subdued changes between tiles and a passing player. |
| `x6_y2-000.png` through `x6_y2-105.png` | The eastern field around (218, 77) to (222, 77). Compare the path, meadows and tuft silhouettes while both eastern chunks are in frame. |
| `x7_y2-000.png` through `x7_y2-105.png` | The clearing around (240, 81) to (240, 85). Compare the grass around existing path and ruin artwork. |
| `props-000.png` through `props-105.png` | The isolated walk from (23, 16) to (29, 16) passes over a tuft with a tree north of the route and a rock south of it. Check clean transparent edges, grounded silhouettes and player depth. |
| `seam-000.png` through `seam-004.png` | The camera pans horizontally over the x6/y2 to x7/y2 boundary at offsets 0, 0.24, 0.76, 4.27 and 8.53 px. Compare the seam crop after compensating for the rounded camera displacement. |

Review matched frames at native size and play each sequence in order to check seams, edge coverage, flower frequency and motion. Keep traces, diagnostic logs and visual review observations with the external evidence. Record the security review, reviewer approval and green provider checks for the exact PR head.
