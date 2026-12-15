import argparse
from collections import Counter
from hashlib import sha256
from itertools import combinations
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET

from PIL import Image, ImageChops

from verify_jgt9 import check, read_gut
from verify_jgt10 import stage_jgt10
from verify_jgt13 import LOAD_ERROR, XVFB_VSYNC_WARNING, record_hashes, rgba_image, run


ROOT = Path(__file__).resolve().parent
BASE = "6399c73f885142b42a2d44c90f0e7926ac699f7a"
ART = Path("assets/characters/placeholder")
LAYERS = ("body", "clothes", "armor", "hair", "weapon")
SHORT_BASELINE_LAYERS = ("body", "armor", "hair")
SUITES = ("character_appearance", "character_animation", "entity_views", "entity_draw_order",
          "player_outfit", "sprite_layout", "full")
ADDITIONS = {
    "character_appearance": (
        "test_legacy_row_fallback_keeps_authored_neighbors_for_every_layer",
        "test_legacy_player_uses_loaded_optional_layers_and_requires_body",
        "test_legacy_outfit_swap_keeps_walk_phase_and_retargets_active_flash",
    ),
    "character_animation": ("test_legacy_animated_fallback_advances_visible_layers_together",),
    "entity_views": (
        "test_enemy_marker_keeps_health_flash_and_ground_contact_without_appearance",
        "test_enemy_repeated_setup_replaces_visuals_and_retargets_flash",
    ),
    "entity_draw_order": ("test_emergency_player_and_enemy_keep_feet_order_and_distinct_markers",),
}
CAPTURE = "capture_jgt15.gd"
MODES = {
    "authored": ("normal", "character-128", "enemy-missing", "outfits"),
    "legacy": ("legacy",),
    "legacy-row": ("legacy-row",),
    "diamond": ("diamond", "diamond-no-appearance"),
}
SITES = ("town", "meadow")
SIZE = (1280, 720)
TICKS = range(43)
PNG_HEADER = b"\x89PNG\r\n\x1a\n"


def regular(tree, path):
    source = tree / path
    check(source.is_file() and source.resolve() == source, f"Expected regular source {source}")
    return source


def frame(image, column, row):
    return image.crop((column * 64, row * 64, (column + 1) * 64, (row + 1) * 64))


def used_cells(layout):
    cells = set()
    for animation in layout["animations"].values():
        cells.update((column, row) for row in animation["rows"].values()
                     for column in range(animation["frame_count"]))
    return cells


