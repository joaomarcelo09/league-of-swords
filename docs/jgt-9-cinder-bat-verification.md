# Cinder Bat verification

Run this on Linux with two disposable, hydrated LFS checkouts and the pinned Godot binary installed for each checkout's `tools/godot`. Use the latest verified integrated main including JGT-7 as the baseline, then the exact candidate head integrated over that same baseline. Record both SHAs and compare fresh runs. Local implementation began at `d33c602ae9510fccf9f9bff1b1030fbe84105bf9`, before JGT-7 merged at `c773bee4424fd9ee659f90ac1ae499bca25c8184`. The verifier uses current reports.

## Generation, import and GUT

Run from the disposable candidate checkout with Bash, Python 3 and ripgrep. All logs and manifests go to the external output directory. The generation verifier regenerates all three enemy sheets twice in temporary directories and compares the Cinder Bat output with the LFS asset. It compares unrelated generator outputs and assets against the baseline, then probes the bounds guard on former hurt overflow poses and the last row.

```bash
set -euo pipefail
BEFORE="$(realpath /absolute/path/to/verified-integrated-baseline)"
AFTER="$(pwd -P)"
OUT="$(mktemp -d /tmp/jgt9-evidence.XXXXXXXX)"
printf 'Evidence directory %s\n' "$OUT"
git -C "$BEFORE" rev-parse HEAD > "$OUT/before.sha"
git -C "$AFTER" rev-parse HEAD > "$OUT/after.sha"

python3 -B tools/verify_jgt9.py sprites "$BEFORE" "$AFTER" | tee "$OUT/generation.log"

verify_revision() (
  cd "$1"
  revision="$2"
  export XDG_DATA_HOME="$OUT/$revision-user"
  export XDG_CONFIG_HOME="$OUT/$revision-config"
  export XDG_CACHE_HOME="$OUT/$revision-cache"
  mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
  tools/godot --headless --audio-driver Dummy --import 2>&1 | tee "$OUT/$revision-import.log"
  if rg -n 'ERROR:|Parse Error|Failed to (load|compile)' "$OUT/$revision-import.log"; then
    exit 1
  fi
  for suite in enemy_sprite enemy_appearances entity_draw_order character_animation full; do
    filter="test_$suite.gd"
    if [[ "$suite" == full ]]; then filter=""; fi
    report="$OUT/$revision-$suite"
    status=0
    tools/test.sh "$filter" --audio-driver Dummy -gdisable_colors "-gjunit_xml_file=$report.xml" \
      2>&1 | tee "$report.log" || status=$?
    printf '%s\n' "$status" > "$report.exit"
  done
)
verify_revision "$BEFORE" before
verify_revision "$AFTER" after
python3 -B tools/verify_jgt9.py gut "$OUT" | tee "$OUT/gut-comparison.log"
```

The reports must contain the same existing test and assertion counts by identity, the same failure identities and messages, and the same GUT and engine diagnostic multisets. Four added cases must pass and exercise their assertions. GUT exits and the complete reports stay with the evidence.

## Native captures

Use Xvfb, Xauth, GNU timeout and OpenGL compatibility. The capture uses isolated copies of tracked project files and the pinned wrappers and binaries. It removes those copies when it exits and keeps the evidence. The script reads both input checkouts.

```bash
bash tools/capture_jgt9.sh "$BEFORE" "$AFTER" "$OUT/native"
```

Compare each `native/before/{road,grass}/{up,left,down,right}` sequence with its `native/after` counterpart at 1:1. Each includes numbered 1280×720 frames at 30 Hz with a locked camera at zoom 1.0. The replay uses the cobbled roads in Floor 1 chunk `x3_y2`, meadow in `x6_y2`, and production hero art, EntityLayer, telegraph, hit flash and defeat rendering. It supplies a deterministic movement and damage schedule through the world and view APIs. The runner compares movement, positions, attack and damage ticks, direction, animation indices, flash, fade and removal traces. A second draw within each windup tick measures how many pixels the line changes in the approach to the hero.

| Ticks | Compare |
| --- | --- |
| 001–039 | Full flight cycle while the origin moves along each route. Look for clear wing tips and a stable shadow under the moving bat. |
| 040–060 | Open and folded hover at a fixed position. Check ground anchor and HP bar clearance. |
| 061 to impact | Line warning toward the hero, then contact on the impact tick in the trace. |
| 080–091 | Hit flash and directional hurt reaction. |
| 097 to removal | Descent, fade, grounded final frame immediately before removal, and the first frame with the view gone. |

Keep the native evidence, security review, reviewer approval and green provider checks on the exact integrated PR head. Refresh evidence after integration changes or fixes.
