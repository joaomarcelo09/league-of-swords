import argparse
from fractions import Fraction
from hashlib import sha256
import json
from pathlib import Path
import re
import shutil
import subprocess

from PIL import ImageChops, ImageFilter

from gen_jgt20 import BLADES, DESIGN, MANIFESTS, OUT, SIZE, authored_poses
from gen_jgt21 import BOW_ID, generate
from gen_jgt19 import ARMOR, COLUMNS, DETAILS
from verify_jgt20 import (OUTFITS, PROJECT, REVISIONS, check, check_historical, check_swap, check_swing,
                          child_env, crop_cell, git, import_projects, player_screen, read_png,
                          record_hashes, regular, require_ancestor, separate, stage_jgt10, visible_blade)
from verify_jgt19 import check_engine_log, check_log_context, read_raw_gut


BASE = "e83e5b8b4e5aca54a7bafada896bbec647729b31"
DRIVER = Path("tools/capture_jgt21.gd")
PARENT_DRIVER = Path("tools/capture_jgt20.gd")
ASSET = OUT / f"{BOW_ID}.png"
SIDECARS = {Path(f"{ASSET}.import"): ASSET, Path(f"{DRIVER}.uid"): DRIVER}
FOCUSED = {"items": 57, "basic_attack": 44, "player_design_candidate": 21, "player_action_assets": 14}
ADDITIONS = {
    "basic_attack": ("test_hunting_bow_uses_the_existing_adjacent_swing_events",
                     "test_hunting_bow_does_not_strike_a_distant_enemy"),
    "player_design_candidate": ("test_bow_replaces_the_sword_in_every_outfit_armor_and_pose",
                                "test_bow_inventory_changes_keep_active_strike_and_hit_flash",
                                "test_bad_bow_atlas_falls_back_in_held_death_without_equipment_changes"),
}


def assets(tree, evidence):
    separate(evidence, tree, PROJECT)
    evidence.mkdir(parents=True)
    source = regular(tree, ASSET).read_bytes()
    for index in (1, 2):
        trial = evidence / str(index)
        generate(tree, trial)
        check(source == (trial / ASSET.name).read_bytes(), "Bow atlas regeneration differs")
        record_hashes(trial, evidence / f"generated-{index}.sha256")
    check(git(tree, "check-attr", "filter", "--", str(ASSET)).endswith(": filter: lfs"), "Missing bow LFS filter")
    if git(tree, "ls-tree", "HEAD", "--", str(ASSET)):
        pointer = f"version https://git-lfs.github.com/spec/v1\noid sha256:{sha256(source).hexdigest()}\nsize {len(source)}"
        check(git(tree, "show", f"HEAD:{ASSET}") == pointer, "Bow LFS pointer does not match checked-out source")


def stage(before, after, scratch):
    separate(scratch, before, after, PROJECT)
    check(git(before, "rev-parse", "HEAD") == BASE, "Wrong JGT-21 baseline")
    check(not git(before, "status", "--porcelain", "--untracked-files=no"), "Baseline contains tracked changes")
    require_ancestor(BASE, after)
    parent_files = (PARENT_DRIVER, Path(f"{PARENT_DRIVER}.uid"))
    for relative in parent_files:
        check(regular(before, relative).read_bytes() == regular(after, relative).read_bytes(),
              f"Capture dependency changed from baseline: {relative}")
    scratch.mkdir(parents=True)
    for revision, tree in zip(REVISIONS, (before, after)):
        project = scratch / revision / "project"
        stage_jgt10(tree, project)
        (project / "tools").mkdir(exist_ok=True)
        for relative in parent_files:
            shutil.copyfile(regular(tree, relative), project / relative)
        paths = [DRIVER, *SIDECARS] if revision == "after" else [DRIVER, Path(f"{DRIVER}.uid")]
        if revision == "after":
            paths.append(ASSET)
        for relative in paths:
            if relative in SIDECARS and not (after / relative).exists():
                continue
            target = project / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(regular(after, relative), target)
        for path in project.rglob("*.png"):
            with path.open("rb") as stream:
                check(stream.read(8) == b"\x89PNG\r\n\x1a\n", f"Hydrate LFS input {path.relative_to(project)}")
        (scratch / f"{revision}.sha").write_text(git(tree, "rev-parse", "HEAD") + "\n")
        record_hashes(project, scratch / f"{revision}-inputs.sha256")
    old, current = (scratch / revision / "project" for revision in REVISIONS)
    for path in (old / DESIGN).rglob("*"):
        if path.is_file():
            relative = path.relative_to(old)
            check(path.read_bytes() == regular(current, relative).read_bytes(), f"Existing candidate source changed: {relative}")


