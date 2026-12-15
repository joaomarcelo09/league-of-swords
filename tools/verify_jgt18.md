# JGT-18 Surveyor verification

The Surveyor wears a brass compass over a slate travel tunic. The rear view and profiles show a leather route case with folded parchment. The existing 128 px pose layers supply the face, arms, boots, sword, grip, shadow and skill accent. The clothing uses the existing draw order, nearest sampling at scale 0.625 and ground anchor (64, 120).

## Linux setup and art

Run from the candidate checkout with Python 3.10 or newer, Pillow 13, hydrated Git LFS PNGs and the pinned Linux Godot installed in both checkouts. Native capture also needs Xvfb and an OpenGL compatibility driver.

```bash
before=/absolute/path/to/verified-base
after=/absolute/path/to/jgt18-candidate
historical=/absolute/path/to/d6c3509-raw-gut-evidence
evidence="$(mktemp -d /tmp/jgt18-evidence.XXXXXXXX)"

python3 -B tools/verify_jgt18.py assets "$after" "$evidence/art"
python3 -B tools/verify_jgt18.py stage "$before" "$after" "$evidence/staged"
```

The verified base is `0ff4e06ea46865947d86b319068aaf8d3ce269c3`. Staging records the checkout heads and hashes the scratch project inputs. Use clean checkouts at those heads for final evidence. The art command independently regenerates twice, checks each PNG byte and its LFS filter or committed pointer, checks raw alpha, composites all 100 poses in the authored draw order, and checks visible compass or parchment ink at 25 nearest-sampling phases.

```bash
python3 -B tools/gen_jgt18.py --source "$after" --out "$evidence/regenerated"
```

## Scratch imports

```bash
mkdir "$evidence/import"
for revision in before after; do
  stage="$evidence/staged/$revision"
  (
    cd "$stage/project" || exit 1
    export XDG_DATA_HOME="$stage/import-user"
    export XDG_CONFIG_HOME="$stage/import-config"
    export XDG_CACHE_HOME="$stage/import-cache"
    tools/godot --headless --audio-driver Dummy --import
  ) >"$evidence/import/$revision.log" 2>&1 || exit 1
done
```

Review both import logs for diagnostics. The native and GUT runs use separate scratch user data.

## Matched native capture

```bash
python3 -B tools/verify_jgt18.py capture "$evidence/staged" "$evidence/native"
python3 -B tools/verify_jgt18.py compare-captures "$evidence/native"
```

The driver sends right-click input through PlayerInput and activates the merchant buttons to claim Surveyor at Neris and equip it at Tavi. It returns equipped to Neris, saves, opens the title scene and activates **Continue**. It verifies the exterior return tile and revisits Neris equipped. It walks through the eastern fork in `chunk_x6_y2` beside the sign at local (9, 2) with the movement simulation. The meadow fixture advances both walking profiles, front and rear attacks and recoveries, a skill cue, hurt with flash and held death.

Review the 107 matched PNG pairs at 1280×720 and zoom 1.0. Check that the compass and folded map remain distinguishable on stone and grass, the near arm stays in front in each profile, the right hand stays registered through contact, and held death keeps the kit and grounded shadow. Keep both traces, PNG sets and raw capture logs. The comparator checks matching ticks, pose, player state, framing and camera, and verifies visible accessory, skill and flash pixels.

## Paired GUT evidence

```bash
mkdir "$evidence/gut"
for revision in before after; do
  stage="$evidence/staged/$revision"
  (
    cd "$stage/project" || exit 1
    export XDG_DATA_HOME="$stage/gut-user"
    export XDG_CONFIG_HOME="$stage/gut-config"
    export XDG_CACHE_HOME="$stage/gut-cache"
    for suite in surveyor_outfit player_outfit player_design_candidate full; do
      filter="test_${suite}.gd"
      if [[ "$suite" == full ]]; then filter=""; fi
      prefix="$evidence/gut/$revision-$suite"
      status=0
      bash tools/test.sh "$filter" --audio-driver Dummy -gdisable_colors "-gjunit_xml_file=$prefix.xml" >"$prefix.log" 2>&1 || status=$?
      printf '%s\n' "$status" >"$prefix.exit"
    done
  ) || exit 1
done

python3 -B tools/verify_jgt18.py compare-gut "$evidence/gut" "$evidence/staged" "$historical"
```

Keep each raw log in its original formatting, including the plain or styled Godot startup line, along with the JUnit XML and exit code. The historical evidence supplied by external QA has `full.log`, `full.xml`, `full.exit` and `revision.sha` for the original `d6c3509` checkout. The comparator checks that all 1,177 historical test identities remain present and the two established resolutions remain passing. For the verified integration base it checks the 1,229/1,251 result, 22 failing cases, 238 diagnostics and 197 pre-summary markers. Candidate comparison preserves existing identities, assertion counts, failure messages and scoped diagnostics. It expects two new passing coverage cases and additional passing assertions in the live-switch case. Skips, load errors and missing cases fail verification.

## Metadata and review

```bash
python3 -B tools/verify_jgt18.py sync-metadata "$evidence/staged/after/project" "$after"
```

Sync the six texture import sidecars and capture script UID from the pinned candidate scratch import. The command creates missing files only after checking byte equality of every matching source. Repeat the asset, import, native and paired GUT verification against the final review revision. Provide the external Linux evidence for security review and reviewer approval. The Git-coder checks provider status on the exact PR head.
