# JGT-5 action verification

The staged sheets use Scale B (0.625), a 128×128 canvas, nearest sampling and the (64,120) ground anchor. The action manifest contains six attack frames, three recovery frames, hurt and skill poses, and a separate direction-indexed slash sheet. The death manifest contains one held pose per direction. Each frame records the anatomical right grip, sword pivot and tip, canvas-relative blade angle, and back-to-front layer order. The last recovery frame uses the JGT-2 idle frame zero layers. The preview opens explicitly and uses the current player sprite to sample action state, effects and priority.

Use disposable Linux checkouts for the exact integrated candidate and the verified PR #210 baseline at `facf7b9b023b444da95736a2aa94411d77c7f161`. The implementation worktree starts at `027e5aa854fd2de09c00bbfa940fb54e8bac0408`. Both checkouts need Git LFS and the pinned Godot 4.7.2 binary installed for `tools/godot`. Captures use Xvfb, Xauth, OpenGL, GNU timeout and Python 3 with Pillow.

## Generate and import

Run from the integrated candidate checkout. Set `BEFORE` to the baseline checkout. All evidence goes in the temporary directory printed by these commands.

```bash
set -euo pipefail
AFTER="$(pwd -P)"
BEFORE="$(realpath /absolute/path/to/baseline)"
OUT="$(mktemp -d /tmp/los-jgt5.XXXXXX)"
printf '%s\n' "$OUT"
test "$(git -C "$BEFORE" rev-parse HEAD)" = facf7b9b023b444da95736a2aa94411d77c7f161
git merge-base --is-ancestor facf7b9 HEAD
git rev-parse HEAD

for tree in "$BEFORE" "$AFTER"; do
  (
    cd "$tree"
    git lfs pull
    git lfs fsck
    tools/godot --version
  )
done

python3 -B tools/gen_jgt5.py --assets "$OUT/generated"
python3 -B tools/verify_jgt5.py sources "$OUT/generated"
for group in staged_action staged_death; do
  git lfs ls-files --name-only --include="assets/characters/player_design/$group/jgt5/**"
done
git diff --exit-code facf7b9 -- src/view/main.gd src/view/player_design_sprite.gd \
  tools/jgt_174_action.py tools/jgt_175_death.py assets/characters/player_design \
  ':(exclude)assets/characters/player_design/staged_action/jgt5' \
  ':(exclude)assets/characters/player_design/staged_death/jgt5'

import_tree() (
  cd "$1"
  export XDG_DATA_HOME="$OUT/$2-user"
  tools/godot --headless --audio-driver Dummy --import --path "$PWD" 2>&1 | tee "$OUT/$2-import.log"
  if rg -n 'SCRIPT ERROR|SHADER ERROR|(^|[[:space:]])ERROR:|Parse Error|Failed to (load|compile) script' \
    "$OUT/$2-import.log"; then
    exit 1
  fi
)
import_tree "$BEFORE" before
import_tree "$AFTER" after
```

The source verifier checks exact relative paths and bytes in both regenerated groups and ignores `*.import` sidecars in both directories.

## Focused and full GUT

The focused asset and animation suites include legacy failures. Run all three suites and retain their exit codes and XML. The full comparison expects 1179/1203 on the baseline and 1186/1210 on the candidate, with the same 24 failing identities and all seven named additions passing. Every attack frame checks right-arm depth and requires at least 100 visible source blade pixels beyond the guard and 16 visible grip pixels after occlusion. The held-death asset tests check four-connected anatomy at source size and in the nearest-sampled 80×80 cell with ground anchor (40, 75), using only body layers. They also report visible blade and grip pixels after applying the manifest layer order and require at least 150 visible source blade pixels beyond the guard and 16 visible grip pixels per facing.

The external evidence counted 853 lines before GUT's Run Summary containing `[Failed]`, `SCRIPT ERROR:` or `<engine-`, once per matching line. The full log also had 869 warning and error lines in the earlier evidence. The verifier reports fresh counts and compares the pre-summary marker, full-log error and full-log warning multisets against the identical baseline command. Retain both complete logs for the comparison. Historical totals alone cannot establish that the same diagnostics occurred.

```bash
run_gut() (
  cd "$1"
  export XDG_DATA_HOME="$OUT/$2-user"
  local status=0
  tools/test.sh "$4" --audio-driver Dummy -gdisable_colors "-gjunit_xml_file=$OUT/$3.xml" \
    2>&1 | tee "$OUT/$3.log" || status=$?
  printf '%s\n' "$status" > "$OUT/$3.exit"
  test -s "$OUT/$3.xml"
  if rg -n 'Parse Error|Failed to (load|compile) script|Nothing was run' "$OUT/$3.log"; then
    exit 1
  fi
)

for suite in player_action_assets basic_attack character_animation; do
  run_gut "$AFTER" after "$suite" "test_$suite.gd"
done
run_gut "$BEFORE" before before ""
run_gut "$AFTER" after after ""
python3 -B tools/verify_jgt5.py gut "$OUT"
```

## Native capture

The scene draws the production terrain around the Floor 1 path in `floor1_x6_y2`. It steps the real simulation with move, attack and cast commands and applies damage through `WorldSim`. Each tick supplies the same position, events and camera to both sprites. The uninterrupted take starts 16 idle ticks into the cycle so its first idle after recovery samples JGT-2 frame zero. The interrupted takes hold the rendered facing and stop the slash at death. The stage contains the hero and terrain, with a stationary combat target in the simulation.

```bash
XDG_DATA_HOME="$OUT/capture-user" timeout --kill-after=5s 600s \
  xvfb-run -a -s "-screen 0 1600x900x24" tools/godot \
  --path "$AFTER" --audio-driver Dummy --rendering-driver opengl3 --resolution 1280x720 \
  res://scenes/jgt5_preview.tscn -- --jgt5-output="$OUT/native" 2>&1 | tee "$OUT/capture.log"
if rg -n 'SCRIPT ERROR|SHADER ERROR|(^|[[:space:]])ERROR:|Parse Error|Failed to (load|compile) script' \
  "$OUT/capture.log"; then
  exit 1
fi
python3 -B tools/verify_jgt5.py captures "$OUT/native"
```

Review the paired 1280×720 frames under `native/ab` at 30 fps and the named pairs under `native/stills`. Read left to right from current to staged. Check all facings for anticipation, contact, follow-through, recovery, hurt, skill cue and held death. Use each facing's `held-from-swing.png` and `held-from-walk.png` to inspect blade readability, grip attachment and boots at ground level. Inspect depth through the whole swing and the last recovery-to-idle handoff. Record the evidence, security review, reviewer approval and provider checks against the exact PR head.
