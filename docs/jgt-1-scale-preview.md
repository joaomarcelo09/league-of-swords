# JGT-1 gameplay-scale preview

Run from the worktree root with the pinned Godot binary, materialized LFS assets, Python 3, Pillow, Xvfb with xauth, and Fontconfig with an installed font. The authored PNGs are ready to import. The generator uses only the Python standard library and rewrites those seven PNGs byte for byte.

```bash
python3 tools/gen_jgt1.py
tools/godot --headless --import --path .
bash tools/capture_jgt1.sh /tmp/los-jgt1
bash tools/test.sh screenshot_args
bash tools/test.sh game_camera_bounds
bash tools/test.sh jgt1_preview
bash tools/test.sh
```

Use a fresh or empty external output directory. The script uses the project's 1280×720 viewport at zoom 1.0 and OpenGL3 under Xvfb. It captures `baseline`, `a` and `b` and checks their per-tick traces before pairing images. Each mode has 216 native PNGs under `<mode>/<facing>/<tick>.png` and 20 named stills under `<mode>/stills/<facing>/<name>.png`. The `ab` directory mirrors that structure with A at the left and B at the right, each at 1:1 in a 2560×720 image. The three manifests contain camera and player coordinates, warning progress, pose indices and standing body heights. The pairing check confines A/B pixel differences to the player sprite's screen area.

## Framing and timing

The explicit `scenes/jgt1_preview.tscn` uses Floor 1 chunk data, ZoneView for surrounding terrain, GameCamera with the normal balance and bounds, and TelegraphView with the Ash Stalker's cone profile. The view replay reads the normal 30 Hz rate, walk speed, strike time, recovery and warning duration. It poses the current default player art for the baseline and switches only the hero layers between A and B. The scene uses the same shadow, prototype terrain and Ash Stalker sample for all three modes. The replay has no active simulation or session. It samples the hero and cone visually without AI, hit effects, HUD or save state.

The hero finishes each walk at local tile position (10.25, 16.5) along the western edge of the eastern fields path in `floor1_x6_y2`. The Ash Stalker stands 1.25 tiles ahead of that position and aims back toward it. The road geometry, actor positions, camera and warning match across all three versions for each facing. The two warning windows use the current 15-tick windup so the cone is visible during the idle comparison and from before strike contact into recovery.

| Captured ticks | Pose or event |
| --- | --- |
| 0–1 | Standing at the start of the walk |
| 2–25 | One walking cycle under camera follow. Walk still at 16 |
| 26–29 | Standing beside the Ash Stalker. Idle still at 27 |
| 30–43 | Swing. Contact still at 35, the first tick at or after 0.15 s |
| 44–49 | Recovery. Recovery still at 45 |
| 50–53 | Return to idle. Settled still at 50 |

Each facing uses 54 consecutive replay ticks. The warning progresses at ticks 14–28 and 33–47. The player moves at 4 tiles per second before settling. The cone boundary extends 2.5 tiles at 90°.

## Source and sampling

| Source | Dimensions and use |
| --- | --- |
| Hero sheets | 2816×512 each, arranged in 128×128 frames. Rows are south, north, east, west. Columns hold 5 idle, 8 walk, 6 strike and 3 recovery frames. |
| Hero layers | Far sword, body, near sword, right-hand grip. The north and west sword go behind the torso. South grips at screen left and north at screen right. |
| Ash Stalker | 512×128 with four 128×128 poses in the same facing order. The sample faces the hero. |
| Ground shadow | 128×128 with stepped translucent bands. Shared by both actors and all three capture modes at 0.5 scale. |
| Terrain | 1024×192 with 64×64 cells drawn into 32×32 world units. Row 0 has five meadow variations. Rows 1 and 2 use the path edge bitmask in north, east, south, west order. |

Actor layers use (64,120) as the ground anchor and draw with nearest sampling. The standing head occupies about 30 of 88 visible body rows. The sole is on source row 119 with the ground boundary at 120. Measure alpha coverage of the body layer only, excluding the sword, grip and shadow. Both scales sample the same original frames.

| Capture | Player scale | Standing body height in all four facings |
| --- | --- | --- |
| Baseline | Current player | 54 screen pixels |
| A | 0.5 | 88 source rows, 44 sampled screen pixels |
| B | 0.625 | 88 source rows, 55 sampled screen pixels |

The user selected B (0.625) for future production player adoption, superseding the provisional 0.5 player scale. This preview retains the baseline and both options. The shared ground shadow remains at 0.5 in all three capture modes.

The generator is the layered source. The hero wears a close-fitting short-sleeve charcoal tee with a rounded neck and small folds at the shoulder and hem. The clothing ramp uses `#22252d`, `#32363a` and `#43484a`. The near-black hair uses `#14151c`, `#1d1c25`, `#24232f` and `#35323c`. The face, forearms and hands share the `#a76252`, `#d69371` and `#f2bb8c` skin ramp. Meadow uses `#5d934f` ground, `#4e8046` and `#79a55a` tufts, and scattered yellow `#f4d36b` and pink `#efa8b5` flowers. The `#ae8d6b` path shares the meadow greens at its irregular edges. The Ash Stalker uses `#231d2a` contours, `#5b535d` ash midtones and `#f9a35f` eyes. Those colors are authored as opaque pixel clusters apart from the shadow.

## Review at native size

B made the south-facing expression and hair easier to read and made the hands easier to distinguish from the sleeves in east and west. A exposed more background and made the hero look smaller. At north-facing strike contact, B slightly overlapped the Ash Stalker's feet because of draw depth. The danger arc remained clear. B showed zero anchor drift across 216 captured ticks. Check fractional sampling on later poses and shadows as the production player is developed.

The user verified the refined candidate before this documentation update with pinned Godot 4.7.2 through `tools/godot` and software OpenGL under Xvfb. The byte-for-byte comparison covered 1,536 candidate files, including seven new PNG import files and five new script UIDs. All seven PNGs regenerated byte-identically.

The capture run produced 648 native 1280×720 frames across three modes, four facings and 54 ticks per facing, plus 216 side-by-side A/B pairs and 80 named stills. The pair validator passed. It found no pixel differences outside the hero between A and B, matching traces and identical map, camera and warning across modes, and zero screen-center drift.

Focused GUT passed all 13 screenshot argument tests, 9 camera bounds tests and 6 preview tests. Full GUT matched the 24 existing failures by identity against the d6c3509 baseline of 1153/1177, with zero new failures.

Verification covered native-size samples and automated sequence checks. Physical GPU testing and human inspection of every frame were outside that coverage. Review, security checks and CI remain pending.
