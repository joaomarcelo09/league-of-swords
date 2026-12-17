# JGT-23 external Linux evidence

Use clean checkouts of `8fc2eb6e9865173ab6b78cb1ed3b0edd755f7462` and `d6c35091de2473493810d9ab2ab4d6ae7a2be3c3` and the candidate checkout. Install the pinned Godot 4.7.2 and hydrate LFS inputs in each checkout. Python 3, Pillow and Xvfb are required. The evidence path must be outside all checkouts.

```sh
before=/absolute/path/to/8fc2eb6
after=/absolute/path/to/jgt-23
historical=/absolute/path/to/d6c3509
evidence=$(mktemp -d /tmp/jgt23-evidence.XXXXXXXX)
cd "$after"
python3 -B tools/verify_jgt23.py stage "$before" "$after" "$historical" "$evidence/staged"
python3 -B tools/verify_jgt23.py import "$evidence/staged" "$evidence/import"
python3 -B tools/verify_jgt23.py capture "$evidence/staged" "$evidence/native"
python3 -B tools/verify_jgt23.py compare-captures "$evidence/native"
python3 -B tools/verify_jgt23.py gut "$evidence/staged" "$evidence/gut"
python3 -B tools/verify_jgt23.py compare-gut "$evidence/gut" "$evidence/staged"
```

The stage creates separate configured and fallback projects for both revisions and a historical project. It copies the inherited capture dependencies and their tracked metadata, records input hashes before import, and changes the fallback atlas only in the staged copy. Captures use isolated user directories. The driver walks with simulation commands, records each entry and exit, right-clicks each merchant, and opens the safety notice and route notes. The comparator checks matching player states, poses, ticks, cameras and interaction frames, as well as both atlas modes. Inspect the paired native images for legibility and layering.

The GUT comparison keeps raw logs, JUnit files and exit codes and checks case identities, assertion counts, failures, diagnostic contexts and the historical resolutions. Preserve all evidence through review. The new capture driver and SVG require source-verified import metadata. Once external import has succeeded, compare the staged sources with the checkout and copy only absent metadata:

```sh
cmp "$evidence/staged/after/project/tools/capture_jgt23.gd" "$after/tools/capture_jgt23.gd"
cmp "$evidence/staged/after/project/assets/tiles/tavi_cues.svg" "$after/assets/tiles/tavi_cues.svg"
test ! -e "$after/tools/capture_jgt23.gd.uid" && cp "$evidence/staged/after/project/tools/capture_jgt23.gd.uid" "$after/tools/capture_jgt23.gd.uid"
test ! -e "$after/assets/tiles/tavi_cues.svg.import" && cp "$evidence/staged/after/project/assets/tiles/tavi_cues.svg.import" "$after/assets/tiles/tavi_cues.svg.import"
```
