import collections
import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from verify_jgt19 import check_log_context, read_raw_gut
from verify_jgt20 import check_historical

ADDED = {
    ("test/unit/test_floor1_eastern_circuit.gd", "test_south_marker_uses_directional_wayfinding_source"),
    ("test/unit/test_zone_view.gd", "test_wayfinding_and_profession_layers_rebuild_in_both_atlas_modes"),
}
ASSERTION_ADDITIONS = {
    ("test/unit/test_floor1_eastern_fork.gd", "test_fork_preserves_chunk_and_renders_wayfinding"): 10,
    ("test/unit/test_floor1_eastern_landmark.gd", "test_landmark_preserves_tiles_and_spawns"): 3,
}
SUITES = ("floor1_eastern_fork", "floor1_eastern_landmark", "floor1_eastern_circuit", "zone_view", "full")
ANSI = re.compile(r"(?:\x1b\[|\x9b)[0-9;:]*m")
DIAGNOSTIC = re.compile(r"^(?:SCRIPT ERROR|SHADER ERROR|ERROR|WARNING):")


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def read_run(root, revision, suite):
    prefix = root / f"{revision}-{suite}"
    log = ANSI.sub("", prefix.with_suffix(".log").read_text())
    require("= Run Summary" in log and not re.search(r"Parse Error|Failed to (?:load|compile) script|Nothing was run", log), f"Incomplete run: {prefix}")
    cases = ET.parse(prefix.with_suffix(".xml")).findall(".//testcase")
    require(cases and not any(case.findall("skipped") or case.findall("error") for case in cases), f"Missing, skipped or errored tests: {prefix}")
    identities = collections.Counter((case.attrib["classname"], case.attrib["name"]) for case in cases)
    counts = {(case.attrib["classname"], case.attrib["name"]): int(case.attrib["assertions"]) for case in cases}
    failures = collections.Counter((case.attrib["classname"], case.attrib["name"], failure.text) for case in cases for failure in case.findall("failure"))
    assertions = collections.Counter(line.strip() for line in log.splitlines() if line.strip().startswith("[Failed]"))
    diagnostics = collections.Counter(line.strip() for line in log.splitlines() if DIAGNOSTIC.match(line.strip()))
    status = int(prefix.with_suffix(".exit").read_text())
    require(status == int(bool(failures)), f"Unexpected exit: {prefix}")
    passed = sum(case.get("status") == "pass" for case in cases)
    require(passed + sum(failures.values()) == len(cases), f"Unreported result: {prefix}")
    print(f"{prefix.name}: {passed}/{len(cases)} passed")
    return identities, failures, assertions, diagnostics, passed, len(cases), counts


def tests(root):
    for suite in SUITES:
        before = read_run(root, "before", suite)
        after = read_run(root, "after", suite)
        old_raw = read_raw_gut(root / f"before-{suite}")
        new_raw = read_raw_gut(root / f"after-{suite}")
        check_log_context(suite, old_raw[4:], new_raw[4:])
        require(old_raw[1:4] == new_raw[1:4], f"Scoped diagnostics or failures differ: {suite}")
        if suite == "full":
            require(before[4:6] == (1255, 1277), "Full baseline differs from 1255/1277")
            check_historical(root / "historical", old_raw[0], old_raw[1], old_raw[4:])
        added = collections.Counter(test for test in ADDED if suite == "full" or f"test_{suite}.gd" in test[0])
        require(after[0] == before[0] + added, f"Test identities differ: {suite}")
        for identity, count in before[6].items():
            require(after[6].get(identity) == count + ASSERTION_ADDITIONS.get(identity, 0), f"Assertion count differs: {suite} {identity}")
        for name, old, new in zip(("failures", "assertions", "diagnostics"), before[1:4], after[1:4]):
            require(old == new, f"{suite} {name} differ: added {new - old}; removed {old - new}")
    print("Test identities, failures, assertions and diagnostics match the baseline.")


def captures(root):
    for mode in ("configured", "fallback"):
        before = json.loads((root / f"before-{mode}" / "trace.json").read_text())
        after = json.loads((root / f"after-{mode}" / "trace.json").read_text())
        require(before == after, f"Capture framing, player, ticks or animation differ: {mode}")
        require(before["size"] == [1280, 720] and before["tick_hz"] == 30, f"Unexpected capture dimensions: {mode}")
        frames = before["frames"]
        require(len(frames) == 366 and {frame["site"] for frame in frames} == {"fork", "fork-upper", "fork-south", "north", "south", "beacon"}, f"Incomplete capture: {mode}")
        for revision in ("before", "after"):
            for frame in frames:
                require((root / f"{revision}-{mode}" / frame["image"]).is_file(), f"Missing image: {frame['image']}")
                require(frame["zoom"] == 1.0, "Unexpected zoom")
    print("Capture traces and frames match; inspect images for legibility and hero clearance.")


if __name__ == "__main__":
    require(len(sys.argv) == 3 and sys.argv[1] in ("tests", "captures"), "Usage: verify_jgt24.py tests|captures OUTPUT")
    (tests if sys.argv[1] == "tests" else captures)(Path(sys.argv[2]))
