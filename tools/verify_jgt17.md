# JGT-17 Workshop verification

Workshop uses the existing 128 px clothing slots and four-view pose manifests. The leather bib, split apron, rear straps, stitched edges and apron-mounted hammer follow the torso and hips, including the held death pose. The shared renderer provides the right-hand grip, articulated limbs, authored shadow, anchor and nearest sampling at scale 0.625.

## Linux setup and regeneration

Run from the candidate checkout with Python 3.10 or newer, Pillow 13, hydrated Git LFS PNGs and the pinned Linux Godot binary installed in both checkouts. Xvfb with an OpenGL compatibility driver is needed for captures. Use the actual integration base and its descendant candidate. The reference base is `57d92ce87655c52e7d26f08dfc3f0247f4f72f6f`.

```bash
before=/absolute/path/to/integration-base
after=/absolute/path/to/jgt17-candidate
evidence="$(mktemp -d /tmp/jgt17-evidence.XXXXXXXX)"

python3 -B tools/verify_jgt17.py assets "$after" "$evidence/art"
python3 -B tools/verify_jgt17.py stage "$before" "$after" "$evidence/staged"
```

The asset command regenerates twice, checks PNG bytes and checks Git LFS attributes and committed pointers when present. It composites all 52 idle and walk poses in draw order and checks for a connected two-tone steel head with nearest sampling at scale 0.625 across subpixel phases. The standalone regeneration command writes to external scratch space.

```bash
python3 -B tools/gen_jgt17.py --source "$after" --out "$evidence/regenerated"
```

Staging copies the required project fixtures, records both Git heads and hashes the scratch inputs. Keep the input hashes, import logs and verification output with the review evidence.

## Import the scratch projects

```bash
mkdir "$evidence/import"
for revision in before after; do
  stage="$evidence/staged/$revision"
  (
    cd "$stage/project" || exit 1
    export XDG_DATA_HOME="$stage/user"
    export XDG_CONFIG_HOME="$stage/config"
    export XDG_CACHE_HOME="$stage/cache"
    tools/godot --headless --audio-driver Dummy --import
  ) >"$evidence/import/$revision.log" 2>&1 || exit 1
done
```

Review both import logs for diagnostics.

## Paired GUT evidence

```bash
mkdir "$evidence/gut"
for revision in before after; do
  stage="$evidence/staged/$revision"
  (
    cd "$stage/project" || exit 1
    export XDG_DATA_HOME="$stage/user"
    export XDG_CONFIG_HOME="$stage/config"
    export XDG_CACHE_HOME="$stage/cache"
    for suite in workshop_outfit player_outfit player_design_candidate full; do
      filter="test_${suite}.gd"
      if [[ "$suite" == full ]]; then filter=""; fi
      prefix="$evidence/gut/$revision-$suite"
      status=0
      bash tools/test.sh "$filter" --audio-driver Dummy -gdisable_colors "-gjunit_xml_file=$prefix.xml" >"$prefix.log" 2>&1 || status=$?
      printf '%s\n' "$status" >"$prefix.exit"
    done
  ) || exit 1
done
python3 -B tools/verify_jgt17.py compare-gut "$evidence/gut" "$evidence/staged"
```

Keep the raw logs, XML and exit codes, including Godot's styled startup line. The comparator checks all test identities, results and assertion counts, with allowances for two new passing tests and added assertions in the live-switch test. It checks failure messages, diagnostic and assertion markers, and their test context. Skips and load errors fail verification. The reference full run has 1227 of 1249 passing tests, 22 failures, 238 diagnostics and 197 pre-summary markers. Each supplied base and candidate pair is compared directly.

## Matched native captures

Use the imported scratch projects. The capture command uses fresh user directories for each revision. Repeat it with a fresh destination to collect another pair.

```bash
python3 -B tools/verify_jgt17.py capture "$evidence/staged" "$evidence/native"
python3 -B tools/verify_jgt17.py compare-captures "$evidence/native"
```

Compare the paired 1280×720 PNGs at zoom 1.0. The driver right-clicks Orrin and uses **Claim Workshop outfit**, then right-clicks Tavi and uses **Wear Workshop**. It returns to Orrin, saves, opens the title scene and uses **Continue**. The first resumed frame shows the equipped hero at the exterior return tile. The following frames show the hero back inside the workshop. The meadow fixture then advances a full east and west stride, south attack contact, north recovery, hurt with flash and eight held death ticks. The comparison checks all 97 frames per revision for flow, framing, pose, timing and visible differences. It checks the steel head in equipped idle and walking captures with the merchant panel closed, compares numeric flash RGBA per tick, and verifies visible actor brightening between matching hurt poses in each revision. Review the matched PNGs for apron readability, tool attachment, unobstructed grip and a single grounded shadow.

## Metadata and review

Sync missing sidecars from the candidate scratch import. The command requires byte equality for each source, compares existing sidecars with the pinned scratch import and creates only missing files.

```bash
python3 -B tools/verify_jgt17.py sync-metadata "$evidence/staged/after/project" "$after"
```

Repeat integrated verification with the generated metadata on the final review revision. Attach the paired evidence for security review and reviewer approval. The Git-coder checks provider status on the exact PR head.
