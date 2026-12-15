import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET

from PIL import Image, ImageChops

from gen_jgt17 import NECK
from gen_jgt19 import ARMOR, ATLAS_SIZE, COLUMNS, DESIGN, DETAILS, MANIFESTS, OUT, SIZE as FRAME_SIZE
from verify_jgt7 import ANSI_SGR, DIAGNOSTICS, LOAD_ERROR, MARKERS, SUMMARY
from verify_jgt9 import check
from verify_jgt10 import PADDING_TEST, RAW_ART_TEST, assert_markers, stage_jgt10, test_sections
from verify_jgt13 import XVFB_VSYNC_WARNING, child_env, record_hashes
from verify_jgt16 import git, regular, require_ancestor, separate
from verify_jgt17 import player_screen
from verify_jgt18 import sample_accessory


BASE = "066b18f67ba8d4935ba86b37b05d301255521b09"
HISTORICAL = "d6c3509"
BANNER = "Godot Engine v4.7.2.stable.official.ed1daf0bf - https://godotengine.org"
TOOLS = Path(__file__).resolve().parent
DRIVER = Path("tools/capture_jgt19.gd")
ASSETS = tuple(OUT / f"{name}.png" for name in (*ARMOR, *DETAILS))
SIZE = (1280, 720)
REVISIONS = ("before", "after")
OUTFITS = ("default", *DETAILS)
SUITE_COUNTS = {"items": 55, "player_outfit": 5, "player_design_candidate": 16, "character_appearance": 19}
ADDITIONS = {
    "items": ("test_visual_armor_resolution_is_read_only_and_accepts_only_owned_supported_armor",),
    "player_outfit": ("test_hud_armor_changes_preserve_active_attack_and_flash",
                      "test_armor_resolution_caches_stable_slots_and_rebinds_inventory"),
    "player_design_candidate": ("test_armor_and_outfit_matrix_uses_all_pose_cells_in_authored_order",
                                "test_invalid_armor_art_clears_active_overlay_and_caches_failure"),
}


def read_png(path):
    with Image.open(path) as image:
        return image.convert("RGBA")


def crop_cell(sheet, col, row):
    x, y = col * FRAME_SIZE, row * FRAME_SIZE
    return sheet.crop((x, y, x + FRAME_SIZE, y + FRAME_SIZE))


def compose(pose, layers):
    art = Image.new("RGBA", (FRAME_SIZE, FRAME_SIZE))
    for name in pose["order"]:
        art.alpha_composite(layers[name])
    return art


def overlay_tee(tee, armor, detail):
    result = Image.alpha_composite(tee, armor)
    if detail is not None:
        result.alpha_composite(detail)
    return result


def check_occlusion(plain, armed, overlays, pose, layers, label):
    alpha = plain.getchannel("A")
    check(alpha.tobytes() == armed.getchannel("A").tobytes(), f"{label}: altered silhouette or shadow")
    red, green, blue = ImageChops.difference(plain.convert("RGB"), armed.convert("RGB")).split()
    change = ImageChops.lighter(red, ImageChops.lighter(green, blue))
    altered = change.point(lambda value: 255 if value else 0)
    blocked = Image.new("L", alpha.size)
    after_tee = pose["order"][pose["order"].index("tee") + 1:]
    for name in after_tee:
        blocked = ImageChops.lighter(blocked, layers[name].getchannel("A"))
    allowed = ImageChops.subtract(overlays.getchannel("A"), blocked)
    check(ImageChops.subtract(altered, allowed).getbbox() is None,
          f"{label}: changed face, limb, grip, weapon, skill accent or pixels outside the armor")
    check(altered.histogram()[255] >= 5, f"{label}: armor material is hidden")


