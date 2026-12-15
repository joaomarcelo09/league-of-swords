# Bog Slime verification

Use a clean baseline checkout at `d6c3509` and the candidate checkout at the revision under review. Both need the LFS-backed assets and the pinned Godot installation used by `tools/godot`. Native capture also needs `xvfb-run` and `timeout`.

From the candidate root, point `BEFORE` at the baseline checkout. Copy only the capture scene and its script so both checkouts run the same fixture with their own layout, sheet and runtime.

```bash
BEFORE=/absolute/path/to/baseline
AFTER="$PWD"
OUT="$(mktemp -d /tmp/jgt-8-slime.XXXXXX)"

cp "$AFTER/scenes/debug/bog_slime_capture.tscn" "$BEFORE/scenes/debug/"
cp "$AFTER/src/view/debug/bog_slime_capture.gd" "$BEFORE/src/view/debug/"

for revision in before after; do
  root="$BEFORE"
  if [ "$revision" = after ]; then root="$AFTER"; fi
  (
    cd "$root" || exit 1
    export XDG_DATA_HOME="$OUT/$revision/user-data"
    tools/godot --headless --import || exit 1
    for tick in 0 5 9 13 17 21 25 29 33 36 40 44 48 52 56 60 63 64 69 72 75 78 88 92 96 100 104 107 110 111; do
      tools/screenshot.sh --scene=res://scenes/debug/bog_slime_capture.tscn --frames=3 \
        --out="$OUT/$revision/$(printf '%03d' "$tick").png" -- --slime-tick="$tick" || exit 1
    done
  ) || break
done
printf '%s\n' "$OUT"
```

Every image uses the same 1280×720 window, 1.0 camera zoom and Floor 1 terrain. The fixture positions two slimes and advances their production views at fixed 30 Hz ticks. It uses the configured circle warning and routes hurt and death through the entity layer.

| Ticks | Compare |
| --- | --- |
| 0–36 | Idle and the two slimes moving across the grass. Follow the facing, body footprint and contact across the walk cycle. |
| 40–64 | The red circle and charge poses. Check silhouette and HP bar clearance through the charge and at the warning expiry. |
| 69–78 | Hit flash, HP loss and the compression and recovery poses. |
| 88–111 | Collapse at the meadow edge, HP bar hidden, final puddle visible at 110 and the view gone at 111. |

Run the focused suites and full suite separately from the candidate root. Run the full suite on the untouched baseline as well, or use the recorded baseline report if it includes each failure identity.

```bash
tools/test.sh test_enemy_sprite.gd
tools/test.sh test_enemy_appearances.gd
tools/test.sh test_character_animation.gd
tools/test.sh test_entity_views.gd
tools/test.sh
```

The recorded baseline is 1153/1177 passing with 24 failures across character_animation, player_action_assets, player_design_candidate, player_locomotion_assets, floor1_city_wall, floor1_grid and game_glue. Compare failures by script and test name and check for new skipped or ignored checks. Record the native captures, security review, reviewer approval and green provider checks against the exact PR head.