def asset_checks(trees, evidence):
    atlases = {}
    layouts = {}
    for revision, tree in trees.items():
        layouts[revision] = json.loads(regular(tree, Path("data/sprites/layout.json")).read_bytes())
        atlases[revision] = {}
        for layer in LAYERS:
            relative = ART / f"{layer}.png"
            lfs = subprocess.check_output(["git", "-C", tree, "check-attr", "filter", "--", relative], text=True)
            check(lfs.endswith(": filter: lfs\n"), f"Missing LFS filter on {relative}")
            atlases[revision][layer] = rgba_image(regular(tree, relative))
            height = 1344 if revision == "before" and layer in SHORT_BASELINE_LAYERS else 1600
            expected = (832, height)
            actual = atlases[revision][layer].size
            check(actual == expected, f"{revision} {relative} has size {actual}, expected {expected}")
    check(layouts["before"] == layouts["after"], "Legacy layout changed")
    layout = layouts["after"]
    for trial in (1, 2):
        target = evidence / f"generated-{trial}"
        run(["python3", "-B", str(regular(trees["after"], Path("tools/gen_placeholder_sprites.py"))), "--out", str(target)],
            evidence, evidence / f"generator-{trial}.log", 120)
        for layer in LAYERS:
            path = f"{layer}.png"
            check((target / path).read_bytes() == (trees["after"] / ART / path).read_bytes(),
                  f"Generation {trial} differs from tracked {path}")
        record_hashes(target, evidence / f"generated-{trial}.sha256")

    cells = used_cells(layout)
    after_tiles = {}
    examined = Counter()
    for revision, atlas in atlases.items():
        for layer, sheet in atlas.items():
            for row in range(25):
                for column in range(13):
                    tile = frame(sheet, column, row)
                    bounds = tile.getchannel("A").getbbox()
                    used = (column, row) in cells
                    examined[revision, bool(bounds)] += 1
                    if revision == "before":
                        continue
                    check(bool(bounds) == used, f"{layer} cell {(column, row)} has unexpected transparency")
                    if not used:
                        continue
                    x0, y0, x1, y1 = bounds
                    check(0 < x0 and x1 < 64 and 0 < y0 and y1 < 64,
                          f"{layer} cell {(column, row)} touches a cell edge")
                    check(ImageChops.difference(tile, frame(atlases["before"][layer], column, row)).convert("RGB").getbbox(),
                          f"{layer} cell {(column, row)} was not redrawn")
                    after_tiles[layer, column, row] = tile

    balance = json.loads(regular(trees["after"], Path("data/balance.json")).read_bytes())
    bar_bottom = layout["hp_bar_y_offset"] + balance["view"]["hp_bar_height"] + 1
    idle_rows = layout["animations"]["idle"]["rows"].values()
    frame_half_height = layout["frame_size"][1] / 2
    combinations_checked = 0
    for column, row in sorted(cells):
        body = after_tiles["body", column, row]
        alpha = body.getchannel("A")
        bounds = alpha.getbbox()
        check(bounds[3] == 62, f"Body lost ground contact at {(column, row)}")
        for layer in LAYERS[1:]:
            overlap = ImageChops.multiply(alpha, after_tiles[layer, column, row].getchannel("A"))
            check(overlap.getbbox(), f"{layer} is detached from the body at {(column, row)}")
        for count in range(len(LAYERS)):
            for outfit in combinations(LAYERS[1:], count):
                composed = body.copy()
                for layer in outfit:
                    composed.alpha_composite(after_tiles[layer, column, row])
                box = composed.getchannel("A").getbbox()
                check(0 < box[0] and 0 < box[1] and box[2] < 64 and 62 <= box[3] < 64,
                      f"Outfit {outfit} leaves its frame at {(column, row)}")
                if row in idle_rows:
                    art_top = (box[1] - frame_half_height + layout["sprite_offset"][1]) * layout["sprite_scale"]
                    check(art_top >= bar_bottom, f"Idle outfit {outfit} overlaps the HP bar at {(column, row)}")
                combinations_checked += 1

    lines = [f"{r}: {examined[r, False]} transparent, {examined[r, True]} occupied atlas cells"
             for r in trees]
    lines.append(f"{combinations_checked} layered frame combinations checked")
    (evidence / "assets.txt").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))


def stage_project(tree, project, evidence, name):
    stage_jgt10(tree, project)
    for path in (project / "assets").rglob("*.png"):
        with path.open("rb") as stream:
            check(stream.read(8) == PNG_HEADER, f"Hydrate LFS asset {path.relative_to(project)}")
    record_hashes(project, evidence / f"{name}-inputs.sha256")


def import_project(project, evidence, name):
    sidecars = {path: path.read_bytes() for path in (project / ART).glob("*.png.import")}
    check(len(sidecars) == len(LAYERS), "Missing pinned legacy sheet import metadata")
    run(["tools/godot", "--headless", "--audio-driver", "Dummy", "--import"],
        project, evidence / f"{name}-import.log", 600)
    for path, source in sidecars.items():
        check(path.read_bytes() == source, f"Pinned Godot changed {path.name}")


def read_exact_gut(prefix):
    cases, failures, diagnostics = read_gut(prefix)
    doc = ET.parse(prefix.with_suffix(".xml")).getroot()
    failed_cases = sum(status == "fail" for status, _ in cases.values())
    check(doc.tag == "testsuites" and int(doc.attrib["tests"]) == len(cases)
          and int(doc.attrib["failures"]) == failed_cases == sum(failures.values()),
          f"{prefix}: inconsistent XML totals")
    suite_failures = Counter()
    suite_cases = 0
    for suite in doc.findall("./testsuite"):
        name = suite.attrib["name"]
        tests = suite.findall("./testcase")
        failed = [test for test in tests if test.attrib["status"] == "fail"]
        failed_assertions = int(suite.attrib["failures"])
        assertion_limit = sum(int(test.attrib["assertions"]) for test in failed)
        check(int(suite.attrib["tests"]) == len(tests) and int(suite.attrib["skipped"]) == 0
              and all(test.attrib["classname"] == name for test in tests)
              and len(failed) <= failed_assertions <= assertion_limit,
              f"{prefix}: inconsistent XML suite {name}")
        suite_cases += len(tests)
        suite_failures[name, failed_assertions] += 1
    check(suite_cases == len(cases), f"{prefix}: XML suites do not account for every test case")
    return cases, failures, diagnostics, suite_failures