def verify_pose(direction, pose, layers, tees, overlays, label):
    shape_masks = set()
    source_tee = layers["tee"]
    fit = Image.frombytes("L", source_tee.size, bytes(
        pixel[3] if pixel != NECK else 0 for pixel in source_tee.get_flattened_data()
    ))
    for armor in ARMOR:
        overlay = overlays[armor]
        alpha = overlay.getchannel("A")
        histogram = alpha.histogram()
        check(sum(histogram[1:-1]) == 0 and histogram[255] >= 48, f"{label}: weak or soft-edged {armor}")
        check(ImageChops.subtract(alpha, fit).getbbox() is None, f"{label}: {armor} leaves the torso")
        shape_masks.add(alpha.tobytes())
    check(len(shape_masks) == len(ARMOR), f"{label}: duplicate armor coverage")

    for outfit, tee in tees.items():
        layers["tee"] = tee
        plain = compose(pose, layers)
        detail = overlays.get(outfit)
        colors = set()
        if detail is not None:
            check(detail.getbbox() is not None, f"{label}: missing {outfit} detail")
            for raw, pixel in zip(tee.get_flattened_data(), detail.get_flattened_data()):
                check(pixel[3] == 0 or pixel == raw, f"{label}: changed {outfit} accent ink")
                if pixel[3] == 255:
                    colors.add(pixel)
        plain_ink = Counter(plain.get_flattened_data())
        for armor in ARMOR:
            overlay = overlays[armor]
            layers["tee"] = overlay_tee(tee, overlay, detail)
            armed = compose(pose, layers)
            context = f"{label} {outfit}/{armor}"
            check_occlusion(plain, armed, overlay, pose, layers, context)
            if colors:
                armed_ink = Counter(armed.get_flattened_data())
                check(all(plain_ink[color] == armed_ink[color] for color in colors), f"{context}: lost outfit detail")
            if outfit == "surveyor":
                sample_accessory(armed, direction, context)
        layers["tee"] = source_tee


def verify_raw_poses(tree):
    atlases = {path.stem: read_png(regular(tree, path)) for path in ASSETS}
    check(all(image.size == ATLAS_SIZE for image in atlases.values()), "Wrong armor atlas dimensions")
    count = 0
    for group, relative in MANIFESTS.items():
        manifest = DESIGN / relative
        metadata = json.loads(regular(tree, manifest).read_text())
        sheets = {name: read_png(regular(tree, manifest.parent / path)) for name, path in metadata["sheets"].items()}
        clothes = {name: read_png(regular(tree, DESIGN / name / "candidate" / group / "tee.png")) for name in DETAILS}
        for direction, actions in metadata["directions"].items():
            for action, poses in actions.items():
                for frame, pose in enumerate(poses):
                    col, row = pose["cell"]
                    layers = {name: crop_cell(sheets[name], col, row) for name in pose["order"]}
                    tees = {"default": layers["tee"], **{name: crop_cell(tee, col, row) for name, tee in clothes.items()}}
                    overlays = {name: crop_cell(atlas, COLUMNS[group] + col, row) for name, atlas in atlases.items()}
                    verify_pose(direction, pose, layers, tees, overlays, f"{direction} {action} {frame}")
                    count += 1
    check(count == 100, f"Expected 100 authored poses, got {count}")
    print(f"{count * len(OUTFITS) * len(ARMOR)} composites retain pose alpha and authored occlusion")


def verify_assets(tree, destination):
    separate(destination, tree, TOOLS.parent)
    destination.mkdir(parents=True)
    for run in (1, 2):
        trial = destination / str(run)
        subprocess.run([sys.executable, "-B", str(TOOLS / "gen_jgt19.py"),
                        "--source", str(tree), "--out", str(trial)], check=True)
        check({path.name for path in trial.iterdir()} == {path.name for path in ASSETS}, "Unexpected generated files")
        for relative in ASSETS:
            source = regular(tree, relative).read_bytes()
            check(source == regular(trial, Path(relative.name)).read_bytes(), f"Regeneration differs for {relative}")
            check(git(tree, "check-attr", "filter", "--", str(relative)).endswith(": filter: lfs"),
                  f"Missing LFS filter for {relative}")
            if git(tree, "ls-tree", "HEAD", "--", str(relative)):
                pointer = f"version https://git-lfs.github.com/spec/v1\noid sha256:{sha256(source).hexdigest()}\nsize {len(source)}"
                check(git(tree, "show", f"HEAD:{relative}") == pointer, f"Wrong LFS pointer for {relative}")
        record_hashes(trial, destination / f"generated-{run}.sha256")
    verify_raw_poses(tree)


def sidecars():
    return {Path(f"{source}{suffix}"): source for suffix, sources in ((".import", ASSETS), (".uid", (DRIVER,)))
            for source in sources}


