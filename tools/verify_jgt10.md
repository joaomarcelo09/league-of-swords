# JGT-10 Linux verification

JGT-10 started at `c773bee4424fd9ee659f90ac1ae499bca25c8184`, which includes the JGT-5 merge `7a160d9`. Integrate the candidate over `76ccc0f365e4225ccc92249540012cebbce25edb` for paired evidence. That JGT-9 baseline passed 1195 of 1219 GUT tests with 24 failures and 853 pre-summary markers. The verifier derives candidate expectations from test identities, the seven additions, and the two scoped resolutions below.

- `test_staged_layers_reproduce_each_candidate_frame` failed solely because `Image.load_from_file` emitted 632 legacy PNG warnings. Compare all 88 source frames as exact raw RGBA, including transparent RGB. The verifier checks the removal of those warnings, their 632 engine markers, and the associated GUT failure in the focused and full logs.
- `test_candidate_composites_have_hard_alpha_and_ground_padding` had 23 failures on the old row-120 invisibility assertion at line 42. Verify all 100 imported poses with separate checks for standing padding, death contact, walk soles and trailing rows, and the anchored shadow. The verifier checks removal of exactly those 23 assertion markers and their associated test failure in both logs.

The focused baseline passed 6 of 8 tests and 1559 of 1583 assertions, with 656 pre-summary markers and 632 warnings. Preserve all other failures and diagnostics by identity and multiplicity, including the existing `game_glue` failure. Run the 299-case malformed manifest matrix to completion with zero engine diagnostics. Repeat the external review of the 100 imported poses, 1004 active layers, and 72 outfit transfers before review.

Both checkouts need materialized LFS files and the pinned Linux binary installed with `bash tools/install_godot.sh`. Use Python 3 with Pillow, Xvfb and an OpenGL compatibility driver. The runner records Git revisions and hashes the staged inputs, including tracked-file changes present in an uncommitted candidate. Use the same source inputs for review and exact-head verification.

```bash
set -euo pipefail
before=/absolute/path/to/integrated-post-jgt9
after=/absolute/path/to/jgt10-review-head
test "$(git -C "$before" rev-parse HEAD)" = 76ccc0f365e4225ccc92249540012cebbce25edb
test "$(git -C "$before" rev-parse 'HEAD^{tree}')" = f5dc402d785739eec23e23091ef9f3fe7c7c5d5d
evidence=$(mktemp -d /tmp/jgt10.XXXXXXXX)
generated="$evidence/generated"
mkdir -- "$generated"

python3 -B "$after/tools/gen_jgt2.py" --output "$generated/staged_locomotion/jgt2"
python3 -B "$after/tools/gen_jgt5.py" --assets "$generated"
for layout in staged_locomotion/jgt2 staged_action/jgt5 staged_death/jgt5; do
  for asset in "$generated/$layout/"*; do
    cmp "$asset" "$after/assets/characters/player_design/$layout/${asset##*/}"
  done
done

bash "$after/tools/verify_jgt10.sh" "$before" "$after" "$evidence/paired"
```

The runner stages allowlisted project files using the existing JGT-7 staging helper. Each run receives a fresh scratch project and isolated user, config and cache directories. The runner imports both revisions with `tools/godot --headless --audio-driver Dummy --import`. It runs `bash tools/test.sh` for the four focused suites and the full suite on each version, records JUnit, logs, and exit status, checks for load failures and missing or skipped tests, and compares failure and diagnostic identities. The malformed candidate fallback test emits one expected warning in its focused run and one in the full run. The runner removes scratch state on exit or interruption.

JGT-10 adds these tracked fixtures to both staged revisions at their original paths. Missing mandatory files stop staging.

- `tools/gen_floor1_layout.py`, imported by `test/unit/test_floor1_shops.gd:159`.
- `docs/img/jgt-175/runtime-data.js`, opened by `test/unit/test_player_action_assets.gd:211`.
- `north.png`, `south.png`, `east.png`, and `west.png` in each of `docs/img/jgt-167/standing`, `docs/img/jgt-168/idle`, `docs/img/jgt-169/recovery`, `docs/img/jgt-169/attack`, and `docs/img/jgt-169/death`, loaded by `test/unit/test_player_action_assets.gd:124–138`.

The stager copies the original bytes from the hydrated checkout and includes matching `.png.import` files when tracked. For images without a tracked sidecar, pinned Godot import can generate it in scratch.

Native captures use the real main scene, a saved profile in town, a stationary courtyard target, two simulation-driven strikes, and the Orrin’s Workshop door. Capture every combat tick, every fourth tick of the walk to the door, and each of the first eight indoor ticks. The traces record simulation tick, pose, camera framing, selected outfit, and slash placement for every tick. Compare the following at 1280×720 and zoom 1.0.

- Normal and `--character-128` launches on both revisions.
- Flagged launches with the authored action tee atlas and its import descriptor removed on disposable copies.
- Normal and flagged launches with a saved Wayfarer selection, plus live swaps during both strike windows.
- The candidate with the obsolete 64px locomotion and action trees removed on a disposable copy.

Review the paired frames for silhouette, foot anchor, right-hand grip, depth changes, contact and recovery. The verifier checks identical simulation and camera traces, unchanged normal and matching legacy frames, equivalent missing-layer and missing-obsolete-sheet results, and the candidate slash atlas row, origin and scale. Include the generated comparison, paired outputs, visual review and security review with the review evidence. Provider checks and reviewer approval apply to the exact PR head after authorized delivery.

Each outfit with 128px art declares `candidate_128` on its `player_*` appearance. Specify one `frames.json` for each of `locomotion`, `action`, and `death` under `res://assets/characters/player_design/`. The manifests name the body, clothing, equipment, shadow and accent atlases and specify each directional frame cell and its local draw order. Optional `slots` entries replace `pants`, `tee`, `sword`, or `grip` with compatible PNG atlases. Each overridden slot supplies full paths for all three manifest groups, aligned to the same cells and grip sockets. Outfits continue to declare their matching 64px `sheet_root` for legacy fallback.
