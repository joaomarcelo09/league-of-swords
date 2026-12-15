# JGT-16 Wayfarer verification

Wayfarer uses six original clothing atlases in the existing `tee` and `pants` slots. The atlas cells follow the shared four-direction pose manifests. The generator fits original garment panels, scarf, leather strap, canvas bedroll and satchel to the shared clothing footprint using integer polygon rasterization. It uses the existing layer order and source anchor. The live candidate uses nearest sampling at scale 0.625.

## Linux setup

Run from the JGT-16 checkout with Python 3.10 or newer, Pillow, hydrated Git LFS sources and the pinned Linux `tools/godot` binary installed in both checkouts. Xvfb and OpenGL compatibility rendering are required for captures. Supply the actual integration base, which may contain intervening main merges after `6399c73f885142b42a2d44c90f0e7926ac699f7a`. The candidate must contain that integration base. Record the base, candidate and confirmed merge order in the review evidence.

```bash
before=/absolute/path/to/integration-base
after=/absolute/path/to/jgt16-candidate
evidence="$(mktemp -d /tmp/jgt16-evidence.XXXXXXXX)"

python3 -B tools/verify_jgt16.py assets "$after" "$evidence/art"
python3 -B tools/verify_jgt16.py stage "$before" "$after" "$evidence/staged"
```

The art command regenerates twice and checks the six LFS paths and exact PNG bytes. To regenerate directly into an external directory, use `python3 -B tools/gen_jgt16.py --source "$after" --out "$evidence/regenerated"`. Staging records both Git heads and scratch input hashes. The staged projects contain the fixtures needed by the full suite. Imports, saves, test output and captures stay outside the source checkouts.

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
    tools/godot --headless --audio-driver Dummy --import >"$evidence/gut/$revision-import.log" 2>&1 || exit 1
    for suite in wayfarer_outfit player_outfit player_design_candidate game_glue full; do
      filter="test_${suite}.gd"
      if [[ "$suite" == full ]]; then filter=""; fi
      prefix="$evidence/gut/$revision-$suite"
      status=0
      bash tools/test.sh "$filter" --audio-driver Dummy -gdisable_colors "-gjunit_xml_file=$prefix.xml" >"$prefix.log" 2>&1 || status=$?
      printf '%s\n' "$status" >"$prefix.exit"
    done
  ) || exit 1
done
python3 -B tools/verify_jgt16.py compare-gut "$evidence/gut"
```

Keep the untouched logs, exit codes and XML from each independently collected run. Review both import logs for diagnostics. Pinned GUT can emit a styled startup line even with `-gdisable_colors`. The contextual comparison strips terminal styling in memory. The comparator requires every existing test identity and result, identical assertion counts for unchanged cases, the two strengthened passing cases, and three passing additions. It compares exact failure messages, diagnostics and assertion markers, including their test context. It rejects skipped cases and derives totals from the supplied pair.

## Matched motion capture

Use the imported scratch projects from the previous section. The capture command can be run again with a fresh output directory and does not invoke GUT.

```bash
python3 -B tools/verify_jgt16.py capture "$evidence/staged" "$evidence/native"
python3 -B tools/verify_jgt16.py compare-captures "$evidence/native"
```

The driver uses the authored Tavi interior, a real right-click merchant interaction and the Claim and Wear buttons. It checks the saved outfit before returning through the door. Compare the matching `tavi-default`, `tavi-choose`, `tavi-selected` and `tavi-wayfarer` PNGs. The meadow route starts in `floor1_x0_y0`. A fixed-tick view fixture drives the full side stride, north attack and recovery with an impact slash, a hit reaction with flash, and eight held death frames. Both projects use the same input pose state, camera and ticks, at 1280×720 and zoom 1. Review both sets at native size for clothing construction, directional accessory depth, clear face and hands, separate legs and feet, grounded shadow, and continuity during the switch.

## Import metadata and review

From the candidate checkout, copy only missing Godot-generated sidecars for the six new PNGs and the capture driver. The sync command checks every source against the imported scratch bytes and refuses to overwrite present sidecars.

```bash
python3 -B tools/verify_jgt16.py sync-metadata "$evidence/staged/after/project" "$after"
```

Include the generated metadata in the candidate and repeat integrated verification on the final review revision. Preserve the paired logs, hashes and native captures for security review and reviewer approval. The Git-coder checks the provider status on the exact PR head after approval.