def stage_projects(before, after, scratch):
    separate(scratch, before, after, TOOLS.parent)
    check(git(before, "rev-parse", "HEAD") == BASE, "Expected the JGT-19 integration baseline")
    require_ancestor(BASE, after)
    scratch.mkdir(parents=True)
    for revision, tree in zip(REVISIONS, (before, after)):
        project = scratch / revision / "project"
        stage_jgt10(tree, project)
        copies = [DRIVER]
        if revision == "after":
            copies.extend(ASSETS)
            copies.extend(path for path in sidecars() if (tree / path).exists())
        for relative in copies:
            target = project / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(regular(after, relative), target)
        for path in project.rglob("*.png"):
            with path.open("rb") as stream:
                check(stream.read(8) == b"\x89PNG\r\n\x1a\n", f"Hydrate LFS input {path.relative_to(project)}")
        (scratch / f"{revision}.sha").write_text(git(tree, "rev-parse", "HEAD") + "\n")
        record_hashes(project, scratch / f"{revision}-inputs.sha256")


def check_engine_log(log, native=False):
    clean = ANSI_SGR.sub("", log.read_text())
    check(BANNER in clean.splitlines() and not LOAD_ERROR.search(clean), f"Invalid pinned engine log: {log}")
    for line in clean.splitlines():
        if native and line == XVFB_VSYNC_WARNING:
            continue
        check(not DIAGNOSTICS.search(line.strip()), f"{log}: {line}")


def import_projects(scratch, evidence):
    separate(evidence, scratch, TOOLS.parent)
    evidence.mkdir(parents=True)
    for revision in REVISIONS:
        project = scratch / revision / "project"
        log = evidence / f"{revision}.log"
        command = ["tools/godot", "--headless", "--audio-driver", "Dummy", "--import"]
        with log.open("wb") as stream:
            status = subprocess.run(command, cwd=project, env=child_env(evidence / f"{revision}-runtime"),
                                    stdout=stream, stderr=subprocess.STDOUT, timeout=600).returncode
        check(status == 0, f"{revision} import exited {status}. See {log}")
        check_engine_log(log)


def capture(scratch, evidence):
    separate(evidence, scratch, TOOLS.parent)
    evidence.mkdir(parents=True)
    for revision in REVISIONS:
        destination = evidence / revision
        destination.mkdir()
        log = evidence / f"{revision}.log"
        command = ["xvfb-run", "-a", "-s", "-screen 0 1600x900x24", "tools/godot",
                   "--audio-driver", "Dummy", "--rendering-method", "gl_compatibility",
                   "--rendering-driver", "opengl3", "--resolution", "1280x720", "--fixed-fps", "30",
                   "--script", f"res://{DRIVER}", "--", str(destination), revision, "--character-128"]
        with log.open("wb") as stream:
            status = subprocess.run(command, cwd=scratch / revision / "project",
                                    env=child_env(evidence / f"{revision}-runtime"),
                                    stdout=stream, stderr=subprocess.STDOUT, timeout=1200).returncode
        check(status == 0, f"{revision} capture exited {status}. See {log}")
        check_engine_log(log, native=True)
    compare_captures(evidence)


def read_trace(evidence, revision):
    folder = evidence / revision
    trace = json.loads(regular(folder, Path("trace.json")).read_text())
    check((trace["size"], trace["tick_hz"], trace["fountain"], trace["frame_tile"]) ==
          ([1280, 720], 30, [93, 60], [91, 59]), f"{revision}: wrong capture setup")
    frames = trace["frames"]
    names = {frame["image"] for frame in frames}
    check({path.name for path in folder.glob("*.png")} == names and len(frames) == len(names),
          f"{revision}: frame inventory mismatch")
    for frame in frames:
        check(frame.pop("rendered_armor") == (frame["armor"] if revision == "after" else ""),
              f"{revision}: unexpected armor in {frame['image']}")
        check(frame["zoom"] == 1 and frame["zone"] == "floor1", f"{revision}: wrong zoom or zone")
    return frames


def check_sequence(poses, label):
    expected_idle = [["idle", facing, 0] for facing in ("down", "up", "right", "left")]
    check([frame["pose"] for frame in poses[:4]] == expected_idle, f"{label}: idle directions")
    for start, facing in ((4, "right"), (12, "left")):
        walk = poses[start:start + 8]
        check([frame["pose"] for frame in walk] == [["walk", facing, index] for index in range(8)] and
              len({tuple(frame["feet"]) for frame in walk}) == 8, f"{label}: {facing} stride")
    swing = poses[20:-9]
    check({frame["pose"][0] for frame in swing} == {"attack", "recovery"} and
          sum(frame["contact"] and frame["strike"] == 1 for frame in swing) == 1, f"{label}: attack contact and recovery")
    check(all(frame["skill"] and frame["pose"][:2] == ["skill", "left"] for frame in poses[-9:-5]),
          f"{label}: skill cue")
    check(all(frame["pose"] == ["death", "left", 0] and frame["hp"] == 0 for frame in poses[-4:]),
          f"{label}: held death")
    ticks = [frame["tick"] for frame in poses[4:]]
    check(ticks == list(range(ticks[0], ticks[0] + len(ticks))), f"{label}: discontinuous ticks")


