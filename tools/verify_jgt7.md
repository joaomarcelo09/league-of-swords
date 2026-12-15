# JGT-7 Linux verification

Use materialized Git LFS assets and the pinned executable installed with `bash tools/install_godot.sh` in both revisions. The commands run imports and GUT in external scratch projects on Linux. Supply the absolute paths of the baseline at `d33c602ae9510fccf9f9bff1b1030fbe84105bf9` and the candidate at the revision being reviewed. The native capture helper copies project inputs into external scratch space and runs both atlases at 1280×720 and zoom 1.0.

```bash
set -euo pipefail
before=/absolute/path/to/d33c602
after=/absolute/path/to/candidate
evidence=$(mktemp -d /tmp/jgt7.XXXXXXXX)
test "$(git -C "$before" rev-parse HEAD)" = d33c602ae9510fccf9f9bff1b1030fbe84105bf9
git -C "$before" rev-parse HEAD > "$evidence/before-revision.txt"
git -C "$after" rev-parse HEAD > "$evidence/after-revision.txt"

mkdir "$evidence/generated"
python3 -B "$after/tools/gen_world_tiles.py" --out "$evidence/generated/world_tiles.png" \
  --routes-dir "$evidence/generated" --meadow-dir "$evidence/generated"
python3 -B "$after/tools/gen_world_tiles.py" --out "$evidence/generated/floor1_tiles.png" \
  --floor1-base "$before/assets/tiles/floor1_tiles.png"
for art in world_tiles floor1_tiles routes meadow foliage; do
  cmp "$after/assets/tiles/$art.png" "$evidence/generated/$art.png"
done

scratch=$(mktemp -d "$evidence/.scratch.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
for revision in before after; do
  (
    python3 -B "$after/tools/verify_jgt7.py" stage "${!revision}" "$scratch/$revision" tests
    cd "$scratch/$revision"
    export XDG_DATA_HOME="$evidence/$revision-user"
    export XDG_CONFIG_HOME="$evidence/$revision-config"
    export XDG_CACHE_HOME="$evidence/$revision-cache"
    tools/godot --headless --audio-driver Dummy --import 2>&1 | tee "$evidence/$revision-import.log"
    if rg -n 'ERROR:|Parse Error|Failed to (load|compile)' "$evidence/$revision-import.log"; then exit 1; fi
    for suite in floor1_east_road floor1_hub_roads floor1_eastern_fork world_transitions zone_view world_tiles full; do
      filter="$suite"
      if [[ "$suite" == full ]]; then filter=""; fi
      if [[ "$suite" == world_tiles ]]; then filter="test_world_tiles.gd"; fi
      status=0
      bash tools/test.sh "$filter" --audio-driver Dummy \
        "-gjunit_xml_file=$evidence/$revision-$suite.xml" \
        2>&1 | tee "$evidence/$revision-$suite.log" || status=$?
      printf '%s\n' "$status" > "$evidence/$revision-$suite.status"
    done
  )
done
python3 -B "$after/tools/verify_jgt7.py" "$evidence"
bash "$after/tools/capture_jgt7.sh" "$before" "$after" "$evidence/native"
```

The full run expects 1187/1211 on the baseline and 1191/1215 on the candidate, with the same 24 failures and 853 pre-summary markers. The comparison checks test identities, failure messages, and diagnostic identities, and prints warning-inclusive counts separately. The dedicated `tools/test.sh test_world_tiles.gd` run must include the original road-edge texture test and the new path-mask test.

To check that ANSI formatting leaves the comparison intact, run this against the candidate verifier. The fixture compares colored and plain versions of the same report, then checks that a colored parse error still fails verification.

```bash
python3 -B - "$after/tools/verify_jgt7.py" <<'PY'
from pathlib import Path
import runpy
import sys
from tempfile import TemporaryDirectory

read_run = runpy.run_path(sys.argv[1])["read_run"]
with TemporaryDirectory() as directory:
    root = Path(directory)
    prefix = root / "after-zone_view"
    prefix.with_suffix(".xml").write_text(
        '<testsuite><testcase classname="fixture" name="test_one" status="fail">'
        '<failure>assertion</failure></testcase></testsuite>'
    )
    prefix.with_suffix(".status").write_text("1\n")
    log = prefix.with_suffix(".log")
    plain = "[Failed] assertion\nWARNING: detail\n= Run Summary\n"
    log.write_text(plain)
    result = read_run(root, "after", "zone_view")
    colored = "".join(f"\x1b[0m\x1b[1;33m{line}\x1b[0m\n" for line in plain.splitlines())
    log.write_text(colored)
    assert read_run(root, "after", "zone_view") == result
    log.write_text(colored + "\x1b[1;31mSCRIPT ERROR: Parse \x1b[0m\x1b[31mError\x1b[0m\n")
    try:
        read_run(root, "after", "zone_view")
    except SystemExit as error:
        assert "did not complete the requested tests" in str(error)
    else:
        raise SystemExit("Colored parse error was missed")
PY
```

For the bottom-strip opacity correction, run this focused check in a fresh candidate scratch project staged with `verify_jgt7.py stage` as above.

```bash
tools/godot --version
tools/godot --headless --audio-driver Dummy --import
bash tools/test.sh test_world_tiles.gd --audio-driver Dummy
```

Use the pinned Godot 4.7.2 build and check the import log for errors. Within the suite, `test_road_edge_texture_stays_within_each_tile` reads the imported `Texture2D.get_image()` and requires alpha8=255 at all 64 outer pixels of each strip, including local y=63 of strip 2. It also checks that visible pixels stay within eight source pixels of the assigned edge and that each center is transparent. Expect 15/15 for the texture suite.

Earlier external road evidence covered 37,661 map cells, 436 cross-road lookups and seven single-vs-four-chunk fixture renders with 254 road edges. Those counts describe the road draft. The fresh run checks the integrated candidate and includes separate path coverage.

The paired motion sequences cover the east exit from road `(156, 64)` to path `(157, 64)`, the grass shoulder beside road `(156, 63)` at the `y = 64` chunk seam, and the southern turn at the `(202, 65)` path fork in `floor1_x6_y2`. Compare the paired frames alongside `trace.json`. Separate terrain pans at the east exit and fork check integer and fractional offsets in both axes and report exact half-pixel ties individually. Passing-player sequences keep the fork label visible. The capture needs Xvfb, a compatible OpenGL driver, and Python Pillow.