def capture(scratch, evidence):
    separate(evidence, scratch, PROJECT)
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
        (evidence / f"{revision}.exit").write_text(f"{status}\n")
        check(status == 0, f"{revision}: native capture exited {status}, see {log}")
        check_engine_log(log, native=True)


def read_capture(evidence, revision):
    folder = evidence / revision
    trace = json.loads(regular(folder, Path("trace.json")).read_text())
    check((trace["size"], trace["tick_hz"], trace["tile"], trace["mask_feet"]) ==
          ([1280, 720], 30, [91, 59], [64, 80]), f"{revision}: wrong capture settings")
    frames = trace["frames"]
    names = {frame["image"] for frame in frames}
    check(len(names) == len(frames) and {path.name for path in folder.glob("*.png")} == names | {"hp-mask.png"},
          f"{revision}: missing or duplicate frame")
    for frame in frames:
        expected = frame["weapon"]
        if revision == "before" and expected == BOW_ID:
            expected = "default"
        check(frame.pop("rendered_weapon") == expected and frame["zoom"] == 1 and frame["zone"] == "floor1",
              f"{revision}: wrong rendered weapon, zoom or zone for {frame['image']}")
    return frames


def compare_frame(evidence, frame, mask):
    name = frame["image"]
    before, after = (read_png(evidence / revision / name).convert("RGBA") for revision in REVISIONS)
    check(before.size == after.size == (1280, 720), f"{name}: wrong resolution")
    check(before.getchannel("A").tobytes() == after.getchannel("A").tobytes(), f"{name}: native alpha differs")
    diff = ImageChops.difference(before.convert("RGB"), after.convert("RGB"))
    diff.paste((0, 0, 0), mask=before.getchannel("A").point(lambda alpha: 255 if alpha == 0 else 0))
    bounds = diff.getbbox()
    if frame["weapon"] != BOW_ID:
        check(bounds is None, f"{name}: existing sword or unequipped appearance changed at {bounds}")
        return
    x, y = map(round, player_screen(frame))
    check(bounds and x - 41 <= bounds[0] < bounds[2] <= x + 41 and y - 75 <= bounds[1] < bounds[3] <= y + 5,
          f"{name}: missing bow change or change outside the pose rectangle at {bounds}")
    if frame["hp"] > 0:
        left, top, right, bottom = mask.getbbox()
        vicinity = diff.crop((x + left - 64, y + top - 80, x + right - 64, y + bottom - 80))
        ink = mask.crop((left, top, right, bottom))
        check(all(pixel == (0, 0, 0) for pixel, alpha in zip(vicinity.get_flattened_data(), ink.get_flattened_data()) if alpha),
              f"{name}: bow touches the rendered HP bar clearance")


