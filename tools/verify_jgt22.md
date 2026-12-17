# JGT-22 external Linux evidence

Use clean Linux checkouts at `ce901f6446017f8de1d44bf3803b3ecc2c0ff5f7` and `d6c35091de2473493810d9ab2ab4d6ae7a2be3c3`, alongside the JGT-22 checkout. Use Python 3.10 or newer, Pillow 12.0.0, Xvfb and OpenGL compatibility. The checkout paths and evidence directory must be separate.

```bash
before=/absolute/path/to/ce901f6
after=/absolute/path/to/jgt-22
historical=/absolute/path/to/d6c3509
evidence="$(mktemp -d /tmp/jgt22-evidence.XXXXXXXX)"

for checkout in "$before" "$after" "$historical"; do
  (cd "$checkout" && git lfs pull && bash tools/install_godot.sh)
done

cd "$after"
python3 -B tools/verify_jgt22.py stage "$before" "$after" "$historical" "$evidence/staged"
python3 -B tools/verify_jgt22.py import "$evidence/staged" "$evidence/import"
```

Staging copies the working candidate sources, each revision's test fixtures, inherited capture drivers and tracked UIDs and imports. It checks hydrated PNGs and matching base/candidate asset bytes. Each normal and degraded project has a separate hash list recorded before Godot imports it. The degraded projects omit the source PNG and import sidecar for either the Hunting Bow or Workshop death tee. Their first import is cold, and the driver verifies both raw-file and texture-resource absence. Each launch uses fresh user data.

## Native captures

```bash
python3 -B tools/verify_jgt22.py capture "$evidence/staged" "$evidence/native"
python3 -B tools/verify_jgt22.py compare-captures "$evidence/native"
```

The driver uses the real Title New World and Continue buttons. It saves and reloads Wayfarer with Iron Sword and Leather Vest, Workshop with Stalker Fang and Trail Vest, and Surveyor with Hunting Bow and Iron Plate. It samples an eight-frame walk with a same-tick weapon swap, travels to the guardian room with remapped inventory ownership, receives live damage, and records outfit changes during a hit flash and a strike effect. It also records the held death pose, starts a successor through the death screen and reloads the successor through Title Continue. The walk inputs and strike cue are deterministic view samples. Travel, incoming damage, death, inventory and save operations use the game paths.

The comparator checks all 1280×720 frames at zoom 1.0. The promoted unflagged and flagged frames must match each other and the pre-change flagged controls pixel for pixel in all three asset conditions. The pre-change unflagged comparison checks matching ticks, camera, positions, hit feedback and lifecycle state, with pixel changes confined to the player area when the renderer changes. The explicit previous renderer is checked against pre-change plain launch. Inspect the paired motion frames for outline, layering, shadow, health-bar clearance and grip.

## GUT evidence

```bash
python3 -B tools/verify_jgt22.py gut "$evidence/staged" "$evidence/gut"
python3 -B tools/verify_jgt22.py compare-gut "$evidence/gut" "$evidence/staged"
```

The runner keeps the raw `bash tools/test.sh [filter] --audio-driver Dummy -gdisable_colors` log, XML and exit code for each run. The comparison validates the plain or styled pinned 4.7.2 banner in memory, existing test identities and assertion counts, failure identities and exact contexts. The matrix checks all 140 outfit/armor/weapon combinations over all 100 poses, including the empty armor and weapon slots.

The verified launch baseline is 1246/1268 with 22 known failures, 238 engine diagnostics and 197 markers. The candidate expectation is 1252/1274 with those same failures and markers. The default startup expectation changes from the previous renderer to 128px. The existing forced invalid-config warning is replaced in its original case. Seven additional warnings are expected in the intentional degradation cases for an unknown outfit, a partial outfit sheet, a blank previous pose sheet, two bad armor sheets and two bad weapon sheets. The stacked body regression adds five exact warnings for unavailable design renderers, blank body art, marker selection and a missing body sheet. The expected total is 250 diagnostics. The historical 1153/1177 comparison retains the two established art test resolutions and the known `guardian_hole` assertion line change from 311 to 312.

## Metadata and review

```bash
python3 -B tools/verify_jgt22.py sync-metadata \
  "$evidence/staged/after/normal/project" "$after" "$evidence/import/after-normal.log"
```

The optional sync requires the pinned import log and identical capture source bytes. It only copies an absent capture-driver UID. Keep the staged source hashes, all raw logs and exit codes, XML reports, traces and PNGs for review. The external evidence and any metadata sync must be completed before first review.
