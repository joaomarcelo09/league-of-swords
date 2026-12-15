# JGT-2 directional locomotion

The editable sheets and pose data are under `assets/characters/player_design/staged_locomotion/jgt2/`. Each 1664×512 PNG holds 13 columns and four rows of 128×128 cells. The direction rows are south, north, east and west. Idle uses columns 0–4 and walk uses columns 5–12. Native captures informed the selection of JGT-1 option B at a nearest-sampled scale of 0.625 with anchor (64, 120). Standing anatomy covers 88 source rows, or 55 px at zoom 1.

The generator uses the approved JGT-1 head, tee, hands, boots and palette. Each pose keeps the shirt, pants, arms, legs, head, sword, grip and shadow in editable sheets. The frame-local `order` lists layers back to front. `grip` is the anatomical right-hand sword pivot. North and west draw the right hand and sword behind the foreground layers. Each foot records its sole at the lower edge of the boot and its projection onto the ground. Both coordinates use the same cell origin. `planted` identifies support and `shadow_origin` aligns the shadow with the anchor. The north/south sequence shifts the projected feet along screen Y as each foot passes under or ahead of the hips.

Regenerate the staged sheets with `python3 -B tools/gen_jgt2.py`. To compare a fresh export byte for byte, pass `--output /tmp/los-jgt2-export` and run `diff -qr assets/characters/player_design/staged_locomotion/jgt2 /tmp/los-jgt2-export` before importing either copy. The PNGs inherit Git LFS tracking from `.gitattributes`.

## External Linux verification

From the approved worktree, use the pinned Godot wrapper, Python 3 and Xvfb. Run these commands from the project root.

```sh
tools/godot --headless --import --path "$PWD"
tools/test.sh player_locomotion_assets
tools/test.sh anim_state
tools/test.sh
bash tools/test_capture_jgt2.sh
bash tools/capture_jgt2.sh /tmp/los-jgt2
```

Compare full GUT results with the 1166/1190 baseline at `8a437b3`. Compare failing test and assertion identities, including the existing locomotion coverage, and record any new failures or ignored checks. Keep the native evidence, security review, reviewer approval and green provider checks with the exact PR head.

The capture script opens a dedicated scene and writes 1280×720 PNGs plus manifests to an external directory. It runs current production art, JGT-1 option B and staged art in the same scene for each site. It checks each route for the expected idle, walk, reversal and settle samples, and compares framing and ticks across all three modes. Each run saves its Godot log and fails on script errors even when Godot returns success. The fixed cameras center on meadow chunk `floor1_x6_y2` at (20.5, 16.5) and town chunk `floor1_x4_y2` at (6.5, 12.5) in local tile units. Both use zoom 1 and 32 px tiles. The meadow uses the prototype overlay. The town uses the actual cobble tiles. Use the numbered PNGs in sequence at the 30 Hz rate from the manifest. Compare `prototype` with `staged` for the same-scale review and `current` with `staged` for the production baseline.

| Route or moment | Inclusive ticks |
| --- | --- |
| Idle sweep on each route | 000–036 |
| Idle at rest and breath extremes | 000, 015, 022, 029 |
| First movement and first complete staged cycle | 037–044 |
| Cardinal contact poses | 037, 041, 045 and every four ticks after that |
| Cardinal passing poses | 039, 043, 047 and every four ticks after that |
| Cardinal walk and stop | 037–077 walking, 078–085 standing |
| East-to-west reversal | 037–077 east, 078–118 west, 119–126 standing |

The replay applies the same 4 tiles/s position changes on consecutive 30 Hz ticks for every art mode. Current and prototype pose indices follow the production `sync_player` selector. Staged idle uses the same selector. Staged walk uses a presentation-only stride of 6.8 source px per frame, converted to world pixels at 0.625, so a supporting boot advances by roughly one tick of world travel. The west cycle offsets the phase by four frames to preserve side-view support on reversal. Each staged manifest records the selected frame, sole positions, ground projections, grip and layer order. Inspect consecutive frames around contact, passing, both transitions and reversal for fractional-pixel shimmer, detached shadows or an exposed far hand. Normal launch and `--character-128` keep using their current asset paths.
