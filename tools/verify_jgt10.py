from collections import Counter
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

from verify_jgt7 import ANSI_SGR, DIAGNOSTICS, MARKERS, SUMMARY, read_run, require, stage

SUITES = ("player_design_candidate", "player_outfit", "character_appearance", "game_glue", "full")
ADDED = {
    "player_design_candidate": (
        "test_candidate_rejects_malformed_manifests",
        "test_candidate_rejects_missing_or_partial_layers",
        "test_candidate_applies_only_complete_clothing_and_equipment_slots",
        "test_candidate_uses_reaction_and_death_layers_and_deduplicates_world_scale_slashes",
    ),
    "player_outfit": ("test_flagged_outfit_swaps_keep_pose_and_in_flight_strike",),
    "character_appearance": ("test_invalid_configured_candidate_uses_complete_legacy_appearance",),
    "game_glue": ("test_flagged_startup_loads_saved_outfit_then_commits_default",),
}
FALLBACK_WARNING = "WARNING: MainView: 128px character candidate incomplete; using legacy player appearance"
APPEARANCE_TEST = ("test/unit/test_character_appearance.gd", ADDED["character_appearance"][0])
CANDIDATE_SCRIPT = "test/unit/test_player_design_candidate.gd"
RAW_ART_TEST = (CANDIDATE_SCRIPT, "test_staged_layers_reproduce_each_candidate_frame")
PADDING_TEST = (CANDIDATE_SCRIPT, "test_candidate_composites_have_hard_alpha_and_ground_padding")
SCRIPT_HEADING = re.compile(r"res://(.+\.gd(?:\.\w+)?)")
TEST_HEADING = re.compile(r"([*-]) (test_\w+)(?:<parameterized>)?")
ENGINE_MARKER = re.compile(r"\[\d+\]\s+<engine-\d+>(.+)")
LEGACY_WARNING = "Loaded resource as image file"
SCENARIOS = ("normal", "flagged", "missing", "legacy-outfit", "unsupported", "swaps")
TRACE_KEYS = ("phase", "image", "tick", "zone", "player", "screen", "camera", "zoom", "pose", "swing", "strikes")
ROWS = {"down": 0, "up": 1, "right": 2, "left": 3}


def scoped_logs(output, revision, suite):
    log = ANSI_SGR.sub("", (output / f"{revision}-{suite}.log").read_text())
    summary = SUMMARY.search(log)
    return (
        log,
        test_sections(log[:summary.start()], "*"),
        test_sections(log[summary.end():], "-"),
    )


def test_sections(log, bullet):
    sections = {}
    script = None
    test = None
    for line in map(str.strip, log.splitlines()):
        script_heading = SCRIPT_HEADING.fullmatch(line)
        test_heading = TEST_HEADING.fullmatch(line)
        if script_heading:
            script = script_heading[1]
            test = None
        elif test_heading and test_heading[1] == bullet:
            test = test_heading[2]
        elif script and test and line:
            sections.setdefault((script, test), []).append(line)
    return sections


def engine_messages(lines):
    messages = Counter()
    for line in lines:
        match = ENGINE_MARKER.fullmatch(line.strip())
        if match:
            messages[match[1].strip()] += 1
    return messages


def assert_markers(lines):
    return Counter(line for line in lines if line.startswith("[Failed]"))


def resolution_deltas(failures, run_sections, summary_sections):
    removed_failures = Counter()
    removed_diagnostics = Counter()
    removed_markers = Counter()
    removed_assertions = Counter()
    for identity in (RAW_ART_TEST, PADDING_TEST):
        report = Counter({key: count for key, count in failures.items() if key[:2] == identity})
        require(sum(report.values()) == 1, f"Missing baseline failure for {identity}")
        message = next(iter(report))[2]
        run = run_sections.get(identity, [])
        summary = summary_sections.get(identity, [])
        diagnostics = Counter(line for line in run if DIAGNOSTICS.match(line))
        markers = Counter(line for line in run if MARKERS.search(line))
        run_asserts = assert_markers(run)
        summary_asserts = assert_markers(summary)
        if identity == RAW_ART_TEST:
            warnings = Counter()
            for line, count in diagnostics.items():
                require(line.startswith(f"WARNING: {LEGACY_WARNING}")
                        and "res://assets/characters/player_design/staged_" in line, line)
                warnings[line.removeprefix("WARNING: ")] += count
            require(sum(warnings.values()) == 632, "Expected 632 legacy PNG warnings")
            require(message.startswith("Unexpected Errors:\n")
                    and engine_messages(message.splitlines()) == warnings,
                    "Legacy source-art JUnit failure contains different diagnostics")
            require(engine_messages(run) == engine_messages(summary) == warnings,
                    "Legacy source-art engine markers differ from the PNG warnings")
            expected_asserts = Counter({"[Failed]:  Unexpected Errors:": 1})
            require(run_asserts == summary_asserts == expected_asserts and sum(markers.values()) == 633,
                    "Legacy source-art failure includes assertions beyond its PNG warnings")
        else:
            expected_asserts = Counter({"[Failed]": 23})
            require(message.strip() == "at line 42" and not diagnostics
                    and markers == run_asserts == expected_asserts
                    and summary_asserts == Counter({"[Failed]:": 23})
                    and run.count("at line 42") == summary.count("at line 42") == 23,
                    "Baseline ground padding failure differs from 23 assertions at line 42")
        removed_failures.update(report)
        removed_diagnostics.update(diagnostics)
        removed_markers.update(markers)
        removed_assertions.update(run_asserts + summary_asserts)
    return removed_failures, removed_diagnostics, removed_markers, removed_assertions


