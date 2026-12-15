import argparse
from collections import Counter
import json
from pathlib import Path
import re
import shutil
import xml.etree.ElementTree as ET


VIEWPORT = (1280, 720)
DIRECTIONS = {"south": "down", "north": "up", "east": "right", "west": "left"}
STILLS = {
    "action": {
        "anticipation": 1, "contact": 6, "follow-through": 12, "recovery": 15,
        "last-recovery": 20, "idle": 21, "hurt": 22, "skill": 27, "settled": 31,
    },
    "swing_death": {"last-swing": 6, "death-from-swing": 7, "held-from-swing": 12},
    "walk_death": {"last-walk": 3, "death-from-walk": 4, "held-from-walk": 10},
}
COUNTS = {"action": 36, "swing_death": 13, "walk_death": 11}
NEW_TESTS = {
    "test_basic_attack.gd": (
        "test_jgt5_contact_and_recovery_follow_committed_swing",
    ),
    "test_character_animation.gd": (
        "test_jgt5_reaction_priority_and_expiration",
        "test_jgt5_death_holds_facing_after_walk_and_strike",
    ),
    "test_player_action_assets.gd": (
        "test_jgt5_directional_action_grips_and_padding",
        "test_jgt5_last_recovery_matches_every_idle_layer",
        "test_jgt5_held_death_has_grounded_boot_and_attached_sword",
        "test_jgt5_held_death_keeps_blade_visible_after_occlusion",
    ),
}
DIAGNOSTICS = re.compile(r"^(?:SCRIPT ERROR|SHADER ERROR|ERROR|WARNING):")
RUN_MARKERS = re.compile(r"\[Failed\]|SCRIPT ERROR:|<engine-")
RUN_SUMMARY = re.compile(r"^[ \t]*= Run Summary[ \t]*$", re.M)
FAILED_ASSERTIONS = re.compile(r"^\[Failed\]")
LOAD_ERRORS = re.compile(r"Parse Error|Failed to (?:load|compile) script|Nothing was run")


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def compare_gut(output):
    additions = Counter(
        (f"test/unit/{suite}", test) for suite, tests in NEW_TESTS.items() for test in tests
    )
    identities = {}
    failures = {}
    passing = {}
    diagnostics = {}
    for name, expected in (("before", 1203), ("after", 1203 + sum(additions.values()))):
        report = ET.parse(output / f"{name}.xml")
        cases = report.findall(".//testcase")
        check(len(cases) == expected, f"{name} has {len(cases)} cases, expected {expected}")
        check(not report.findall(".//skipped"), f"{name} skipped tests")
        check(not report.findall(".//error"), f"{name} reported JUnit errors")
        identities[name] = Counter(test_identity(case) for case in cases)
        passing[name] = Counter(test_identity(case) for case in cases if case.get("status") == "pass")
        passed = sum(passing[name].values())
        check(passed == expected - 24, f"{name} did not report {expected - 24} passing tests")
        failures[name] = Counter(
            (*test_identity(case), failure.text)
            for case in cases for failure in case.findall("failure")
        )
        check(sum(failures[name].values()) == 24, f"{name} expected 24 failures: {failures[name]}")
        log = (output / f"{name}.log").read_text()
        check(not LOAD_ERRORS.search(log), f"{name} logged a load error or ran no tests")
        diagnostics[name] = gut_diagnostics(log, name)
        print(f"{name}: {passed}/{expected} passed")
        for kind, lines in diagnostics[name].items():
            print(f"{name}: {sum(lines.values())} {kind}")
    missing = identities["before"] - identities["after"]
    check(not missing, f"Existing test identities are missing: {missing}")
    added = identities["after"] - identities["before"]
    check(added == additions, f"Unexpected test additions: {added - additions}, missing: {additions - added}")
    check(not additions - passing["after"], f"Additions did not pass: {additions - passing['after']}")
    check(failures["after"] == failures["before"],
          f"Failure identities changed: {failures['after'] - failures['before']}, "
          f"removed: {failures['before'] - failures['after']}")
    differences = []
    for kind, before in diagnostics["before"].items():
        after = diagnostics["after"][kind]
        if after != before:
            differences.append(f"{kind} changed: added {after - before}, removed {before - after}")
    check(not differences, "\n".join(differences))
    for script, test, _ in sorted(failures["after"]):
        print(script, test)


