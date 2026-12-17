Run on Linux with Python 3, Pillow, Xvfb, OpenGL software rendering and the pinned Godot 4.7.2 Linux release archive available. Use separate, hydrated checkouts of 52bccfc5a52c88d407e9aad23645ef942d7de888 and d6c35091de2473493810d9ab2ab4d6ae7a2be3c3. The candidate may be the worktree at 52bccfc with the JGT-25 changes or a checkout of commits descended from 52bccfc. Output must be a new path outside all three checkouts.

```sh
python3 -B /path/to/candidate/tools/verify_jgt25.py \
  /path/to/clean-52bccfc /path/to/candidate /path/to/clean-d6c3509 \
  /path/to/Godot_v4.7.2-stable_linux.x86_64.zip /path/to/new-evidence
```

The archive is checked against `tools/godot-version.txt`. The command stages tracked project inputs, the inherited capture driver and its metadata, candidate capture driver, pinned wrapper and binary into the evidence directory. It stops for missing inputs or unhydrated LFS files. It uses isolated XDG directories, and neither imports nor writes into a checkout. Each staged project executes `tools/godot --headless --audio-driver Dummy --import` before its test or capture run.

For the merged baseline and candidate, the staged projects run each of `floor1_ruin`, `zone_view`, `world_transitions`, `world_travel_flow`, `game_glue`, and the full suite. For the historical checkout they run the full suite. Each invocation uses `tools/test.sh FILTER --audio-driver Dummy -gdisable_colors -gjunit_xml_file=OUTPUT.xml`; the full-suite filter is the empty string. Raw logs, JUnit XML and exit codes are retained. The comparison checks identities, assertion counts, failures, diagnostics and scoped log context, rejects skips and load errors, and applies the existing historical resolution checks. Baseline totals must be 76 focused passes, 1257/1279 full, and 1153/1177 historical.

For each configured and fallback atlas, native captures use `xvfb-run -a -s '-screen 0 1600x900x24' tools/godot --audio-driver Dummy --rendering-method gl_compatibility --rendering-driver opengl3 --resolution 1280x720 --fixed-fps 30 --script res://tools/capture_jgt25.gd -- OUTPUT MODE REVISION`. The driver records the southern approach, entrance, chamber entry and combat, and the actual return through (10,14). The comparison checks all frame records, positions, poses, camera centers, ticks and zoom across revisions. Inspect the resulting PNGs for art quality, telegraph contrast, stairs, seams, and the return cue; trace equality does not establish visual quality.

The command stops at the first failed verification and leaves staged projects and raw evidence in place for diagnosis. It does not sync metadata into either checkout. Missing source-verified metadata must be handled separately before review.