def compare_captures(evidence):
    before, after = (read_capture(evidence, revision) for revision in REVISIONS)
    check(before == after, "Pose, framing, effects, inventory or simulation events differ")
    old, current = (read_png(evidence / revision / "hp-mask.png").convert("RGBA") for revision in REVISIONS)
    check(old.size == current.size and old.tobytes() == current.tobytes(), "Rendered HP bar changed")
    alpha = current.getchannel("A")
    check(alpha.getbbox() == (51, 15, 77, 21), "Unexpected native HP bar placement")
    frames = {frame["image"].removesuffix(".png"): frame for frame in after}
    for weapon in BLADES:
        check(frames[f"{weapon}-control"]["pose"] == ["idle", "down", 0], f"{weapon}: missing sword control")
    for direction in ("down", "up", "right", "left"):
        frame = frames[f"standing-{direction}"]
        check(frame["pose"] == ["idle", direction, 0] and player_screen(frame) == (640, 360),
              f"{direction}: missing centered standing view")
    for direction in ("right", "left"):
        walk = [frames[f"walk-{direction}-{index:02d}"] for index in range(8)]
        check([frame["pose"] for frame in walk] == [["walk", direction, index] for index in range(8)],
              f"{direction}: incomplete walk cycle")
        check([frame["tick"] for frame in walk] == list(range(walk[0]["tick"], walk[0]["tick"] + 8)),
              f"{direction}: missing walk ticks")
    for name, weapon in (("walk-sword-replacement", "iron_sword"), ("walk-unequipped", "default"),
                         ("walk-reequipped", BOW_ID)):
        check(frames[name]["weapon"] == weapon and all(frames[name][key] == frames["walk-right-03"][key]
              for key in ("tick", "pose", "camera", "feet")), f"{name}: weapon change reset locomotion")
    swing = [frame for frame in after if frame["image"].startswith("adjacent-swing-") and
             not frame["image"].endswith("-swap.png") and frame["pose"][0] in ("attack", "recovery")]
    check(swing, "Missing live swing")
    contact = check_swing(swing, "adjacent", swing[0]["pose"][1])
    swap = frames[contact["image"].removesuffix(".png") + "-swap"]
    check_swap(after, contact["image"], swap["image"], "iron_sword")
    check(contact["tint"][0] > 1 and contact["effect_geometry"] and
          contact["effect_geometry"] == swap["effect_geometry"], "Missing lit slash on same-tick replacement")
    player = next(event["entity"] for event in swing[0]["live_events"] if event["type"] == "swing_start")
    events = [event for frame in swing for event in frame["live_events"]
              if event.get("entity") == player or event.get("source") == player]
    check([event["type"] for event in events] == ["swing_start", "swing_strike", "damage"] and
          events[1]["hit"] and events[2]["target"] == events[0]["target"], "Missing real adjacent damage")
    for name, action in (("skill-cue", "skill"), ("hurt", "hurt"), ("travel-return", "idle"), ("continued", "idle")):
        check(frames[name]["pose"][0] == action and frames[name]["weapon"] == BOW_ID, f"Missing {name} pose")
    check(all(frames[name]["outfit"] == "wayfarer" and frames[name]["armor_uid"] > 0
              for name in ("travel-return", "continued")), "Missing continued equipment or outfit")
    for index in range(4):
        frame = frames[f"held-death-{index:02d}"]
        check(frame["pose"] == ["death", "down", 0] and frame["hp"] <= 0 and frame["equipped_uid"] == 0 and
              frame["weapon"] == BOW_ID, f"Missing held death at index {index}")
    check(frames["successor"]["weapon"] == "default" and frames["successor"]["hp"] > 0,
          "Successor retained the previous weapon")
    clearance = alpha.filter(ImageFilter.MaxFilter(3))
    for frame in after:
        compare_frame(evidence, frame, clearance)
    print(f"Verified {len(after)} matched native frames, pose traces, effect geometry and rendered HP masks")


def matrix(tree, capture_folder):
    mask = read_png(capture_folder / "hp-mask.png").getchannel("A")
    check(mask.size == (128, 128) and mask.getbbox() == (51, 15, 77, 21), "Unexpected native HP bar mask")
    box = mask.filter(ImageFilter.MaxFilter(3)).getbbox()
    scale = Fraction(5, 8)
    samples = {(int((x - 64 + Fraction(1, 2)) / scale + 64), int((y - 80 + Fraction(1, 2)) / scale + 120))
               for y in range(box[1], box[3]) for x in range(box[0], box[2])}
    bow = read_png(tree / ASSET).getchannel("A")
    overlays = {name: read_png(tree / DESIGN / "armor" / f"{name}.png").getchannel("A")
                for name in (*ARMOR, *DETAILS)}
    layers = {}
    for group, path in MANIFESTS.items():
        manifest = tree / DESIGN / path
        layers[group] = {layer: read_png(manifest.parent / name).getchannel("A")
                         for layer, name in json.loads(manifest.read_text())["sheets"].items()}
    tees = {(outfit, group): read_png(tree / DESIGN / outfit / "candidate" / group / "tee.png").getchannel("A")
            for outfit in DETAILS for group in MANIFESTS}
    count = 0
    for group, direction, action, index, (col, row), pose, _ in authored_poses(tree):
        local_col = col - COLUMNS[group]
        label = f"{direction}/{action}/{index}"
        art = crop_cell(bow, col, row)
        left, top, right, bottom = art.getbbox()
        check(min(left, top) >= 3 and max(right, bottom) <= SIZE - 3, f"Bow clips in {label}")
        check(not any(art.getpixel(point) for point in samples), f"Bow intersects bar clearance in {label}")
        grip = tuple(pose["grip"])
        for image in (art, crop_cell(layers[group]["grip"], local_col, row),
                      crop_cell(layers[group]["right_arm"], local_col, row)):
            check(image.getpixel(grip) == 255, f"Bow, grip or right arm misses socket in {label}")
        for outfit in OUTFITS:
            for armor in ("", *ARMOR):
                visible = visible_blade(art, pose, layers[group], tees.get((outfit, group)),
                                        overlays, outfit, armor, (local_col, col, row))
                check(sum(visible.histogram()[1:]) >= 12, f"Bow hidden in {outfit}/{armor}/{label}")
                count += 1
    check(count == 2000, f"Incomplete pose matrix: {count}")
    print(f"Verified bounds, anatomical grip, occlusion and one-pixel native HP clearance across {count} poses")