def compare_frame(evidence, frame):
    name = frame["image"]
    images = [read_png(regular(evidence / revision, Path(name))) for revision in REVISIONS]
    check(all(image.size == SIZE for image in images), f"{name}: wrong PNG size")
    bounds = ImageChops.difference(*(image.convert("RGB") for image in images)).getbbox()
    if not frame["armor"]:
        check(bounds is None, f"{name}: changed unarmored pixels at {bounds}")
        return
    x, y = map(round, player_screen(frame))
    check(bounds and x - 85 <= bounds[0] < bounds[2] <= x + 85 and y - 108 <= bounds[1] < bounds[3] <= y + 14,
          f"{name}: missing armor or changes outside the player bounds {bounds}")


def compare_captures(evidence):
    before, after = (read_trace(evidence, revision) for revision in REVISIONS)
    check(before == after, "Capture traces differ in pose, timing, framing, inventory, HP or stats")
    check(len({tuple(frame["camera"]) for frame in before}) == 1, "Fountain framing changed")
    seen = set()
    for outfit in OUTFITS:
        defaults = [frame for frame in before if frame["outfit"] == outfit and frame["image"].startswith(f"{outfit}-unarmored-")]
        check(defaults, f"{outfit}: missing unarmored baseline")
        for armor in ("", *ARMOR):
            label = f"{outfit}-{armor or 'unarmored'}"
            frames = [frame for frame in before if frame["image"].startswith(label + "-")]
            check(len(frames) == len(defaults) and all(frame["armor"] == armor for frame in frames), f"{label}: incomplete sequence")
            check_sequence(frames, label)
            seen.update(frame["image"] for frame in frames)
        for armor, defense in (("leather_vest", 3), ("trail_vest", 4), ("reinforced_vest", 2), ("iron_plate", 6)):
            frame = next(frame for frame in before if frame["image"] == f"{outfit}-{armor}-idle-down.png")
            check(frame["defense"] == defaults[0]["defense"] + defense and
                  frame["max_hp"] == defaults[0]["max_hp"] + (15 if armor == "reinforced_vest" else 0),
                  f"{outfit}/{armor}: incorrect stat readout")
    lifecycle = [frame for frame in before if frame["image"] not in seen]
    expected = {"live-before-replacement.png": "iron_plate", "live-reinforced-inventory.png": "reinforced_vest",
                "travel-return.png": "reinforced_vest", "continued.png": "reinforced_vest",
                "persisted-death.png": "reinforced_vest", "successor.png": ""}
    check({frame["image"]: frame["armor"] for frame in lifecycle} == expected, "Incomplete lifecycle proof")
    first, equipped = lifecycle[:2]
    check(first["pose"] == equipped["pose"] and first["tick"] == equipped["tick"] and
          first["strike"] == equipped["strike"] == 1 and equipped["inventory_open"] and
          first["tint"] == equipped["tint"] and first["tint"][0] > 1 and
          f"Max HP: {equipped['max_hp']:g}" in equipped["inventory_totals"],
          "Changed attack phase or incorrect inventory stat readout")
    check(lifecycle[-2]["equipped_uid"] == lifecycle[-1]["equipped_uid"] == 0, "Death equipment transfer or successor reset missing")
    for frame in before:
        compare_frame(evidence, frame)
    print(f"{len(before)} matched native frame pairs")


def run_gut(scratch, evidence):
    separate(evidence, scratch, TOOLS.parent)
    evidence.mkdir(parents=True)
    for revision in REVISIONS:
        project = scratch / revision / "project"
        for suite in (*SUITE_COUNTS, "full"):
            prefix = evidence / f"{revision}-{suite}"
            test = "" if suite == "full" else f"test_{suite}.gd"
            command = ["bash", "tools/test.sh", test, "--audio-driver", "Dummy", "-gdisable_colors",
                       f"-gjunit_xml_file={prefix.with_suffix('.xml')}"]
            with prefix.with_suffix(".log").open("wb") as stream:
                status = subprocess.run(command, cwd=project, env=child_env(evidence / f"{revision}-{suite}-runtime"),
                                        stdout=stream, stderr=subprocess.STDOUT, timeout=1200).returncode
            prefix.with_suffix(".exit").write_text(f"{status}\n")