def compare_gut(evidence, original=None):
    focused = Counter()
    for suite in SUITES:
        before, old_failures, old_diagnostics, old_suite_failures = read_exact_gut(evidence / f"before-{suite}")
        after, failures, diagnostics, suite_failures = read_exact_gut(evidence / f"after-{suite}")
        additions = {(f"test/unit/test_{name}.gd", case)
                     for name, cases in ADDITIONS.items() if suite in (name, "full") for case in cases}
        check(after.keys() == before.keys() | additions, f"{suite}: test identities changed")
        for case, result in before.items():
            check(after[case] == result, f"{suite}: existing result or assertion count changed for {case}")
        for case in additions:
            check(after[case][0] == "pass" and after[case][1] > 0, f"{suite}: {case} did not pass with assertions")
        check(failures == old_failures,
              f"{suite}: added failure evidence {failures - old_failures}, removed {old_failures - failures}")
        check(suite_failures == old_suite_failures,
              f"{suite}: added suite assertion totals {suite_failures - old_suite_failures}, "
              f"removed {old_suite_failures - suite_failures}")
        for kind, entries in old_diagnostics.items():
            check(diagnostics[kind] == entries,
                  f"{suite}: added {kind} {diagnostics[kind] - entries}, removed {entries - diagnostics[kind]}")
        for script, case in sorted({(script, case) for script, case, _ in old_failures}):
            print(f"{suite}: retained {script} {case}")
        if suite == "full":
            check((len(before) - len(old_failures), len(before)) == (1217, 1239), "Unexpected merged full baseline")
            check(tuple(sum(entries.values()) for entries in old_diagnostics.values()) == (238, 197),
                  "Unexpected full baseline diagnostic totals")
            if original is not None:
                old_cases, historical, _, _ = read_exact_gut(original)
                check((len(old_cases) - len(historical), len(old_cases)) == (1153, 1177),
                      "Unexpected historical full baseline")
                original_ids = {(script, case) for script, case, _ in historical}
                new_ids = {(script, case) for script, case, _ in failures}
                check(new_ids <= original_ids, f"Failures absent from historical baseline: {new_ids - original_ids}")
        else:
            focused.update({"cases": len(before), "failures": len(old_failures)})
    check(focused == {"cases": 107, "failures": 9}, f"Unexpected six-suite baseline {focused}")


def gut_runs(trees, scratch, evidence):
    for revision, tree in trees.items():
        project = scratch / revision / "project"
        stage_project(tree, project, evidence, revision)
        import_project(project, evidence, revision)
        for suite in SUITES:
            prefix = evidence / f"{revision}-{suite}"
            selector = "" if suite == "full" else f"test_{suite}.gd"
            status = run(["bash", "tools/test.sh", selector, "--audio-driver", "Dummy", "-gdisable_colors",
                          f"-gjunit_xml_file={prefix.with_suffix('.xml')}"],
                         project, prefix.with_suffix(".log"), 1200, allow_failure=True)
            prefix.with_suffix(".exit").write_text(f"{status}\n")


def configure_capture(project, group):
    if group == "authored":
        return
    (project / "assets/characters/player_design/locomotion/frames.json").write_text("{}\n")
    if group == "legacy-row":
        for layer in LAYERS:
            path = project / ART / f"{layer}.png"
            image = rgba_image(path)
            image.crop((0, 0, image.width, 23 * 64)).save(path)
    if group == "diamond":
        path = project / "data/appearances.json"
        data = json.loads(path.read_bytes())
        data["player_default"]["layers"]["body"] = "res://jgt15-missing-body.png"
        path.write_text(json.dumps(data, indent=2) + "\n")


