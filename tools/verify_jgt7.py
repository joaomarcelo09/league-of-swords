from collections import Counter
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET

ADDED = {
    ("test/unit/test_floor1_east_road.gd", "test_east_exit_layers_register_across_live_chunk_views"),
    ("test/unit/test_zone_view.gd", "test_route_sources_and_edges_with_external_neighbors"),
    ("test/unit/test_zone_view.gd", "test_path_shoulders_match_whole_and_split_zones"),
    ("test/unit/test_world_tiles.gd", "test_native_path_variants_and_shoulder_masks"),
}
SUITES = (
    "floor1_east_road", "floor1_hub_roads", "floor1_eastern_fork",
    "world_transitions", "zone_view", "world_tiles", "full",
)
ANSI_SGR = re.compile(r"(?:\x1b\[|\x9b)[0-9;:]*m")
MARKERS = re.compile(r"\[Failed\]|SCRIPT ERROR:|<engine-")
DIAGNOSTICS = re.compile(r"^(?:SCRIPT ERROR|SHADER ERROR|ERROR|WARNING):")
SUMMARY = re.compile(r"^[ \t]*= Run Summary[ \t]*$", re.M)
LOAD_ERROR = re.compile(r"Parse Error|Failed to (?:load|compile) script|Nothing was run")
PROJECT_SUFFIXES = {
    ".cfg", ".fnt", ".gd", ".gdshader", ".import", ".json", ".map", ".png",
    ".svg", ".tres", ".tscn", ".ttf", ".txt", ".uid",
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def stage(tree, project, mode):
    tree, project = tree.resolve(strict=True), project.resolve()
    require(project != tree and tree not in project.parents, "Stage into external scratch space")
    project.mkdir(parents=True)

    def copy(relative):
        source, target = tree / relative, project / relative
        require(source.resolve(strict=True) == source and source.is_file(), f"Expected a regular project file: {source}")
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        return target

    directories = ["assets", "data", "scenes", "src"]
    if mode == "tests":
        directories += ["test", "addons"]
    paths = subprocess.check_output(["git", "-C", str(tree), "ls-files", "-z", "--", *directories])
    for entry in filter(None, paths.split(b"\0")):
        path = Path(os.fsdecode(entry))
        if path.suffix not in PROJECT_SUFFIXES:
            continue
        if any(part.lower().startswith((".", "credentials", "id_rsa")) for part in path.parts):
            continue
        if mode == "fallback" and path == Path("data/tilesets/floor1.json"):
            continue
        copy(path)

    if (tree / "assets/tiles/routes.png").is_file():
        copy("assets/tiles/routes.png")
    copy("project.godot")
    copy("tools/godot").chmod(0o700)
    pin = copy("tools/godot-version.txt").read_text()
    version = re.search(r"^GODOT_VERSION=([0-9]+\.[0-9]+(?:\.[0-9]+)?-stable)$", pin, re.M)
    require(version is not None, "Invalid pinned Godot version")
    copy(f".tools/godot/Godot_v{version[1]}_linux.x86_64").chmod(0o700)
    if mode == "tests":
        copy(".gutconfig.json")
        copy("tools/test.sh").chmod(0o700)


def read_run(output, revision, suite):
    prefix = output / f"{revision}-{suite}"
    log = ANSI_SGR.sub("", prefix.with_suffix(".log").read_text())
    summary = SUMMARY.search(log)
    require(summary and not LOAD_ERROR.search(log), f"{prefix.name} did not complete the requested tests")
    xml = ET.parse(prefix.with_suffix(".xml"))
    require(not xml.findall(".//skipped") and not xml.findall(".//error"), f"{prefix.name} contains skipped or errored cases")
    cases = xml.findall(".//testcase")
    require(cases, f"{prefix.name} ran no tests")
    identities = Counter((case.attrib["classname"], case.attrib["name"]) for case in cases)
    failures = Counter(
        (case.attrib["classname"], case.attrib["name"], failure.text)
        for case in cases for failure in case.findall("failure")
    )
    passed = sum(case.get("status") == "pass" for case in cases)
    require(passed + sum(failures.values()) == len(cases), f"{prefix.name} has unreported cases")
    status = int(prefix.with_suffix(".status").read_text())
    require(status == int(bool(failures)), f"{prefix.name} exited {status} with {sum(failures.values())} failures")
    diagnostics = Counter(line.strip() for line in log.splitlines() if DIAGNOSTICS.match(line.strip()))
    warnings = Counter({line: count for line, count in diagnostics.items() if line.startswith("WARNING:")})
    pre_summary = [line.strip() for line in log[:summary.start()].splitlines()]
    markers = Counter(line for line in pre_summary if MARKERS.search(line))
    inclusive = sum(bool(MARKERS.search(line) or line.startswith("WARNING:")) for line in pre_summary)
    assertions = Counter(line.strip() for line in log.splitlines() if line.strip().startswith("[Failed]"))
    print(f"{prefix.name}: {passed}/{len(cases)} passed, {sum(markers.values())} pre-summary markers, "
          f"{inclusive} including warnings, {sum(warnings.values())} full-log warnings")
    if revision == "before" and suite == "full":
        require((passed, len(cases), sum(failures.values()), sum(markers.values())) == (1187, 1211, 24, 853),
                "Full baseline does not match the d33c602 reference")
    return identities, failures, diagnostics, markers, assertions


def main(output):
    for suite in SUITES:
        before, after = (read_run(output, revision, suite) for revision in ("before", "after"))
        expected = Counter(test for test in ADDED if suite == "full" or f"test_{suite}.gd" in test[0])
        require(after[0] == before[0] + expected, f"{suite} has missing or unexpected tests")
        for label, baseline, candidate in zip(
            ("failure identities", "diagnostics", "pre-summary markers", "assertion failures"),
            before[1:], after[1:],
        ):
            require(baseline == candidate,
                    f"{suite} {label} changed. Added {candidate - baseline}. Removed {baseline - candidate}.")
    print("Existing tests and diagnostics match the baseline. All four new tests passed.")


if __name__ == "__main__":
    if len(sys.argv) == 5 and sys.argv[1] == "stage" and sys.argv[4] in {"configured", "fallback", "tests"}:
        stage(Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4])
    elif len(sys.argv) == 2:
        main(Path(sys.argv[1]))
    else:
        raise SystemExit("Use verify_jgt7.py EVIDENCE or verify_jgt7.py stage CHECKOUT PROJECT MODE")
