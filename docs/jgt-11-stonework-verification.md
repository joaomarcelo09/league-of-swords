# JGT-11 external Linux verification

Use two disposable full checkouts with hydrated Git LFS assets and the repository-pinned Linux Godot binary installed by `tools/install_godot.sh`. The baseline must be the latest verified integration containing the confirmed JGT-10 merge. Overlay only JGT-11 on the same revision for the candidate. Record the baseline and candidate commit IDs, plus the overlay diff when the candidate is uncommitted. Keep the JGT-10 player assets and code identical in both checkouts. Run these checks before review and repeat them for each fix and the exact PR head.

Set `BEFORE`, `AFTER`, and `OUT` to absolute paths. Use disposable checkouts because the paired GUT runs import each project in place. Choose a fresh evidence directory outside both checkouts. Linux capture requires `xvfb-run`, `xauth`, OpenGL compatibility support, `rg`, and Python 3 with Pillow.

## Regeneration and pixel comparison

```bash
set -euo pipefail
mkdir -- "$OUT"
git -C "$BEFORE" rev-parse HEAD | tee "$OUT/before-head.txt"
git -C "$AFTER" rev-parse HEAD | tee "$OUT/after-head.txt"
git -C "$AFTER" status --short | tee "$OUT/after-status.txt"
git -C "$AFTER" diff --stat "$(cat "$OUT/before-head.txt")" | tee "$OUT/overlay-stat.txt"
git -C "$AFTER" check-attr filter -- assets/tiles/{floor1_tiles,world_tiles,stonework}.png | tee "$OUT/lfs.txt"
mkdir -- "$OUT/generated" "$OUT/repeat"
for dir in "$OUT/generated" "$OUT/repeat"; do
  python3 -B "$AFTER/tools/gen_world_tiles.py" --out "$dir/world_tiles.png" --stonework-dir "$dir"
  python3 -B "$AFTER/tools/gen_world_tiles.py" --out "$dir/floor1_tiles.png"
done
for name in floor1_tiles.png world_tiles.png stonework.png; do
  cmp "$OUT/generated/$name" "$OUT/repeat/$name"
done
python3 -B "$AFTER/tools/verify_jgt11.py" tiles "$BEFORE" "$AFTER" "$OUT/generated" | tee "$OUT/tiles.log"
```

Both 32px atlases retain their existing grid and mappings. The legacy road and court alias remains at `(3, 3)`. The shared 64px stonework atlas supplies court art at `(5, 1)` on its own ground layer. Both atlas paths resolve unknown types to the stonework plaque at `(3, 0)`, with the same coordinate in the legacy atlas when native sources are disabled. Pixel comparison checks both legacy atlases against the integrated baseline, including road and all cells outside the eleven specified repaint coordinates. It also checks every native cell for bounds, opacity or transparency as appropriate, and the exact legacy samples taken from native pixels.

## Pinned import and full-checkout GUT pair

Run `tools/test.sh` in the full checkouts so the merged JGT-10 fixtures retain all of their tracked inputs. If you stage those fixtures separately, use `tools/verify_jgt10.py stage_jgt10` from the merged integration with all 22 required tracked inputs. Godot generates sidecars in scratch. The JGT-11 dispatch base predates that helper.

```bash
for revision in before after; do
  tree="$BEFORE"
  if [[ "$revision" == after ]]; then tree="$AFTER"; fi
  (
    cd "$tree"
    export XDG_DATA_HOME="$OUT/$revision-user"
    export XDG_CONFIG_HOME="$OUT/$revision-config"
    export XDG_CACHE_HOME="$OUT/$revision-cache"
    tools/godot --version | tee "$OUT/$revision-godot.txt"
    tools/godot --headless --audio-driver Dummy --import 2>&1 | tee "$OUT/$revision-import.log"
    if rg -n 'ERROR:|Parse Error|Failed to (load|compile)' "$OUT/$revision-import.log"; then
      exit 1
    fi
    for suite in world_tiles tileset_data floor1_layout floor1_city_wall floor1_grid zone_view full; do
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
python3 -B "$AFTER/tools/verify_jgt11.py" gut "$OUT" | tee "$OUT/gut-comparison.log"
```

The comparison derives case totals from the paired reports and checks case identity, assertion failure text, exit status, skipped and errored cases, engine diagnostics and pre-summary failure markers. The two focused legacy failures must retain their exact identities and assertions. The two added cases must execute assertions and pass. All other cases must preserve their prior status. Report full-suite failure identities and compare with the accepted integrated baseline record.

## Native paired captures

```bash
bash "$AFTER/tools/capture_jgt11.sh" "$BEFORE" "$AFTER" "$OUT/native" | tee "$OUT/capture-comparison.log"
```

The driver stages a dedicated scratch project for each revision and atlas mode. It omits `floor1.json` only in fallback scratch projects and creates the unknown-tile map in memory. The inputs remain untouched on interruption. The driver captures x2_y1 hub paving, the residential court within x2_y1, the east city wall corner beside the gate, the Floor 1 corridor at the narrow passage around `(26, 15)`, and the unknown cell at `(24, 15)`.

Compare the matching 1280×720 images at zoom 1. Each route records motion every three 30 Hz simulation ticks, with matched camera and player traces. Each site includes integer and fractional camera pans on both axes and diagonally. The automated comparison checks the visible atlas plane and world alignment, absence of exposed edges in the landmark crops, whole-pixel shifts at fractional non-ties, and separate counts for exact half-pixel ties. Review the before and after sequences for readability and repetition at gameplay scale. Attach the logs, ground mappings, matched frames and sequences for the visual and security reviews. Provider checks and approval apply to the exact PR head.