def check_capture_log(path, status, mode):
    check(status == 0, f"Capture failed. See {path}")
    allowed = Counter()
    if mode in ("legacy", "legacy-row", "diamond", "diamond-no-appearance"):
        allowed["WARNING: MainView: player design incomplete; using legacy player appearance"] = len(SITES)
    if mode == "diamond":
        allowed["WARNING: CharacterAppearance: sheet for layer 'body' missing (res://jgt15-missing-body.png)"] = len(SITES)
    if mode == "diamond-no-appearance":
        allowed["WARNING: MainView: appearance 'player_default' missing; using marker"] = len(SITES)
    diagnostics = Counter(line.strip() for line in path.read_text().splitlines()
                          if LOAD_ERROR.search(line) and line.strip() != XVFB_VSYNC_WARNING)
    check(diagnostics == allowed, f"{path}: unexpected capture diagnostics {diagnostics - allowed}; missing {allowed - diagnostics}")


def capture_runs(trees, scratch, evidence):
    driver = evidence / CAPTURE
    driver_path = Path("tools") / CAPTURE
    candidate = trees["after"]
    check(driver.read_bytes() == regular(candidate, driver_path).read_bytes(), "Capture driver differs from candidate")
    uid_path = driver_path.with_suffix(".gd.uid")
    pinned_uid = regular(candidate, uid_path) if (candidate / uid_path).exists() else None
    for revision, tree in trees.items():
        for group, modes in MODES.items():
            project = scratch / f"{revision}-{group}" / "project"
            stage_project(tree, project, evidence, f"{revision}-{group}")
            configure_capture(project, group)
            shutil.copyfile(driver, project / driver_path)
            if pinned_uid is not None:
                shutil.copyfile(pinned_uid, project / uid_path)
            record_hashes(project, evidence / f"{revision}-{group}-capture-inputs.sha256")
            import_project(project, evidence, f"{revision}-{group}")
            if pinned_uid is not None:
                check((project / uid_path).read_bytes() == pinned_uid.read_bytes(), "Capture driver UID changed")
            for mode in modes:
                if mode == "diamond-no-appearance":
                    path = project / "data/appearances.json"
                    data = json.loads(path.read_bytes())
                    del data["player_default"]
                    path.write_text(json.dumps(data, indent=2) + "\n")
                name = f"{revision}-{mode}"
                destination = evidence / name
                destination.mkdir()
                if mode == "diamond-no-appearance":
                    record_hashes(project / "data", evidence / f"{name}-data.sha256")
                flags = ["--character-128"] if mode in ("character-128", "outfits") else []
                log = evidence / f"{name}.log"
                status = run(["xvfb-run", "-a", "-s", "-screen 0 1600x900x24",
                              "tools/godot", "--audio-driver", "Dummy", "--rendering-method", "gl_compatibility",
                              "--rendering-driver", "opengl3", "--resolution", "1280x720", "--fixed-fps", "30",
                              "--script", f"res://tools/{CAPTURE}", "--", str(destination), mode, *flags],
                             project, log, 1200, allow_failure=True)
                check_capture_log(log, status, mode)
            if revision == "after" and group == "authored" and pinned_uid is None:
                uid = regular(project, uid_path)
                shutil.copyfile(uid, evidence / uid.name)


def load_trace(folder, mode):
    trace = json.loads((folder / "trace.json").read_bytes())
    frames = trace["frames"]
    expect = [(site, tick, f"{site}-{tick:03d}.png") for site in SITES for tick in TICKS]
    check(trace["size"] == list(SIZE) and trace["tick_hz"] == 30 and trace["mode"] == mode
          and [(f["site"], f["tick"], f["image"]) for f in frames] == expect,
          f"{folder}: wrong capture framing, clock or frame set")
    check({p.name for p in folder.glob("*.png")} == {image for _, _, image in expect}, f"{folder}: unexpected PNG set")
    return frames