def test_identity(case):
    return case.attrib["classname"], case.attrib["name"]


def gut_diagnostics(log, name):
    summary = RUN_SUMMARY.search(log)
    check(summary and re.search(r"^\s*---- 24 failing tests ----\s*$", log[summary.end():], re.M),
          f"{name} is missing a complete GUT run summary")
    lines = [line.strip() for line in log.splitlines()]
    warnings = Counter(line for line in lines if line.startswith("WARNING:"))
    diagnostics = Counter(line for line in lines if DIAGNOSTICS.match(line))
    markers = Counter(
        line.strip() for line in log[:summary.start()].splitlines() if RUN_MARKERS.search(line)
    )
    return {
        "pre-summary markers": markers,
        "full-log engine errors": diagnostics - warnings,
        "full-log warnings": warnings,
        "GUT failure messages": Counter(line for line in lines if FAILED_ASSERTIONS.match(line)),
    }


def source_files(root):
    check(root.is_dir(), f"Missing source directory: {root}")
    return {path.relative_to(root) for path in root.rglob("*") if path.is_file() and path.suffix != ".import"}


def compare_sources(generated):
    committed = Path(__file__).resolve().parents[1] / "assets/characters/player_design"
    for group in ("staged_action/jgt5", "staged_death/jgt5"):
        source_root = committed / group
        generated_root = generated / group
        source_paths = source_files(source_root)
        generated_paths = source_files(generated_root)
        missing = sorted(str(path) for path in source_paths - generated_paths)
        extra = sorted(str(path) for path in generated_paths - source_paths)
        changed = sorted(
            str(path) for path in source_paths & generated_paths
            if (source_root / path).read_bytes() != (generated_root / path).read_bytes()
        )
        check(not (missing or extra or changed),
              f"{group}: missing {missing}, extra {extra}, changed {changed}")
        print(f"{group}: {len(source_paths)} identical source files")


def expected_pose(scenario, tick):
    if scenario == "walk_death":
        if tick >= 4:
            return "death"
        if tick > 0:
            return "walk"
        return "idle"
    if scenario == "swing_death" and tick >= 7:
        return "death"
    if 1 <= tick <= 14:
        return "attack"
    if 15 <= tick <= 20:
        return "recovery"
    if 22 <= tick <= 25:
        return "hurt"
    if 27 <= tick <= 30:
        return "skill"
    return "idle"


def verify_trace(direction, scenario, trace, camera):
    check(len(trace) == COUNTS[scenario], f"Incomplete {direction}/{scenario} trace")
    event_types = Counter()
    pose_frames = {"attack": set(), "recovery": set()}
    for tick, frame in enumerate(trace):
        label = f"{direction}/{scenario} tick {tick}"
        action = expected_pose(scenario, tick)
        check(frame["tick"] == tick and frame["direction"] == direction and frame["terrain"] == "path", label)
        check(frame["action"] == action and frame["dead"] == (action == "death"), label)
        expected_current = {"skill": "idle", "hurt": "recovery"}.get(action, action)
        check(frame["current_action"] == expected_current and frame["cue"] == (action == "skill"), label)
        slash = scenario != "walk_death" and 6 <= tick <= 8 and action != "death"
        check(frame["slash"] == frame["staged_slash"] == slash, label)
        phase = {"attack": "attacking", "recovery": "recovering"}.get(action, "")
        check(frame["phase"] == phase, label)
        if action in pose_frames:
            pose_frames[action].add(frame["staged_frame"])
            check(frame["staged_frame"] == frame["current_frame"], label)
        if action == "death":
            first = trace[4 if scenario == "walk_death" else 7]
            check(frame["staged_frame"] == frame["current_frame"] == 0, label)
            check(frame["grip"] == first["grip"] and frame["player_world"] == first["player_world"], label)
        for screen, world, center, dimension in zip(frame["player_screen"], frame["player_world"], camera, VIEWPORT):
            check(abs(screen - (world - center + dimension / 2)) < 0.05, f"{label}: camera moved")
        for event in frame["events"]:
            check(event["tick"] == tick and not event["type"].endswith("_failed"), label)
            name = event["type"]
            event_types[name] += 1
            if name in ("swing_start", "swing_strike"):
                check(event["facing"] == DIRECTIONS[direction] and event["swing_id"] == 1, label)
                check(tick == (1 if name == "swing_start" else 6), label)
            if name == "swing_strike":
                check(event["hit"] and frame["current_frame"] == 2, label)
            if name == "skill_cast":
                check(event["skill"] == "mending_gale" and tick == 27, label)
            if name == "death":
                check(action == "death" and tick == (4 if scenario == "walk_death" else 7), label)
    for name, expected in (
        ("swing_start", scenario != "walk_death"), ("swing_strike", scenario != "walk_death"),
        ("skill_cast", scenario == "action"), ("death", scenario != "action"),
    ):
        check(event_types[name] == int(expected), f"{direction}/{scenario} has wrong {name} count")
    if scenario == "action":
        check(pose_frames == {"attack": set(range(6)), "recovery": set(range(3))},
              f"{direction} action does not show every frame")
        check(trace[20]["grip"] == trace[21]["grip"], f"{direction} recovery misses the idle grip")
    if scenario == "walk_death":
        check(trace[3]["player_world"] != trace[0]["player_world"], f"{direction} did not walk")


