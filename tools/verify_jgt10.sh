#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "Usage: bash tools/verify_jgt10.sh POST_JGT9_BASELINE CANDIDATE_CHECKOUT NEW_EXTERNAL_OUTPUT_DIR" >&2
  exit 2
fi
baseline="$(realpath -e -- "$1")"
candidate="$(realpath -e -- "$2")"
output="$(realpath -m -- "$3")"
for tree in "$baseline" "$candidate"; do
  case "$output/" in
    "$tree/"*|/)
      echo "Choose an output directory outside both checkouts." >&2
      exit 2
      ;;
  esac
done
mkdir -p -- "$(dirname -- "$output")"
mkdir -- "$output"
scratch="$(mktemp -d -- "$output/.scratch.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

verifier="$candidate/tools/verify_jgt10.py"
capture="$candidate/tools/capture_jgt10.gd"
for revision in baseline candidate; do
  git -C "${!revision}" rev-parse HEAD > "$output/$revision-revision.txt"
  python3 -B "$verifier" stage "${!revision}" "$scratch/$revision-snapshot"
  (
    cd "$scratch/$revision-snapshot"
    find . -type f -print0 | sort -z | xargs -0 sha256sum
  ) > "$output/$revision-inputs.sha256"
done
cp -- "$capture" "$scratch/capture.gd"
sha256sum "$scratch/capture.gd" "$verifier" "$candidate/tools/verify_jgt10.sh" > "$output/harness.sha256"

set_case() {
  local run_dir="$scratch/$1"
  local project="$run_dir/project"
  mkdir -- "$run_dir"
  cp -a --reflink=auto -- "$scratch/$2-snapshot" "$project"
  export XDG_DATA_HOME="$run_dir/user" XDG_CONFIG_HOME="$run_dir/config" XDG_CACHE_HOME="$run_dir/cache"
  cd "$project"
}

import_project() {
  local log="$1"
  timeout --kill-after=5s 180s tools/godot --headless --audio-driver Dummy --import 2>&1 | tee "$log"
  check_log "$log"
}

check_log() {
  if rg -n 'ERROR:|Parse Error|Failed to (load|compile)' "$1"; then
    exit 1
  fi
}

for revision in baseline candidate; do
  (
    set_case "$revision-tests" "$revision"
    import_project "$output/$revision-import.log"
    for suite in player_design_candidate player_outfit character_appearance game_glue full; do
      filter="test_$suite.gd"
      if [[ "$suite" == full ]]; then filter=""; fi
      prefix="$output/$revision-$suite"
      status=0
      timeout --kill-after=5s 600s bash tools/test.sh "$filter" --audio-driver Dummy \
        "-gjunit_xml_file=$prefix.xml" 2>&1 | tee "$prefix.log" || status=$?
      printf '%s\n' "$status" > "$prefix.status"
    done
  )
  rm -r -- "$scratch/$revision-tests"
done
python3 -B "$verifier" tests "$output"

for revision in baseline candidate; do
  for mode in normal flagged missing legacy-outfit unsupported swaps no-obsolete; do
    if [[ "$revision" == baseline && "$mode" == no-obsolete ]]; then continue; fi
    (
      set_case "$revision-$mode" "$revision"
      case "$mode" in
        missing)
          layer=assets/characters/player_design/staged_action/jgt5/tee.png
          rm -- "$layer" "$layer.import"
          ;;
        no-obsolete)
          rm -r -- assets/characters/player_design/{action,locomotion}
          ;;
      esac
      destination="$output/$revision-$mode"
      mkdir -- "$destination"
      import_project "$destination-import.log"
      flag=()
      if [[ "$mode" != normal && "$mode" != legacy-outfit ]]; then flag=(--character-128); fi
      log="$destination.log"
      timeout --kill-after=5s 180s xvfb-run -a -s '-screen 0 1600x900x24' \
        tools/godot --audio-driver Dummy --rendering-method gl_compatibility --rendering-driver opengl3 \
          --resolution 1280x720 --fixed-fps 30 --script "$scratch/capture.gd" \
          -- "$destination" "$mode" "${flag[@]}" 2>&1 | tee "$log"
      check_log "$log"
      if [[ "$revision" == candidate && "$mode" == missing ]]; then
        rg -F 'WARNING: MainView: 128px character candidate incomplete; using legacy player appearance' "$log"
      fi
      test -s "$destination/trace.json"
    )
    rm -r -- "$scratch/$revision-$mode"
  done
done
python3 -B "$verifier" captures "$output"
