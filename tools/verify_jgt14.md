# JGT-14 NPC appearance verification

Run on Linux from the candidate checkout. The baseline checkout must be at
`8cb01828edd09f9294d2ac163e99e4e08af3ddbb`. Use hydrated LFS files and the
pinned Linux binary from `tools/godot-version.txt` in both checkouts. The
commands require Python 3.10 or newer and Pillow. Captures also require Xvfb and
the OpenGL compatibility renderer.

```bash
before=/absolute/path/to/baseline
after=/absolute/path/to/candidate
evidence="$(mktemp -d /tmp/jgt14-evidence.XXXXXXXX)"

python3 -B tools/verify_jgt14.py assets "$before" "$after" "$evidence/assets"
python3 -B tools/verify_jgt14.py gut "$before" "$after" "$evidence/gut"
python3 -B tools/verify_jgt14.py capture "$before" "$after" "$evidence/capture"
```

Each action takes a new evidence directory outside both checkouts. They can run
independently. To rerender, call only `capture` with a new directory. Paired runs
copy the GUT configuration, test code, complete project files and the original
hero fixtures to isolated scratch projects. Inputs and harness hashes, untouched
logs, exit codes, JUnit XML, import metadata, traces and PNGs stay in the evidence
folders. Only the exact Xvfb V-Sync warning is allowed in render logs.

The optional source regeneration command writes the original transparent
128×128 poses with the same integer pixel rasterizer used for hero art.

```bash
python3 -B tools/gen_jgt14.py --out "$evidence/regenerated-npcs"
```

The paired GUT action imports using `tools/godot`, then invokes the following
commands inside each scratch project with an absolute XML path for each suite.

```bash
for suite in npc_range entity_draw_order orrin_workshop apothecary_house watchkeeper_house cartographer_house; do
  bash tools/test.sh "test_${suite}.gd" --audio-driver Dummy -gdisable_colors "-gjunit_xml_file=$evidence/${suite}.xml"
done
bash tools/test.sh '' --audio-driver Dummy -gdisable_colors "-gjunit_xml_file=$evidence/full.xml"
```

The full baseline has 1,213 passes out of 1,235, with 22 known failures,
238 engine diagnostics and 197 pre-summary markers. The candidate should add
four passing cases, yielding 1,217 passes out of 1,239. The paired comparison
checks case names, status, assertion presence, exact failure messages and
diagnostic counts by message. It rejects missing or skipped cases.

Each capture run writes 620 native frames per revision and player renderer at
1280×720, camera zoom 1, and 30 ticks per second. Open the matching
`before-default` and `after-default` folders, or the corresponding
`character-128` folders. The five named interior sequences use their authored
maps and NPC identities. Classic Orrin uses the authored Floor 1 map. The
four sandbox sequences use generic merchant and unknown resident entries on
town floor or field grass. Every sequence approaches from the side, crosses
behind and in front of the NPC, passes through equal feet and ends idle beside
them. The driver sets the hero route directly so overlaps can be reproduced
regardless of pathfinding. The actual renderer selects the hero walk and idle
frames.

Compare ticks 0 and 61 for the full silhouettes and nameplates. Tick 26 places
the hero in front, tick 28 aligns both actors' feet, and tick 30 places the hero
behind. At those checkpoints the driver records the normal actor ordering with
labels hidden and renders each forced ordering for comparison. At ticks 26,
28, 30, 33–35 and 46 it also records the nameplate brought to the front as a
pixel reference. Ticks 33–35 probe overlap with the player's health bar.
Tick 46 probes overlap with the hero's body and measures the empty rows
between the isolated label ink and figure pixels, including Mara's spear.
The verifier requires at least two empty rows in every candidate scene and
compares the normal scene frames to the raised labels to check for occlusion.
Camera framing, hero poses, positions and ticks are paired across revisions. Review the images at
native size for profession readability, pixel clustering, contact shadows and
grounding.
