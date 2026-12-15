# JGT-12 external Linux verification

Use a hydrated baseline checkout at commit `553a03c704ef1e73245f56085fb1639914603a12` with tree `117553ec45332fdcda6df464c629720f027f4d89`. Use the candidate checkout with only the JGT-12 changes. Install the pinned Linux Godot binary in both checkouts before staging. The checks below use scratch projects and leave both inputs intact. Native captures require Xvfb, xauth and OpenGL compatibility support. The evidence scripts also use Python 3, Pillow and ripgrep.

Set `BEFORE`, `AFTER` and `OUT` to absolute paths. Choose a fresh `OUT` outside both checkouts.

## Regeneration and pixel scope

```bash
set -euo pipefail
mkdir -- "$OUT"
test "$(git -C "$BEFORE" rev-parse HEAD)" = 553a03c704ef1e73245f56085fb1639914603a12
test "$(git -C "$BEFORE" rev-parse HEAD^{tree})" = 117553ec45332fdcda6df464c629720f027f4d89
git -C "$AFTER" rev-parse HEAD | tee "$OUT/candidate-head.txt"
git -C "$AFTER" status --short | tee "$OUT/candidate-status.txt"
git -C "$AFTER" diff --stat 553a03c704ef1e73245f56085fb1639914603a12 | tee "$OUT/overlay-stat.txt"
git -C "$AFTER" check-attr filter -- assets/tiles/{architecture,floor1_tiles,world_tiles}.png | tee "$OUT/lfs.txt"
mkdir -- "$OUT/generated" "$OUT/repeat"
for dir in "$OUT/generated" "$OUT/repeat"; do
  python3 -B "$AFTER/tools/gen_world_tiles.py" --out "$dir/world_tiles.png" --architecture-dir "$dir"
  python3 -B "$AFTER/tools/gen_world_tiles.py" --out "$dir/floor1_tiles.png" \
    --floor1-base "$BEFORE/assets/tiles/floor1_tiles.png"
done
for name in architecture.png floor1_tiles.png world_tiles.png; do
  cmp "$OUT/generated/$name" "$OUT/repeat/$name"
done
python3 -B "$AFTER/tools/verify_jgt12.py" tiles "$BEFORE" "$AFTER" "$OUT/generated" | tee "$OUT/tiles.log"
```

The artwork uses 28 native 64px cells in the existing coordinate grid. Both 32px atlases keep their aliases and use nearest samples of the corresponding native cells, with their existing transparent corner convention. The view draws the native modules and generic cues on the 32-unit grid. Generic cues are separate from the profession symbols, which keep their existing textures and placements. The pixel gate compares each legacy image to its integrated baseline and verifies all other cells and the JGT-11 terrain sheets byte for byte.

## Pinned import and paired GUT

```bash
scratch="$(mktemp -d "$OUT/.gut.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
for revision in before after; do
  tree="$BEFORE"
  if [[ "$revision" == after ]]; then tree="$AFTER"; fi
  (
    project="$scratch/$revision"
    python3 -B "$AFTER/tools/verify_jgt10.py" stage "$tree" "$project"
    if [[ "$revision" == after ]]; then
      cp -- "$AFTER/assets/tiles/architecture.png" "$project/assets/tiles/architecture.png"
      cp -- "$AFTER/tools/capture_jgt12.gd" "$project/tools/capture_jgt12.gd"
    fi
    cd "$project"
    export XDG_DATA_HOME="$OUT/$revision-user"
    export XDG_CONFIG_HOME="$OUT/$revision-config"
    export XDG_CACHE_HOME="$OUT/$revision-cache"
    tools/godot --version | tee "$OUT/$revision-godot.txt"
    tools/godot --headless --audio-driver Dummy --import 2>&1 | tee "$OUT/$revision-import.log"
    if rg -n 'ERROR:|Parse Error|Failed to (load|compile)' "$OUT/$revision-import.log"; then
      exit 1
    fi
    if [[ "$revision" == after ]]; then
      mkdir -- "$OUT/import-metadata"
      cp -- assets/tiles/architecture.png.import tools/capture_jgt12.gd.uid "$OUT/import-metadata/"
    fi
    for suite in floor1_houses floor1_shops floor1_workshop_street world_tiles chunk_save_resume zone_view full; do
      prefix="$OUT/$revision-$suite"
      filter="$suite"
      if [[ "$suite" == full ]]; then filter=""; fi
      status=0
      bash tools/test.sh "$filter" -gdisable_colors "-gjunit_xml_file=$prefix.xml" \
        2>&1 | tee "$prefix.log" || status=$?
      printf '%s\n' "$status" > "$prefix.exit"
    done
  )
done
cmp "$OUT/before-godot.txt" "$OUT/after-godot.txt"
python3 -B "$AFTER/tools/verify_jgt12.py" gut "$OUT" | tee "$OUT/gut-comparison.log"
```

The stage helper includes the 22 mandatory tracked JGT-10 fixture inputs. Import provides the new atlas and capture script metadata for packaging. Keep both sidecars with the corresponding PNG and script. Review the metadata and retain the candidate versions if they have already been recorded. The paired GUT comparison requires the integrated full baseline of 1,206 passed out of 1,228, 22 known failures, 238 diagnostics and 197 pre-summary markers. It matches test identities, failure assertions and diagnostic text, and requires the two new cases to pass with assertions.

The seams case reconstructs all 79 buildings by world coordinates across the full chunk list. It checks 158 paired roof and awning rows per atlas at widths seven and eight, 16 horizontal and 16 vertical chunk crossings, and the 31 authored architecture roles found in 16 chunks. The existing Tavi travel and legacy-position case checks pathfinding, two entries into Tavi's house and the return positions.

## Matched native captures

```bash
bash "$AFTER/tools/capture_jgt12.sh" "$BEFORE" "$AFTER" "$OUT/native" | tee "$OUT/captures.log"
```

The driver stages both configured atlas paths with the same Floor 1 decor mapping. Each 1280×720 frame uses zoom 1.0 and a fixed camera on the same world tiles before and after. The captures show the red residence near `(61,47)`, the slate residence near `(61,55)`, both adjoining Workshop Street shops, and the single-cell house on the authored legacy floor. The approach uses the runtime player, world maps and movement command. It records every third simulation tick from `(62,61)` until the hero stands directly in front of Tavi's door at `(62,58)`. The trace comparator matches ticks, framing, pose and position across the four runs.

Inspect the captures for roof and awning joins, door readability, ground around prop silhouettes and sign placement. Check the slate frontage at `(62,56)` with the mixed shop parapet above the door at `(62,57)`. Attach the paired frames, trace and verification logs for visual and security review. Repeat on fixes and the exact PR head before approval and provider checks.
