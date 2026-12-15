# JGT-19 armor verification

The flagged 128 px renderer adds four torso overlays at 0.625 scale with nearest sampling and ground anchor (64, 120). The leather vest has open sides and stitched edging. The trail vest extends to a split hem with olive cloth and a flap. The reinforced vest adds riveted panels and shoulder guards. Iron plate adds broad steel shoulders and a lapped waist. Armor and outfit details share the existing torso order, so the authored front and rear occlusion, right-hand grip, and shadow continue to follow each pose.

## External Linux setup

Use the verified integration base `066b18f67ba8d4935ba86b37b05d301255521b09` and the candidate worktree. Hydrate the LFS inputs and install the pinned Linux Godot binary under each checkout with `tools/install_godot.sh`. Use Python 3.10 or newer, Pillow 13, Xvfb and an OpenGL compatibility driver. Run from the candidate checkout.

```bash
before=/absolute/path/to/verified-base
after=/absolute/path/to/jgt19-candidate
historical=/absolute/path/to/d6c3509-raw-gut-evidence
evidence="$(mktemp -d /tmp/jgt19-evidence.XXXXXXXX)"

python3 -B tools/verify_jgt19.py assets "$after" "$evidence/art"
python3 -B tools/verify_jgt19.py stage "$before" "$after" "$evidence/staged"
python3 -B tools/verify_jgt19.py import "$evidence/staged" "$evidence/import"
```

The assets check regenerates twice, verifies PNG bytes and the LFS filter or committed pointers, then composites all 1,600 armored poses. It checks hard alpha, distinct torso coverage, retained visible Surveyor ink and existing layer occlusion. Use this command to generate just the seven sheets into a scratch directory.

```bash
python3 -B tools/gen_jgt19.py --source "$after" --out "$evidence/regenerated"
```

Staging copies project inputs into external directories and records the heads and input hashes. Use clean checkouts at the final revisions for review evidence. The pinned import, native captures and test runs use separate scratch user data.

## Native fountain capture

```bash
python3 -B tools/verify_jgt19.py capture "$evidence/staged" "$evidence/native"
python3 -B tools/verify_jgt19.py compare-captures "$evidence/native"
```

The driver pins the 1280×720 zoom-1.0 camera from (91, 59) toward the town fountain at (93, 60). Each outfit is shown unarmored and in each armor, with all four idle views, both walking profiles, a swing through contact and recovery, a skill cue and held death. The comparison checks the original PNG pixels, equal framing and pose ticks, and the location of every changed pixel. Review both PNG sets at native size for material, coverage, and retained outfit details.

The scenario activates the real HUD inventory buttons to equip, replace and unequip. It changes outfit with armor still equipped, replaces armor in an active attack with an in-flight slash and hit flash, checks the reinforced vest stat readout, travels through Neris's door and back, activates Continue from the title, persists the player's death and submits a successor name. The repeatable motion fixture supplies explicit view inputs at 30 Hz. Both revisions start each sequence from the same simulation snapshot and use the real slot state and stat totals.

## Paired GUT evidence

```bash
python3 -B tools/verify_jgt19.py gut "$evidence/staged" "$evidence/gut"
python3 -B tools/verify_jgt19.py compare-gut "$evidence/gut" "$evidence/staged" "$historical"
```

The runner invokes `bash tools/test.sh [filter] --audio-driver Dummy -gdisable_colors` and retains each raw log, JUnit XML and exit code. The four focused suites should progress from 95/95 to 100/100. The full suite should progress from 1231/1253 to 1236/1258, with the same 22 failures, 238 diagnostics and 197 pre-summary markers. The new cache regression counts ownership scans and definition reads across 600 unchanged refreshes and checks same-UID restores, sprite and outfit changes, inventory replacement, and signal reconnection. The comparison checks existing assertion counts and failure identities and rejects missing or skipped cases. It reads the plain or ANSI-styled pinned startup banner in memory.

Supply the original `d6c3509` evidence as `full.log`, `full.xml`, `full.exit` and `revision.sha`. The original 1153/1177 identities must remain represented, with the two existing resolutions retained.

The historical comparison accounts for one source-line move in `test/unit/test_floor1_grid.gd::test_city_keeps_fountain_houses_and_torches`. The exact message `guardian_hole decor at (239, 78) sits inside the city` ends with `at line 311` on `d6c3509` and `at line 312` on `066b18f`. The comparator applies this exception in memory and rejects any other historical failure-message change. Integration-to-candidate failure messages and locations must match exactly.

For a comparator-only rerun, use the `compare-gut` command above with the existing evidence directories. Keep the raw logs, XML, and exit files unchanged. Report the focused and full totals, the confirmed line move, and any rejected difference.

## Pinned metadata handoff

```bash
python3 -B tools/verify_jgt19.py sync-metadata "$evidence/staged/after/project" "$after" "$evidence/import/after.log"
```

The handoff checks the pinned import log and source bytes before creating any missing PNG import sidecars and the capture script UID. Repeat the asset, import, native and GUT proof on the resulting review revision. Retain the raw files and both native capture directories for review.
