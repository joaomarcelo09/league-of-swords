# JGT-15 verification

Run on Linux with Python 3.10 or newer, Pillow, Git LFS, the pinned Godot executable in both checkouts, and Xvfb with OpenGL for captures. Use a clean, hydrated checkout of merged base `6399c73f885142b42a2d44c90f0e7926ac699f7a` and a hydrated candidate checkout. Use the exact PR head for review and provider checks. The verifier records revisions and input hashes and stages the project in disposable directories under each evidence directory.

Run from the candidate checkout with absolute paths to both checkouts and an existing external evidence parent. Use fresh action directories for each run.

```sh
before=/absolute/path/to/jgt15-base
after=/absolute/path/to/jgt15-candidate
evidence=/absolute/path/to/jgt15-evidence

python3 -B tools/verify_jgt15.py assets "$before" "$after" "$evidence/assets"
python3 -B tools/verify_jgt15.py capture "$before" "$after" "$evidence/capture"
python3 -B tools/verify_jgt15.py gut "$before" "$after" "$evidence/gut"
```

The asset action regenerates the five LFS PNGs twice and compares bytes. It checks the exact sheet dimensions for each revision and layer, every used and unused cell, body contact at row 62, and all 16 optional layer combinations across the 74 authored poses. It checks HP bar clearance for both idle frames in all four directions. GUT separately exercises four missing idle rows per layer, truncated sheets, an animated fallback, imported runtime layers, and repeated enemy setup through the marker and authored sprite states. The existing `.png.import` files supply the pinned import settings.

The capture action saves paired 1280×720 sequences at zoom 1.0 over ticks 0–42 in classic town and the main meadow. It replays identical positions, a reverse in feet order, damage to both living actors, and recovery. Modes are normal, `--character-128`, complete legacy, legacy with truncated idle rows, player diamond after loss of the body sheet, player diamond after loss of the appearance, missing enemy appearance, and live default→Wayfarer→default transitions during hit flashes. Fixture edits happen only in scratch. The comparison checks the clock, framing, feet positions and ordering, HP, flash, and pose data. It checks that pixel changes stay near the actors, and that 128px frames retain their authored shadows and artwork. Review the PNG pairs to assess silhouettes, stepping and contact, layer alignment, marker legibility, and HP bar visibility. The replay isolates an actor overlap and uses a pinned camera.

The GUT action stages fresh copies and runs the six focused suites and one full pass per revision. Every call uses `-gdisable_colors`. The comparison checks the merged base totals of 98/107 focused and 1217/1239 full, exact XML case and failure evidence, pre-summary markers, and engine diagnostics. It requires all seven added tests to pass with assertions. Preserve both revisions' raw logs, XML, and exit codes. Supply the historical 1153/1177 report prefix if the earlier run's `.xml`, `.log`, and `.exit` files are available. This compares historical failure identities without a third full run.

```sh
python3 -B tools/verify_jgt15.py capture-compare "$evidence/capture"
python3 -B tools/verify_jgt15.py gut-compare "$evidence/gut"
python3 -B tools/verify_jgt15.py gut-compare "$evidence/gut" \
  --original-full /absolute/path/to/historical-full
```

The capture driver uses its checked-in Godot UID when present. If missing, the capture action saves the UID emitted by pinned Godot with the matching driver source and SHA-256. Sync that UID only after confirming the target driver is byte-identical. Run the evidence checks on external Linux before review and after any fixes. Security review, reviewer approval, and green provider checks remain required on the exact PR head.
