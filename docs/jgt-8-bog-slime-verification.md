# Bog Slime verification

Use a fresh, isolated baseline checkout at `4f80888` and the integrated candidate under review. Both need the LFS-backed assets and the pinned Godot installation used by `tools/godot`. Native capture also needs `xvfb-run` and `timeout`.

From the candidate root, point `BEFORE` at the baseline checkout. The commands copy all three fixture files. Both checkouts supply their own Bog Slime sheet, layout and runtime. Terrain comes from the existing `.map` and `.json` pairs for `data/zones/floor1/chunk_x5_y2`, `chunk_x6_y2` and `chunk_x7_y2`, which are identical across the two revisions.

```bash
set -e
BEFORE=/absolute/path/to/baseline
AFTER="$PWD"
OUT="$(mktemp -d /tmp/jgt-8-slime.XXXXXX)"

test "$(git -C "$BEFORE" rev-parse HEAD)" = "$(git rev-parse 4f80888)"
cp "$AFTER/scenes/debug/bog_slime_capture.tscn" "$BEFORE/scenes/debug/"
cp "$AFTER/src/view/debug/bog_slime_capture.gd" \
   "$AFTER/src/view/debug/bog_slime_capture.gd.uid" "$BEFORE/src/view/debug/"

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
  ) || exit 1
done
printf '%s\n' "$OUT"
```

Every image uses a 1280×720 window at zoom 1.0, centered at local tile coordinates `(15.5, 16)` in chunk `x6_y2`. At 32 pixels per tile, the frame spans x = −4.5 to 35.5, so the adjacent chunks fill both sides. Both slimes start on grass. The leftward slime starts at `(14.125, 16.5)` and moves 0.04 tiles per tick over ticks 1–36 and 74–87. It falls at `(12.125, 16.5)`, four pixels inside the grass next to the two-tile path at x = 10–11.

The fixture advances production views at 30 Hz, uses the configured circle warning and routes hurt and death through the entity layer. The earlier gray-floor pairs establish timing only. Use the new meadow pairs to verify movement, grass contrast and the defeat at the path edge.

| Ticks | Compare |
| --- | --- |
| 0–36 | Idle and the two slimes moving across the grass. Follow the facing, body footprint and contact across the walk cycle. |
| 40–64 | The red circle is visible from 40 through 63 and expires at 64. Check silhouette and HP bar clearance through the charge. |
| 69–78 | Hit flash, HP loss and the compression and recovery poses. |
| 88–111 | Collapse at the meadow edge, HP bar hidden, final puddle visible at 110 and the view gone at 111. |

Run the focused suites and full suite separately from the candidate root after the fresh import above. Run the full suite on a separate untouched baseline checkout, or use the recorded baseline report if it includes each failure identity.

```bash
tools/test.sh test_enemy_sprite.gd
tools/test.sh test_enemy_appearances.gd
tools/test.sh test_character_animation.gd
tools/test.sh test_entity_views.gd
tools/test.sh
```

The recorded baseline is 1153/1177 passing with 24 failures across character_animation, player_action_assets, player_design_candidate, player_locomotion_assets, floor1_city_wall, floor1_grid and game_glue. Compare failures by script and test name and check for new skipped or ignored checks. Record the native captures, security review, reviewer approval and green provider checks against the exact PR head.
