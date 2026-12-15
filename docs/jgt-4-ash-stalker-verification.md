# Ash Stalker verification

Regenerate the LFS-backed body sheet from the candidate checkout.

```bash
python3 tools/gen_enemy_sprites.py --enemies ash_stalker
```

The sheet contains 116 poses in 20 directional rows. Regeneration fails before writing the PNG if any pose attempts a pixel write outside its cell. The error gives the animation, direction, frame index and local and sheet coordinates. After the pinned import below, run `tools/test.sh test_enemy_appearances.gd` to check the transparent borders and unused cells. The runtime samples the 128 px cells at 0.5 scale with nearest filtering. Frame `(64, 124)` aligns with the entity position. The health bar keeps its −52 px offset, and defeat keeps its 0.75 s duration.

## Native before and after

Use separate checkouts with hydrated LFS assets and the pinned Linux Godot installation used by `tools/godot`. For integrated verification, use merged JGT-3 at `027e5aa854fd2de09c00bbfa940fb54e8bac0408` as the baseline and run from the candidate integrated over that revision. The independent implementation base is `818380c077e7286b430eb0f10cbd31e72f147e1e`. The capture needs `xvfb-run`, `timeout` and Python 3.

```bash
set -euo pipefail
BEFORE=/absolute/path/to/baseline
AFTER="$PWD"
OUT="$(mktemp -d /tmp/jgt-4-ash-stalker.XXXXXX)"
test "$(git -C "$BEFORE" rev-parse HEAD)" = 027e5aa854fd2de09c00bbfa940fb54e8bac0408

for revision in before after; do
  checkout="$BEFORE"
  if [[ "$revision" == after ]]; then checkout="$AFTER"; fi
  XDG_DATA_HOME="$OUT/$revision-data" "$checkout/tools/godot" --headless --import \
    --path "$checkout" 2>&1 | tee "$OUT/$revision-import.log"
  if grep -E 'ERROR:|Parse Error|Failed to (load|compile)' "$OUT/$revision-import.log"; then
    exit 1
  fi
done

XDG_DATA_HOME="$OUT/capture-data" bash tools/capture_jgt4.sh "$BEFORE" "$AFTER" "$OUT/frames"
printf '%s\n' "$OUT"
```

Compare identically numbered PNGs under `frames/{before,after}/{grass,path}` at native resolution. Each 1280×720 shot uses zoom 1.0 and the same camera at local tile coordinates `(15.5, 16)` in production chunk `x6_y2`. The adjoining chunks fill the sides. Both revisions run the same capture script with their own terrain, player and Ash Stalker assets and runtime. Movement is scripted at the configured walk speed. The replay uses the configured cone, production hit resolution and entity-layer events. Its logs and per-tick traces are saved alongside the images. The script exits on Godot errors, incomplete sequences or trace differences.

| Tick | Review |
| --- | --- |
| 0 | Compare the idle silhouette against both surfaces, including the face, contact shadow, health bar and height beside the player. |
| 1–28 | Follow the approach at 30 Hz. The turn from south to southwest starts at tick 15. Inspect foot planting, facing and stable contact. |
| 32–47 | Follow the windup and slash while the cone is visible through tick 46. The cone expires and the player takes damage at tick 47. |
| 56–67 | Compare the stalker's recoil, hit flash and updated health bar. |
| 74–97 | Follow the directional collapse with the health bar hidden. Frame 5 remains visible at tick 96, and the view is removed at tick 97. |

## GUT and review gates

After the pinned imports, run each focused suite and the full suite from the candidate checkout. Save the full baseline run from its own checkout for failure comparison. These commands print the actual exit status of each run and keep the logs for comparison.

```bash
(
  cd "$AFTER" || exit 1
  set -o pipefail
  for suite in test_enemy_appearances.gd test_enemy_sprite.gd test_sprite_layout.gd test_entity_views.gd; do
    status=0
    XDG_DATA_HOME="$OUT/after-test-data" tools/test.sh "$suite" 2>&1 | tee "$OUT/$suite.log" || status=$?
    printf '%s exit %d\n' "$suite" "$status"
  done
  status=0
  XDG_DATA_HOME="$OUT/after-test-data" tools/test.sh 2>&1 | tee "$OUT/after-full.log" || status=$?
  printf 'candidate full exit %d\n' "$status"
)
(
  cd "$BEFORE" || exit 1
  set -o pipefail
  status=0
  XDG_DATA_HOME="$OUT/before-test-data" tools/test.sh 2>&1 | tee "$OUT/before-full.log" || status=$?
  printf 'baseline full exit %d\n' "$status"
)
```

At the integrated baseline, 1176 of 1200 checks passed, with the same 24 existing failures and 853 markers as the independent base (1170 of 1194). Compare failure identities by script, test and assertion. Confirm zero new failures and zero removed, weakened or newly ignored checks. The focused coverage checks every directional row, pose bounds, unused cells, contact shadow, bar clearance, frame timing, defeat hold and removal. Record the native evidence, security review, reviewer approval and green provider checks against the exact PR head.