def compare_tests(output):
    for suite in SUITES:
        baseline, candidate = (read_run(output, revision, suite) for revision in ("baseline", "candidate"))
        tests, failures, diagnostics, markers, assertions = baseline
        if suite == "full":
            require((sum(tests.values()), sum(failures.values()), sum(markers.values())) == (1219, 24, 853),
                    "Expected the integrated post-JGT-9 baseline of 1195/1219")
        expected = set(ADDED[suite]) if suite != "full" else {name for names in ADDED.values() for name in names}
        added = candidate[0] - tests
        require(not (tests - candidate[0]) and sum(added.values()) == len(expected)
                and {name for _, name in added} == expected, f"{suite} test identity drift: {added}")
        expected_reports = (failures.copy(), diagnostics.copy(), markers.copy(), assertions.copy())
        if suite in ("player_design_candidate", "full"):
            log, run_sections, summary_sections = scoped_logs(output, "baseline", suite)
            if suite == "player_design_candidate":
                require((sum(tests.values()), sum(failures.values()), sum(markers.values())) == (8, 2, 656)
                        and sum(count for line, count in diagnostics.items() if line.startswith("WARNING:")) == 632
                        and re.search(r"^Asserts\s+1559/1583\s*$", log, re.M),
                        "Focused baseline differs from the verified 6/8 run")
            removed = resolution_deltas(failures, run_sections, summary_sections)
            for expected_report, removed_report in zip(expected_reports, removed):
                require(not (removed_report - expected_report), f"{suite} is missing identified baseline entries")
                expected_report -= removed_report
            for identity in (RAW_ART_TEST, PADDING_TEST):
                require(candidate[0][identity] == 1 and not any(key[:2] == identity for key in candidate[1]),
                        f"{identity} did not run and pass")
        if suite in ("character_appearance", "full"):
            _, run_sections, _ = scoped_logs(output, "candidate", suite)
            actual = Counter(line for line in run_sections.get(APPEARANCE_TEST, []) if DIAGNOSTICS.match(line))
            require(actual == Counter({FALLBACK_WARNING: 1}), f"{suite} fallback diagnostic drift: {actual}")
            expected_reports[1][FALLBACK_WARNING] += 1
        for label, before, after in zip(
            ("failure reports", "diagnostics", "markers", "assertions"),
            expected_reports,
            candidate[1:],
        ):
            require(before == after,
                    f"{suite} {label} drift. Added {after - before}. Removed {before - after}.")
    print("Two verified player-design failures resolved. All other baseline identities and all seven additions checked.")


def load_trace(directory):
    trace = json.loads((directory / "trace.json").read_text())
    require(trace and trace[0]["phase"] == "town" and trace[0]["tick"] == 0, directory)
    require(trace[-1]["zone"] == "orrin_workshop" and trace[-1]["strikes"] == 2, directory)
    require(all(frame["zoom"] == 1 for frame in trace), directory)
    require({"walk", "attack", "recovery"} <= {frame["pose"][0] for frame in trace}, directory)
    require({p.name for p in directory.glob("*.png")} == {frame["image"] for frame in trace if frame["image"]}, directory)
    return trace


def simulation(trace):
    return [[frame[key] for key in TRACE_KEYS] for frame in trace]


