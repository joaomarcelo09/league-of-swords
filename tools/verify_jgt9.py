import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET


SUITES = ("enemy_sprite", "enemy_appearances", "entity_draw_order", "character_animation")
ADDITIONS = {
    "enemy_sprite": ("test_cinder_bat_preserves_ground_anchor_and_hp_bar_clearance",),
    "enemy_appearances": (
        "test_cinder_bat_sheet_has_complete_directional_poses",
        "test_cinder_bat_hover_and_flight_have_distinct_wing_spans",
    ),
    "character_animation": ("test_cinder_bat_preserves_pose_rates_and_windup_duration",),
}
ENEMIES = ("ash_stalker", "bog_slime", "cinder_bat")


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def generated_sheets(source, stage):
    for relative in (
        "tools/gen_enemy_sprites.py", "tools/gen_placeholder_sprites.py", "data/sprites/layout.json",
        *(f"data/sprites/layout_{enemy}.json" for enemy in ENEMIES),
    ):
        target = stage / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source / relative, target)
    outputs = {enemy: Path("assets/characters") / enemy / "body.png" for enemy in ENEMIES}
    for relative in outputs.values():
        (stage / relative).parent.mkdir(parents=True)
    hashes = []
    for _ in range(2):
        subprocess.run(["python3", "-B", "tools/gen_enemy_sprites.py"], cwd=stage, check=True)
        hashes.append({enemy: sha256((stage / relative).read_bytes()).hexdigest()
                       for enemy, relative in outputs.items()})
    check(hashes[0] == hashes[1], f"Enemy generation is nondeterministic for {source}")
    return hashes[0]


def verify_sprites(before, after):
    from gen_enemy_sprites import BoundedPoseCanvas

    with tempfile.TemporaryDirectory(prefix="jgt9-sprites-") as temp:
        old = generated_sheets(before, Path(temp) / "before")
        new = generated_sheets(after, Path(temp) / "after")
    for enemy in ENEMIES:
        relative = Path("assets/characters") / enemy / "body.png"
        old_asset = sha256((before / relative).read_bytes()).hexdigest()
        new_asset = sha256((after / relative).read_bytes()).hexdigest()
        if enemy == "cinder_bat":
            check(new[enemy] == new_asset and new_asset != old_asset, "Bat PNG differs from generation")
        else:
            check(old[enemy] == new[enemy] and old_asset == new_asset, f"Unrelated {enemy} output changed")
        print(f"{enemy} generated SHA-256 {new[enemy]}")

    layout = json.loads((after / "data/sprites/layout_cinder_bat.json").read_text())
    frame_w, frame_h = layout["frame_size"]
    for anim, frame in (("hurt", 3), ("hurt", 4), ("death", 5)):
        row = layout["animations"][anim]["rows"]["right"]
        for x, y in ((-1, 7), (frame_w, 7), (64, -1), (64, frame_h)):
            def out_of_bounds(canvas, fx, fy, _anim, _direction, _frame):
                canvas.set_pixel(fx + x, fy + y, 255, 0, 0, 255)

            canvas = BoundedPoseCanvas(9 * frame_w, 20 * frame_h, frame_w, frame_h, out_of_bounds)
            try:
                canvas.draw_pose(frame * frame_w, row * frame_h, anim, "right", frame)
            except ValueError as error:
                message = str(error)
                check(f"{anim} right frame {frame}" in message and f"({x}, {y})" in message, message)
                check(not any(canvas.data), f"Out-of-cell write reached sheet for {message}")
            else:
                raise SystemExit(f"Accepted out-of-cell write for {anim} frame {frame} at ({x}, {y})")
    print("Rejected 12 opaque out-of-cell writes before touching adjacent cells or clipping")


def read_gut(prefix):
    report = ET.parse(prefix.with_suffix(".xml"))
    cases = report.findall(".//testcase")
    check(cases and not report.findall(".//skipped") and not report.findall(".//error"),
          f"{prefix} has missing, skipped or errored cases")
    by_name = {}
    failures = Counter()
    for case in cases:
        identity = (case.attrib["classname"], case.attrib["name"])
        check(identity not in by_name, f"{prefix} repeated {identity}")
        status = case.attrib["status"]
        failed = case.findall("failure")
        check((status == "pass" and not failed) or (status == "fail" and failed),
              f"{prefix} has unexpected status {status} for {identity}")
        by_name[identity] = (status, int(case.attrib["assertions"]))
        failures.update((*identity, failure.text) for failure in failed)

    status = int(prefix.with_suffix(".exit").read_text())
    check(status == int(bool(failures)), f"{prefix} exited {status}, failures reported: {len(failures)}")
    log = prefix.with_suffix(".log").read_text()
    summary = re.search(r"^[ \t]*= Run Summary[ \t]*$", log, re.M)
    check(summary and not re.search(r"Parse Error|Failed to (?:load|compile) script|Nothing was run", log),
          f"{prefix} has an incomplete run or load errors")
    diagnostics = {
        "engine diagnostics": Counter(line.strip() for line in log.splitlines()
                                      if re.match(r"^\s*(?:SCRIPT ERROR|SHADER ERROR|ERROR|WARNING):", line)),
        "pre-summary markers": Counter(line.strip() for line in log[:summary.start()].splitlines()
                                       if re.search(r"\[Failed\]|SCRIPT ERROR:|<engine-", line)),
    }
    print(f"{prefix.name}: {len(cases) - sum(failures.values())}/{len(cases)} passed, exit {status}")
    for kind, lines in diagnostics.items():
        print(f"{prefix.name}: {sum(lines.values())} {kind}")
    return by_name, failures, diagnostics


def compare_gut(output):
    for suite in (*SUITES, "full"):
        before, old_failures, old_diagnostics = read_gut(output / f"before-{suite}")
        after, failures, diagnostics = read_gut(output / f"after-{suite}")
        selected = ADDITIONS if suite == "full" else {suite: ADDITIONS.get(suite, ())}
        additions = {(f"test/unit/test_{name}.gd", test) for name, tests in selected.items() for test in tests}
        check(after.keys() - before.keys() == additions and not before.keys() - after.keys(),
              f"{suite} has unexpected additions or removed cases")
        for identity, result in before.items():
            check(after[identity] == result, f"{suite} changed existing result or assertions for {identity}")
        for identity in additions:
            status, count = after[identity]
            check(status == "pass" and count > 0, f"{suite} did not exercise {identity}")
        check(failures == old_failures,
              f"{suite} failure identities changed. Added {failures - old_failures}; removed {old_failures - failures}")
        for kind, prior in old_diagnostics.items():
            current = diagnostics[kind]
            check(current == prior, f"{suite} {kind} changed. Added {current - prior}; removed {prior - current}")
        for script, test, _ in sorted(failures):
            print(f"{script} {test}")


def main():
    parser = argparse.ArgumentParser()
    modes = parser.add_subparsers(dest="mode", required=True)
    sprites = modes.add_parser("sprites")
    sprites.add_argument("before", type=Path)
    sprites.add_argument("after", type=Path)
    gut = modes.add_parser("gut")
    gut.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.mode == "sprites":
        verify_sprites(args.before, args.after)
    else:
        compare_gut(args.output)


if __name__ == "__main__":
    main()