def read_raw_gut(prefix):
    log = ANSI_SGR.sub("", regular(prefix.parent, Path(prefix.name + ".log")).read_text())
    check(BANNER in log.splitlines(), f"{prefix}: missing pinned Godot startup banner")
    summary = SUMMARY.search(log)
    check(summary and not LOAD_ERROR.search(log), f"{prefix}: incomplete run or load errors")
    report = ET.parse(regular(prefix.parent, Path(prefix.name + ".xml")))
    entries = report.findall(".//testcase")
    check(entries and not report.findall(".//skipped") and not report.findall(".//error"),
          f"{prefix}: missing cases, skips or errors")
    cases = {}
    failures = Counter()
    for case in entries:
        identity = case.attrib["classname"], case.attrib["name"]
        check(identity not in cases, f"{prefix}: duplicate {identity}")
        status = case.attrib["status"]
        problems = case.findall("failure")
        check((status == "pass" and not problems) or (status == "fail" and len(problems) == 1),
              f"{prefix}: invalid status for {identity}")
        cases[identity] = status, int(case.attrib["assertions"])
        failures.update((*identity, ANSI_SGR.sub("", failure.text or "")) for failure in problems)
    status = int(regular(prefix.parent, Path(prefix.name + ".exit")).read_text())
    check(status == int(bool(failures)), f"{prefix}: exit {status} disagrees with JUnit")
    run, totals = log[:summary.start()], log[summary.end():]
    totals_expected = {"Tests": len(cases), "Passing Tests": len(cases) - sum(failures.values()),
                       "Failing Tests": sum(failures.values())}
    for label, expected in totals_expected.items():
        match = re.search(rf"^\s*{label}[ \t]+(\d+)[ \t]*$", totals, re.M)
        check((int(match[1]) if match else 0) == expected, f"{prefix}: raw {label} disagrees with JUnit")
    diagnostics = Counter(line.strip() for line in log.splitlines() if DIAGNOSTICS.search(line.strip()))
    markers = Counter(line.strip() for line in run.splitlines() if MARKERS.search(line))
    print(f"{prefix.name}: {len(cases) - sum(failures.values())}/{len(cases)}, exit {status}, "
          f"{sum(diagnostics.values())} engine diagnostics, {sum(markers.values())} pre-summary markers")
    return cases, failures, diagnostics, markers, test_sections(run, "*"), test_sections(totals, "-")


def check_log_context(suite, before, after):
    old_run, old_summary = before
    run, summary = after
    for case in old_run.keys() | run.keys():
        for pattern in (DIAGNOSTICS, MARKERS):
            check(Counter(line for line in old_run.get(case, []) if pattern.search(line)) ==
                  Counter(line for line in run.get(case, []) if pattern.search(line)),
                  f"{suite}: changed diagnostic context for {case}")
    for case in old_summary.keys() | summary.keys():
        check(assert_markers(old_summary.get(case, [])) == assert_markers(summary.get(case, [])),
              f"{suite}: changed failure summary for {case}")


