# JGT-20 external Linux verification

The flagged 128 px candidate uses six original sword atlases with nearest sampling at scale 0.625 and anchor (64, 120). The generator places each blade along the authored direction from the anatomical right grip. It keeps the blade inside the frame and clear of the existing HP bar at zoom 1.0. The original body, grip, weapon depth, armor order, action timing, and effects supply the pose and mask. The empty slot and unsupported equipment display the new default sword. The authored candidate sword remains the emergency fallback if the new default texture itself is unavailable.

## Setup and pinned import

Use a clean baseline checkout at `c01de4ede4dba3c8ce066c3c724d3437f471cee6` and the JGT-20 candidate worktree. Hydrate the checked-out LFS inputs in both checkouts. Install the pinned Linux Godot 4.7.2 binary in both with `bash tools/install_godot.sh`. Use Python 3.10 or newer with Pillow 12.0.0, Xvfb, and an OpenGL compatibility driver. Run from the candidate root. Keep evidence outside both worktrees.

```bash
before=/absolute/path/to/c01de4e
after="$PWD"
historical=/absolute/path/to/d6c3509-raw-gut-evidence
evidence="$(mktemp -d /tmp/jgt20-evidence.XXXXXXXX)"

python3 -B tools/gen_jgt20.py --source "$after" --out "$evidence/regenerated"
python3 -B tools/verify_jgt20.py assets "$after" "$evidence/art"
python3 -B tools/verify_jgt20.py stage "$before" "$after" "$evidence/staged"
python3 -B tools/verify_jgt20.py import "$evidence/staged" "$evidence/import"
```

The asset check regenerates twice, compares PNG bytes and checks the LFS filter and any committed pointers. Staging copies the current working files and writes per-file SHA-256 manifests and revision files. Use those manifests to identify pre-review working changes. Use clean exact-revision checkouts for final revision evidence.

## Native fountain frames and rendered HP bar

```bash
python3 -B tools/verify_jgt20.py capture "$evidence/staged" "$evidence/native"
python3 -B tools/verify_jgt20.py compare-captures "$evidence/native"
python3 -B tools/verify_jgt20.py matrix "$evidence/staged/after/project" "$evidence/native/after"
```

The driver pins the floor 1 camera at tile (91, 59), beside the fountain, at 1280×720 and zoom 1.0. It records south idle and every east swing tick from windup through recovery for each blade. Wayfarer with iron plate shows the north, south and west swings. The west contact includes a matched-tick swap with an active slash and flash. The walk includes same-tick unequip and re-equip frames. The lifecycle sequence uses the existing HUD equipment action, door travel, save, Continue, death transfer and successor. It includes four held death frames with Warden’s Edge. Motion inputs are fixed at 30 Hz for both revisions.

The separate transparent probe renders a copy of the live HP bar geometry with the native renderer. Its rendered mask at centered gameplay framing is x627–652 and y295–300. The matrix projects those screen samples into all six blade sheets and checks all 100 poses with the four outfits and every armor state. The source tests also guard a larger clearance rectangle for nearest sampling at fractional pixel positions. Review paired PNGs at native size for material, silhouette, contact legibility and layered depth.

## Paired GUT evidence

```bash
python3 -B tools/verify_jgt20.py gut "$evidence/staged" "$evidence/gut"
python3 -B tools/verify_jgt20.py compare-gut "$evidence/gut" "$evidence/staged" "$historical"
```

The runner invokes `bash tools/test.sh [filter] --audio-driver Dummy -gdisable_colors` with a JUnit destination for `test_player_action_assets.gd`, `test_player_design_candidate.gd`, `test_items.gd`, and the full suite. Keep the written logs, XML and exit files unchanged. The comparator normalizes the plain or ANSI-styled pinned startup banner in memory. It checks exact existing cases, assertion counts, failure messages, diagnostic totals and their per-case context. Expected full counts are 1236/1258 and 1241/1263, with the same 22 known failures, 238 diagnostics and 197 pre-summary markers.

Supply the original `d6c3509` evidence directory containing `full.log`, `full.xml`, `full.exit`, and `revision.sha`. The comparison retains the 1153/1177 historical coverage and both prior resolutions. The only historical XML normalization is the `guardian_hole` assertion in `test_floor1_grid.gd` moving from line 311 to line 312.

## Metadata and review handoff

```bash
python3 -B tools/verify_jgt20.py sync-metadata "$evidence/staged/after/project" "$after" "$evidence/import/after.log"
```

This verifies the six PNGs and capture script byte for byte against the pinned import inputs. It checks the PNG `.import` settings and capture script `.uid`, requires identical bytes for existing sidecars, and copies only absent sidecars. Share the asset hashes, matched native frames and traces, rendered HP bar probe and matrix result, pinned import logs and paired GUT evidence with the Coordinator before review.
