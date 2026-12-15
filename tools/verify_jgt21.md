# JGT-21 external Linux verification

The opt-in 128 px candidate draws the Hunting Bow at scale 0.625 with nearest sampling and the existing (64, 120) ground anchor. The bow has its own angles, stave, wraps and string for the authored right-hand sockets. The existing grip layer covers the wrapped handle. South and east show the near hand in front of the costume, while north and west place it beyond the torso and armor. The same slot supplies fallback art when the bow atlas is unavailable or invalid.

## Prepare isolated projects

Use a clean Linux checkout of `e83e5b8b4e5aca54a7bafada896bbec647729b31` alongside the candidate worktree. Hydrate LFS assets in both checkouts and install the pinned Godot 4.7.2 with `bash tools/install_godot.sh` in each. Use Python 3.10 or later with Pillow 12.0.0, Xvfb and OpenGL compatibility. Run these commands from the candidate root.

```bash
before=/absolute/path/to/e83e5b8
after="$PWD"
historical=/absolute/path/to/d6c3509-raw-gut-evidence
evidence="$(mktemp -d /tmp/jgt21-evidence.XXXXXXXX)"

python3 -B tools/gen_jgt21.py --source "$after" --out "$evidence/regenerated"
python3 -B tools/verify_jgt21.py assets "$after" "$evidence/assets"
python3 -B tools/verify_jgt21.py stage "$before" "$after" "$evidence/staged"
python3 -B tools/verify_jgt21.py import "$evidence/staged" "$evidence/import"
```

The asset checks regenerate the atlas and compare its bytes, LFS attributes and committed LFS pointer when available. Generation samples each of the 100 isolated bow poses at 5/8 scale with nearest sampling, before the grip or body occludes it. Each of the 25 phases uses a different pair of horizontal and vertical offsets from zero through four eighths of a screen pixel. The zero offset includes centered south idle. Each of the 2,500 samples must contain one nonempty 8-connected alpha region. A failure reports the direction, action, frame and screen offset.

Staging compares previous player-design files and both JGT-20 capture dependency files against baseline. Both scratch projects receive the JGT-20 parent script and its UID, plus the same JGT-21 capture driver, before the input hashes are recorded.

## Matched native evidence

```bash
python3 -B tools/verify_jgt21.py capture "$evidence/staged" "$evidence/native"
python3 -B tools/verify_jgt21.py compare-captures "$evidence/native"
python3 -B tools/verify_jgt21.py matrix "$evidence/staged/after/project" "$evidence/native/after"
```

Review the paired 1280×720 PNGs at zoom 1.0 beside the town fountain at (91, 59). Use the image names and the recorded simulation ticks to align sequences.

- `*-control` shows all six JGT-20 swords under identical framing.
- `standing-*` shows the bow equipped through the town inventory in all four directions. `walk-right-*` and `walk-left-*` show all eight frames per profile. The right profile includes same-tick bow replacement, unequip and re-equip.
- `adjacent-swing-*` follows a real attack command against a live adjacent bog slime through windup, contact and recovery. The contact swap keeps the slash geometry, attack frame and active hit flash. The trace retains the simulation's swing start, strike and damage event dictionaries.
- `skill-cue` uses the normal view cue event. `hurt` receives live damage. `travel-return` and `continued` show Wayfarer and iron plate after door travel and the actual Title Continue button. `held-death-*` shows four ticks of the lethal hit's held death pose after the bow transfers to the estate. `successor` shows the successor with an empty slot.

The comparator checks visible RGB, every alpha byte, all recorded poses and native bar masks. The source matrix checks one clear native pixel around the rendered HP mask at 0.625 scale, source bounds, anatomical grip and occlusion at all 100 poses across four outfits and five armor states. Compare the PNGs for visible wrist contact, front and rear depth, profile silhouettes, feet and shadow.

## Raw GUT evidence

```bash
python3 -B tools/verify_jgt21.py gut "$evidence/staged" "$evidence/gut"
python3 -B tools/verify_jgt21.py compare-gut "$evidence/gut" "$evidence/staged" "$historical"
```

The paired runs use `bash tools/test.sh [filter] --audio-driver Dummy -gdisable_colors` with JUnit output for items, basic attack, candidate design, player action assets and the complete suite. Keep every raw log, XML file and exit code. The comparator accepts the plain or ANSI-styled pinned banner by normalizing in memory. It checks each existing case and assertion count, exact failure messages and diagnostic context, and all five added cases. The full baseline is 1241/1263 with 22 existing failures, 238 engine diagnostics and 197 markers. The target is 1246/1268 with the same failures, diagnostics and markers.

Supply the historical `d6c3509` directory with `full.log`, `full.xml`, `full.exit` and `revision.sha`. The comparison retains the 1153/1177 history, the two prior resolutions and the exact `guardian_hole` XML line shift from 311 to 312.

## Import metadata and review handoff

```bash
python3 -B tools/verify_jgt21.py sync-metadata "$evidence/staged/after/project" "$after" "$evidence/import/after.log"
```

The sync verifies matching bow PNG and capture driver bytes against the pinned import sources. It checks the lossless texture settings and script UID, requires identical bytes for any existing metadata and copies only absent sidecars. Deliver the staged hashes, import logs, paired native captures and traces, pose matrix result and raw GUT evidence before full review.