def pair_route(output, direction, scenario, trace):
    from PIL import Image, ImageChops

    folders = [output / mode / direction / scenario for mode in ("current", "staged")]
    filenames = {f"{tick:03d}.png" for tick in range(len(trace))}
    for folder in folders:
        check({path.name for path in folder.glob("*.png")} == filenames, f"Incomplete frames in {folder}")
    pair_folder = output / "ab" / direction / scenario
    still_folder = output / "stills" / direction
    pair_folder.mkdir(parents=True, exist_ok=True)
    still_folder.mkdir(parents=True, exist_ok=True)
    for sample in trace:
        filename = f"{sample['tick']:03d}.png"
        with Image.open(folders[0] / filename) as current, Image.open(folders[1] / filename) as staged:
            check(current.size == staged.size == VIEWPORT, f"Wrong frame size at {direction}/{scenario}/{filename}")
            current = current.convert("RGB")
            staged = staged.convert("RGB")
        x, y = sample["player_screen"]
        bounds = ImageChops.difference(current, staged).getbbox()
        check(bounds and x - 72 <= bounds[0] < bounds[2] <= x + 72
              and y - 90 <= bounds[1] < bounds[3] <= y + 30, f"Framing changed at {direction}/{scenario}/{filename}")
        pair = Image.new("RGB", (2 * VIEWPORT[0], VIEWPORT[1]))
        pair.paste(current, (0, 0))
        pair.paste(staged, (VIEWPORT[0], 0))
        pair.save(pair_folder / filename)
    for name, tick in STILLS[scenario].items():
        shutil.copyfile(pair_folder / f"{tick:03d}.png", still_folder / f"{name}.png")


def compare_captures(output):
    manifest = json.loads((output / "manifest.json").read_text())
    check(tuple(manifest["viewport"]) == VIEWPORT and manifest["zoom"] == 1.0, "Wrong viewport or zoom")
    check(manifest["tick_hz"] == 30 and manifest["tile_px"] == 32, "Unexpected capture sampling")
    check(manifest["chunk"] == "floor1_x6_y2", "Wrong field chunk")
    routes = manifest["routes"]
    check(set(routes) == set(DIRECTIONS), "Incomplete facings")
    for direction, scenarios in routes.items():
        check(set(scenarios) == set(COUNTS), f"Incomplete scenarios for {direction}")
        for scenario, trace in scenarios.items():
            verify_trace(direction, scenario, trace, manifest["camera"])
            pair_route(output, direction, scenario, trace)
    print("240 matched native frame pairs and 60 named still pairs")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=("gut", "captures", "sources"))
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.mode == "gut":
        compare_gut(args.output)
    elif args.mode == "sources":
        compare_sources(args.output)
    else:
        compare_captures(args.output)


if __name__ == "__main__":
    main()