def compare_images(left, right, trace, identical):
    from PIL import Image, ImageChops

    changed_phases = set()
    for frame in trace:
        if not frame["image"]:
            continue
        name = frame["image"]
        with Image.open(left / name) as a, Image.open(right / name) as b:
            require(a.size == b.size == (1280, 720), name)
            if ImageChops.difference(a.convert("RGB"), b.convert("RGB")).getbbox():
                require(not identical, f"{left.name} and {right.name} differ at {name}")
                changed_phases.add(frame["phase"])
    if not identical:
        require({"town", "combat", "travel", "indoors"} <= changed_phases,
                f"Expected to see the new art throughout {right.name}: {changed_phases}")


def compare_captures(output):
    trace = {f"{revision}-{mode}": load_trace(output / f"{revision}-{mode}")
             for revision in ("baseline", "candidate") for mode in SCENARIOS}
    trace["candidate-no-obsolete"] = load_trace(output / "candidate-no-obsolete")
    reference = simulation(trace["baseline-normal"])
    for name, frames in trace.items():
        require(simulation(frames) == reference, f"{name} changed the simulation, camera or phase trace")
    for mode in ("normal", "missing", "legacy-outfit", "unsupported"):
        require(all(f["source"] == "player_design" for f in trace[f"candidate-{mode}"]), mode)
    for mode in ("flagged", "no-obsolete"):
        frames = trace[f"candidate-{mode}"]
        require(all(f["source"] == "player_design_128" for f in frames), mode)
        slashes = [(frame, e) for frame in frames for e in frame["effects"]]
        require({frame["strikes"] for frame, _ in slashes} == {1, 2}, mode)
        for frame, effect in slashes:
            require(effect == {"origin": [-40, -75], "scale": [0.625, 0.625],
                               "cell_y": ROWS[frame["pose"][1]] * 128}, (mode, frame))
    for frame in trace["candidate-swaps"]:
        source = "player_design_128" if frame["outfit"] == "default" else "player_design"
        require(frame["source"] == source, frame)
    require({frame["outfit"] for frame in trace["candidate-swaps"]} == {"default", "wayfarer"}, "Live outfits")
    for left, right in (
        ("baseline-normal", "candidate-normal"),
        ("candidate-normal", "candidate-missing"),
        ("baseline-legacy-outfit", "candidate-legacy-outfit"),
        ("candidate-legacy-outfit", "candidate-unsupported"),
        ("candidate-flagged", "candidate-no-obsolete"),
    ):
        compare_images(output / left, output / right, trace[right], identical=True)
    compare_images(output / "baseline-flagged", output / "candidate-flagged", trace["candidate-flagged"], identical=False)
    print("Native frames, fallback equivalence, live swaps, matched traces, travel and slash registration verified.")


def stage_jgt10(tree, project):
    tree = tree.resolve(strict=True)
    project = project.resolve()
    image_dirs = (
        "docs/img/jgt-167/standing",
        "docs/img/jgt-168/idle",
        "docs/img/jgt-169/recovery",
        "docs/img/jgt-169/attack",
        "docs/img/jgt-169/death",
    )
    images = tuple(f"{directory}/{direction}.png" for directory in image_dirs
                   for direction in ("north", "south", "east", "west"))
    required = ("tools/gen_floor1_layout.py", "docs/img/jgt-175/runtime-data.js", *images)
    sidecars = tuple(f"{image}.import" for image in images)
    requested = (*required, *sidecars)
    entries = subprocess.check_output(
        ["git", "-C", str(tree), "ls-files", "--stage", "-z", "--", *requested],
        text=True,
    )
    tracked = {}
    for entry in filter(None, entries.split("\0")):
        attributes, relative = entry.split("\t", 1)
        if relative not in requested:
            continue
        mode, _, index_stage = attributes.split()
        require(mode in ("100644", "100755") and index_stage == "0",
                f"Expected a regular tracked fixture: {relative}")
        tracked[relative] = tree / relative
    for relative in required:
        require(relative in tracked, f"Missing mandatory tracked fixture: {relative}")
    for source in tracked.values():
        require(source.is_file() and source.resolve() == source,
                f"Expected a regular fixture in the checkout: {source}")

    stage(tree, project, "tests")
    for relative, source in tracked.items():
        target = project / relative
        require(target.resolve() == target and not target.exists(),
                f"Expected a fresh fixture path in scratch: {target}")
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)


if __name__ == "__main__":
    action, *args = sys.argv[1:]
    if action == "stage":
        tree, project = map(Path, args)
        stage_jgt10(tree, project)
    elif action == "tests":
        compare_tests(Path(args[0]))
    elif action == "captures":
        compare_captures(Path(args[0]))
    else:
        raise SystemExit("Use verify_jgt10.py stage CHECKOUT PROJECT, tests EVIDENCE or captures EVIDENCE")
