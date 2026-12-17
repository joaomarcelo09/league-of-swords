#!/usr/bin/env bash
set -euo pipefail
if [[ $# -ne 4 ]]; then
  echo "Usage: bash tools/test_jgt24.sh BASELINE CANDIDATE HISTORICAL OUTPUT" >&2
  exit 2
fi
baseline="$(realpath -e -- "$1")"
candidate="$(realpath -e -- "$2")"
historical="$(realpath -e -- "$3")"
output="$(realpath -m -- "$4")"
[[ "$(git -C "$baseline" rev-parse HEAD)" == "3392eab30d410f11b71fe527ab48f9d850194761" ]]
[[ "$(git -C "$historical" rev-parse HEAD)" == "d6c35091de2473493810d9ab2ab4d6ae7a2be3c3" ]]
for tree in "$baseline" "$candidate" "$historical"; do
  case "$output/" in "$tree/"*|/) exit 2;; esac
done
mkdir -- "$output"
scratch="$(mktemp -d -- "$output/.scratch.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
for revision in before after historical; do
  tree="$baseline"
  if [[ "$revision" == after ]]; then tree="$candidate"; fi
  if [[ "$revision" == historical ]]; then tree="$historical"; fi
  run="$scratch/$revision"
  project="$run/project"
  python3 -B "$candidate/tools/verify_jgt7.py" stage "$tree" "$project" tests
  mkdir -p "$run/user" "$run/config" "$run/cache"
  (
    cd "$project"
    export XDG_DATA_HOME="$run/user" XDG_CONFIG_HOME="$run/config" XDG_CACHE_HOME="$run/cache"
    tools/godot --headless --audio-driver Dummy --import > "$output/$revision-import.log" 2>&1
    suites=(floor1_eastern_fork floor1_eastern_landmark floor1_eastern_circuit zone_view full)
    if [[ "$revision" == historical ]]; then suites=(full); fi
    for suite in "${suites[@]}"; do
      filter="$suite"
      if [[ "$suite" == full ]]; then filter=""; fi
      prefix="$output/$revision-$suite"
      if [[ "$revision" == historical ]]; then
        mkdir -p "$output/historical"
        git -C "$tree" rev-parse HEAD > "$output/historical/revision.sha"
        prefix="$output/historical/full"
      fi
      status=0
      tools/test.sh "$filter" --audio-driver Dummy -gdisable_colors "-gjunit_xml_file=$prefix.xml" > "$prefix.log" 2>&1 || status=$?
      printf '%s\n' "$status" > "$prefix.exit"
    done
  )
done
python3 -B "$candidate/tools/verify_jgt24.py" tests "$output"