def compare_captures(evidence):
    report = {}
    for mode in (mode for modes in MODES.values() for mode in modes):
        before, after = (evidence / f"{revision}-{mode}" for revision in ("before", "after"))
        counts = Counter()
        for first, second in zip(load_trace(before, mode), load_trace(after, mode), strict=True):
            name = first["image"]
            check(first == second and first["zoom"] == 1.0, f"{mode} {name}: replay diverged")
            tick = first["tick"]
            px, py = first["player_feet"]
            ex, ey = first["enemy_feet"]
            if tick in (8, 9, 24, 25):
                check(first["player_flash"] and first["enemy_flash"] and abs(py - ey) <= 8 and abs(px - ex) <= 12,
                      f"{mode} {name}: missing overlapping damage flash")
                check((py < ey) == (tick < 24), f"{mode} {name}: unexpected feet order")
            images = [rgba_image(folder / name).convert("RGB") for folder in (before, after)]
            check(all(image.size == SIZE for image in images), f"{mode} {name}: capture was scaled")
            bbox = ImageChops.difference(*images).getbbox()
            if bbox:
                x0, y0, x1, y1 = bbox
                check(min(px, ex) - 112 <= x0 <= x1 <= max(px, ex) + 112
                      and min(py, ey) - 112 <= y0 <= y1 <= max(py, ey) + 64,
                      f"{mode} {name}: changed pixels outside the actors")
                counts[first["site"]] += 1
            if mode == "character-128" or (mode == "outfits" and (tick < 9 or tick >= 25)):
                check(bbox is None, f"{mode} {name}: authored shadow or sprite changed")
        if mode != "character-128":
            check(all(counts[site] > 0 for site in SITES), f"{mode}: expected actor updates in both locations")
        report[mode] = dict(counts)
    (evidence / "capture-comparison.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))


def verify(action, before, after, evidence, original):
    trees = {"before": before.resolve(strict=True), "after": after.resolve(strict=True)}
    evidence = evidence.resolve()
    for tree in trees.values():
        check(evidence != tree and tree not in evidence.parents, "Use evidence storage outside both checkouts")
    revisions = {name: subprocess.check_output(["git", "-C", str(tree), "rev-parse", "HEAD"], text=True).strip()
                 for name, tree in trees.items()}
    check(revisions["before"] == BASE, "Incorrect JGT-15 baseline")
    evidence.mkdir()
    (evidence / "revisions.json").write_text(json.dumps(revisions, indent=2) + "\n")
    harness = (CAPTURE, "verify_jgt15.py", "verify_jgt9.py", "verify_jgt10.py", "verify_jgt13.py", "verify_jgt7.py")
    (evidence / "harness.sha256").write_text("".join(
        f"{sha256((ROOT / path).read_bytes()).hexdigest()}  {path}\n" for path in harness
    ))
    if action == "assets":
        asset_checks(trees, evidence)
        return
    if action == "capture":
        shutil.copyfile(ROOT / CAPTURE, evidence / CAPTURE)
    with tempfile.TemporaryDirectory(prefix="scratch-", dir=evidence) as directory:
        scratch = Path(directory)
        if action == "gut":
            gut_runs(trees, scratch, evidence)
            compare_gut(evidence, original)
        else:
            capture_runs(trees, scratch, evidence)
            compare_captures(evidence)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Verify JGT-15 in external Linux scratch projects")
    actions = parser.add_subparsers(dest="action", required=True)
    for action in ("assets", "capture", "gut"):
        command = actions.add_parser(action)
        command.add_argument("before", type=Path)
        command.add_argument("after", type=Path)
        command.add_argument("evidence", type=Path)
        if action == "gut":
            command.add_argument("--original-full", type=Path)
    for action in ("capture-compare", "gut-compare"):
        command = actions.add_parser(action)
        command.add_argument("evidence", type=Path)
        if action == "gut-compare":
            command.add_argument("--original-full", type=Path)
    args = parser.parse_args()
    if args.action == "capture-compare":
        compare_captures(args.evidence)
    elif args.action == "gut-compare":
        compare_gut(args.evidence, args.original_full)
    else:
        verify(args.action, args.before, args.after, args.evidence, getattr(args, "original_full", None))