def gut(scratch, evidence):
    separate(evidence, scratch, PROJECT)
    evidence.mkdir(parents=True)
    for revision in REVISIONS:
        for suite in (*FOCUSED, "full"):
            prefix = evidence / f"{revision}-{suite}"
            test = "" if suite == "full" else f"test_{suite}.gd"
            command = ["bash", "tools/test.sh", test, "--audio-driver", "Dummy", "-gdisable_colors",
                       f"-gjunit_xml_file={prefix.with_suffix('.xml')}"]
            with prefix.with_suffix(".log").open("wb") as stream:
                status = subprocess.run(command, cwd=scratch / revision / "project",
                                        env=child_env(evidence / f"{revision}-{suite}-runtime"),
                                        stdout=stream, stderr=subprocess.STDOUT, timeout=1200).returncode
            prefix.with_suffix(".exit").write_text(f"{status}\n")


def compare_gut(evidence, scratch, historical):
    check(regular(scratch, Path("before.sha")).read_text().strip() == BASE, "Wrong GUT baseline revision")
    focused_before, focused_after = {}, {}
    for suite in (*FOCUSED, "full"):
        base, base_failures, diagnostics, markers, *before_context = read_raw_gut(evidence / f"before-{suite}")
        now, failures, new_diagnostics, new_markers, *after_context = read_raw_gut(evidence / f"after-{suite}")
        added = {(f"test/unit/test_{name}.gd", case)
                 for name, cases in ADDITIONS.items() if suite in (name, "full") for case in cases}
        check(now.keys() == base.keys() | added,
              f"{suite}: added {now.keys() - base.keys() - added}, missing {base.keys() - now.keys()}")
        for case, result in base.items():
            check(now[case] == result, f"{suite}: {case} changed status or assertion count")
        check(all(now[case][0] == "pass" and now[case][1] > 0 for case in added),
              f"{suite}: new coverage did not pass")
        check(failures == base_failures, f"{suite}: changed failures {failures - base_failures}, {base_failures - failures}")
        check((diagnostics, markers) == (new_diagnostics, new_markers), f"{suite}: changed diagnostics or markers")
        check_log_context(suite, before_context, after_context)
        if suite in FOCUSED:
            check(len(base) == FOCUSED[suite] and {path for path, _ in base} == {f"test/unit/test_{suite}.gd"},
                  f"{suite}: wrong focused coverage")
            focused_before.update(base)
            focused_after.update(now)
    check((len(base), sum(base_failures.values()), sum(diagnostics.values()), sum(markers.values())) ==
          (1263, 22, 238, 197), "Wrong 1241/1263 integration baseline")
    check(len(now) == 1268 and sum(result[0] == "pass" for result in now.values()) == 1246,
          "Expected 1246/1268 after five new cases")
    check(all(base[key] == result for key, result in focused_before.items()) and
          all(now[key] == result for key, result in focused_after.items()), "Focused and full results differ")
    check_historical(historical, base, base_failures, before_context)


def sync_metadata(imported, tree, log):
    separate(imported, tree, PROJECT)
    check_engine_log(log)
    prepared = {}
    for sidecar, source in SIDECARS.items():
        check(regular(imported, source).read_bytes() == regular(tree, source).read_bytes(), f"Source changed: {source}")
        metadata = regular(imported, sidecar).read_bytes()
        content = metadata.decode()
        if sidecar.suffix == ".import":
            fields = ('type="CompressedTexture2D"', 'compress/mode=0', 'mipmaps/generate=false',
                      f'source_file="res://{source}"')
            check(all(field in content for field in fields) and re.search(r'^uid="uid://[a-z0-9]+"$', content, re.M),
                  f"Invalid texture metadata for {sidecar}")
        else:
            check(re.fullmatch(r"uid://[a-z0-9]+", content.strip()), f"Invalid script UID for {sidecar}")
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
        "assets": (assets, 2), "stage": (stage, 3), "import": (import_projects, 2),
        "capture": (capture, 2), "compare-captures": (compare_captures, 1), "matrix": (matrix, 2),
        "gut": (gut, 2), "compare-gut": (compare_gut, 3), "sync-metadata": (sync_metadata, 3),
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