def compare_gut(evidence, scratch, historical):
    check(regular(scratch, Path("before.sha")).read_text().strip() == BASE, "Wrong integration baseline")
    check(re.fullmatch(f"{HISTORICAL}[a-f0-9]{{33}}", regular(historical, Path("revision.sha")).read_text().strip()),
          "Wrong historical evidence revision")
    old_cases, old_failures, _, _, old_run, old_summary = read_raw_gut(historical / "full")
    historical_failed = {key for key, result in old_cases.items() if result[0] == "fail"}
    check((len(old_cases), len(historical_failed), sum(old_failures.values())) == (1177, 24, 24),
          "Historical evidence does not match 1153/1177")
    baseline_focused = set()
    for suite in (*SUITE_COUNTS, "full"):
        base, baseline_failures, diagnostics, markers, *before_context = read_raw_gut(evidence / f"before-{suite}")
        current, failures, new_diagnostics, new_markers, *after_context = read_raw_gut(evidence / f"after-{suite}")
        added = {(f"test/unit/test_{name}.gd", case)
                 for name, cases in ADDITIONS.items() if suite in (name, "full") for case in cases}
        check(current.keys() == base.keys() | added,
              f"{suite}: unexpected cases {current.keys() - base.keys() - added}, missing {base.keys() - current.keys()}")
        for identity, result in base.items():
            check(current[identity] == result, f"{suite}: changed result or assertions for {identity}")
        check(all(current[key][0] == "pass" and current[key][1] > 0 for key in added), f"{suite}: incomplete new coverage")
        check(failures == baseline_failures, f"{suite}: changed failures {failures - baseline_failures}, {baseline_failures - failures}")
        check((diagnostics, markers) == (new_diagnostics, new_markers), f"{suite}: changed diagnostics or markers")
        check_log_context(suite, before_context, after_context)
        if suite != "full":
            check(len(base) == SUITE_COUNTS[suite] and not failures and
                  {path for path, _ in base} == {f"test/unit/test_{suite}.gd"}, f"{suite}: wrong focused baseline")
            baseline_focused.update(base)
            continue
        failing = {key for key, result in base.items() if result[0] == "fail"}
        check((len(base), len(failing), sum(diagnostics.values()), sum(markers.values())) == (1253, 22, 238, 197),
              "Wrong 1231/1253 integration baseline")
        check(len(baseline_focused) == 95 and baseline_focused <= base.keys(), "Wrong 95/95 focused baseline")
        check(old_cases.keys() <= base.keys(), f"Removed historical cases {old_cases.keys() - base.keys()}")
        check(failing <= historical_failed, f"Regressed historical cases {failing - historical_failed}")
        check(historical_failed - failing == {PADDING_TEST, RAW_ART_TEST}, "Wrong historical resolutions")
        check(all(current[key][0] == "pass" and current[key][1] > 0 for key in historical_failed - failing),
              "Lost historical resolution")
        expected_failures = Counter({key: count for key, count in old_failures.items() if key[:2] in failing})
        city_case = ("test/unit/test_floor1_grid.gd", "test_city_keeps_fountain_houses_and_torches")
        city_message = "guardian_hole decor at (239, 78) sits inside the city"
        old_city_failure = (*city_case, city_message + "\n            at line 311")
        baseline_city_failure = (*city_case, city_message + "\n            at line 312")
        check(expected_failures[old_city_failure] == 1, "Missing the exact historical guardian_hole failure")
        expected_failures[baseline_city_failure] += expected_failures.pop(old_city_failure)
        check(expected_failures == baseline_failures,
              "Retained historical failure messages changed")
        historical_context = [{key: section.get(key, []) for key in failing} for section in (old_run, old_summary)]
        retained_context = [{key: section.get(key, []) for key in failing} for section in before_context]
        check_log_context("retained historical failures", historical_context, retained_context)
        print("Verified guardian_hole assertion moved from line 311 to 312 between historical and integration baselines")
        for key in sorted(failing):
            print(f"Retained baseline failure {key}")


def sync_metadata(imported, tree, log):
    separate(imported, tree, TOOLS.parent)
    check_engine_log(log)
    prepared = {}
    for sidecar, source in sidecars().items():
        check(regular(imported, source).read_bytes() == regular(tree, source).read_bytes(), f"Source changed: {source}")
        metadata = regular(imported, sidecar).read_bytes()
        contents = metadata.decode()
        if sidecar.suffix == ".import":
            for field in ('type="CompressedTexture2D"', 'compress/mode=0', 'mipmaps/generate=false',
                          f'source_file="res://{source}"'):
                check(field in contents, f"Invalid {sidecar} field {field}")
            check(re.search(r'^uid="uid://[a-z0-9]+"$', contents, re.M), f"Missing texture UID in {sidecar}")
        else:
            check(re.fullmatch(r"uid://[a-z0-9]+", contents.strip()), f"Invalid script UID in {sidecar}")
        target = tree / sidecar
        if target.exists():
            check(regular(tree, sidecar).read_bytes() == metadata, f"Existing metadata differs: {sidecar}")
        else:
            prepared[target] = metadata
    for target, metadata in prepared.items():
        with target.open("xb") as stream:
            stream.write(metadata)
        print(target.relative_to(tree))


def main():
    actions = {
        "assets": (verify_assets, 2), "stage": (stage_projects, 3), "import": (import_projects, 2),
        "capture": (capture, 2), "compare-captures": (compare_captures, 1), "gut": (run_gut, 2),
        "compare-gut": (compare_gut, 3), "sync-metadata": (sync_metadata, 3),
    }
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=actions)
    parser.add_argument("paths", nargs="+", type=lambda value: Path(value).resolve())
    args = parser.parse_args()
    action, count = actions[args.action]
    if len(args.paths) != count:
        parser.error(f"{args.action} requires {count} paths")
    action(*args.paths)


if __name__ == "__main__":
    main()
