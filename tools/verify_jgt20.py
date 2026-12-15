import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import re
import shutil
import subprocess

from PIL import ImageChops

from gen_jgt20 import BLADES, DESIGN, MANIFESTS, OUT, SIZE, authored_poses, generate
from gen_jgt19 import ARMOR, COLUMNS, DETAILS
from verify_jgt9 import check
from verify_jgt10 import PADDING_TEST, RAW_ART_TEST, stage_jgt10
from verify_jgt13 import child_env, record_hashes
from verify_jgt16 import git, regular, require_ancestor, separate
from verify_jgt17 import player_screen
from verify_jgt19 import (check_engine_log, check_log_context, crop_cell, import_projects, read_png,
                          read_raw_gut)


BASE = "c01de4ede4dba3c8ce066c3c724d3437f471cee6"
PROJECT = Path(__file__).resolve().parents[1]
DRIVER = Path("tools/capture_jgt20.gd")
ASSETS = tuple(OUT / f"{name}.png" for name in BLADES)
SIDECARS = {Path(f"{asset}.import"): asset for asset in ASSETS}
SIDECARS[Path(f"{DRIVER}.uid")] = DRIVER
REVISIONS = ("before", "after")
OUTFITS = ("default", *DETAILS)
ADDITIONS = {
    "player_action_assets": ("test_candidate_weapon_sources_follow_all_authored_grips_and_directions",),
    "player_design_candidate": ("test_weapon_outfit_and_armor_matrix_preserves_grip_and_layer_order",
                                "test_weapon_refresh_preserves_phase_and_reuses_inventory_invalidation",
                                "test_missing_weapon_art_uses_default_without_reloading_or_resetting_pose"),
    "items": ("test_visual_weapon_resolution_accepts_only_owned_supported_weapon_slots",),
}
FOCUSED = {"player_action_assets": 13, "player_design_candidate": 18, "items": 56}


def verify_assets(tree, destination):
    separate(destination, tree, PROJECT)
    destination.mkdir(parents=True)
    for run in (1, 2):
        trial = destination / str(run)
        generate(tree, trial)
        for relative in ASSETS:
            source = regular(tree, relative).read_bytes()
            check(source == regular(trial, Path(relative.name)).read_bytes(), f"Regeneration differs for {relative}")
            check(git(tree, "check-attr", "filter", "--", str(relative)).endswith(": filter: lfs"),
                  f"Missing LFS filter for {relative}")
            if git(tree, "ls-tree", "HEAD", "--", str(relative)):
                pointer = f"version https://git-lfs.github.com/spec/v1\noid sha256:{sha256(source).hexdigest()}\nsize {len(source)}"
                check(git(tree, "show", f"HEAD:{relative}") == pointer, f"Wrong LFS pointer for {relative}")
        record_hashes(trial, destination / f"generated-{run}.sha256")


def stage_projects(before, after, scratch):
    separate(scratch, before, after, PROJECT)
    check(git(before, "rev-parse", "HEAD") == BASE, "Wrong integration baseline")
    check(not git(before, "status", "--porcelain", "--untracked-files=no"), "Baseline has tracked changes")
    require_ancestor(BASE, after)
    scratch.mkdir(parents=True)
    for revision, tree in zip(REVISIONS, (before, after)):
        project = scratch / revision / "project"
        stage_jgt10(tree, project)
        copies = [DRIVER]
        if revision == "after":
            copies.extend(ASSETS)
        copies.extend(path for path in SIDECARS if (after / path).exists() and
                      (revision == "after" or SIDECARS[path] == DRIVER))
        for relative in copies:
            target = project / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(regular(after, relative), target)
        for path in project.rglob("*.png"):
            with path.open("rb") as stream:
                check(stream.read(8) == b"\x89PNG\r\n\x1a\n", f"Hydrate LFS input {path.relative_to(project)}")
        (scratch / f"{revision}.sha").write_text(git(tree, "rev-parse", "HEAD") + "\n")
        record_hashes(project, scratch / f"{revision}-inputs.sha256")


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
        check(status == 0, f"{revision} capture exited {status}. See {log}")
        check_engine_log(log, native=True)
    compare_captures(evidence)
    verify_matrix(scratch / "after/project", evidence / "after")


def read_capture(evidence, revision):
    folder = evidence / revision
    trace = json.loads(regular(folder, Path("trace.json")).read_text())
    check((trace["size"], trace["tick_hz"], trace["tile"], trace["mask_feet"]) ==
          ([1280, 720], 30, [91, 59], [64, 80]), f"{revision}: wrong native capture fixture")
    frames = trace["frames"]
    names = {frame["image"] for frame in frames}
    check(len(frames) == len(names) and {path.name for path in folder.glob("*.png")} == names | {"hp-mask.png"},
          f"{revision}: incomplete frame inventory")
    for frame in frames:
        expected = frame["weapon"] if revision == "after" else ""
        check(frame.pop("rendered_weapon") == expected, f"{revision}: wrong rendered weapon")
        check(frame["zoom"] == 1 and frame["zone"] == "floor1", f"{revision}: wrong zoom or zone")
    return frames


def compare_captures(evidence):
    before, after = (read_capture(evidence, revision) for revision in REVISIONS)
    check(before == after, "Capture traces differ in framing, pose, timing, inventory, effects or combat stats")
    masks = [read_png(evidence / revision / "hp-mask.png") for revision in REVISIONS]
    check(masks[0].tobytes() == masks[1].tobytes(), "Player HP bar image changed")
    idle_ink = set()
    contact_ink = set()
    for weapon in BLADES:
        idle = next(frame for frame in after if frame["image"] == f"{weapon}-south-idle.png")
        check(idle["pose"] == ["idle", "down", 0] and idle["weapon"] == weapon and
              player_screen(idle) == (640, 360), f"{weapon}: missing centered south idle")
        contact = check_swing(after, f"{weapon}-east", "right")
        check(contact["weapon"] == weapon and player_screen(contact) == (640, 360), f"{weapon}: wrong contact fixture")
        idle_ink.add(fountain_ink(evidence / "after", idle))
        contact_ink.add(fountain_ink(evidence / "after", contact))
    check(len(idle_ink) == len(contact_ink) == 6, "Blade silhouettes or material colors match in native comparisons")
    for name, facing in (("north", "up"), ("south", "down"), ("west", "left")):
        contact = check_swing(after, f"wayfarer-{name}", facing)
        check(contact["outfit"] == "wayfarer" and contact["armor_uid"] > 0 and contact["weapon"] == "wardens_edge",
              f"Wrong Wayfarer {name} fixture")
    walk = [frame for frame in after if re.fullmatch(r"walk-\d\d\.png", frame["image"])]
    check([frame["pose"] for frame in walk] == [["walk", "right", index] for index in range(8)],
          "Incomplete walk sequence")
    for stem, weapon in (("walk-03", "default"), ("walk-05", "wardens_edge")):
        check_swap(after, stem + ".png", stem + "-swap.png", weapon)
    previous = next(frame for frame in after if frame["image"].startswith("wayfarer-west-") and
                    frame["contact"] and not frame["image"].endswith("-swap.png"))
    check(previous["tint"][0] > 1.0, "Missing active hit flash at west swap")
    check_swap(after, previous["image"], previous["image"].replace(".png", "-swap.png"), "stalker_fang")
    held = [frame for frame in after if frame["image"].startswith("held-death-")]
    check(len(held) == 4 and all(frame["pose"] == ["death", "down", 0] and frame["hp"] == 0 and
                                 frame["equipped_uid"] == 0 and frame["weapon"] == "wardens_edge" for frame in held),
          "Missing held death with Warden's Edge after inventory transfer")
    for name, weapon in (("travel-return", "wardens_edge"), ("continued", "wardens_edge"), ("successor", "default")):
        check(any(frame["image"] == name + ".png" and frame["weapon"] == weapon for frame in after), name)
    for frame in after:
        compare_frame(evidence, frame)
    print(f"Matched {len(after)} native fountain frames")


def check_swing(frames, prefix, facing):
    swing = [frame for frame in frames if frame["image"].startswith(prefix + "-swing-") and
             not frame["image"].endswith("-swap.png")]
    check(swing and all(frame["pose"][1] == facing for frame in swing), f"{prefix}: missing swing or wrong facing")
    check([frame["tick"] for frame in swing] == list(range(swing[0]["tick"], swing[0]["tick"] + len(swing))),
          f"{prefix}: missing tick")
    contact = [frame for frame in swing if frame["contact"]]
    check(len(contact) == 1 and contact[0]["strike"] == 1 and contact[0]["pose"][0] == "attack",
          f"{prefix}: missing strike contact")
    for action, count in (("attack", 6), ("recovery", 3)):
        check({frame["pose"][2] for frame in swing if frame["pose"][0] == action} == set(range(count)),
              f"{prefix}: incomplete {action} motion")
    return contact[0]


def fountain_ink(folder, frame):
    image = read_png(regular(folder, Path(frame["image"])))
    return image.crop((600, 285, 680, 365)).tobytes()


def check_swap(frames, before, after, weapon):
    left = next(frame for frame in frames if frame["image"] == before)
    right = next(frame for frame in frames if frame["image"] == after)
    check(all(left[key] == right[key] for key in ("feet", "camera", "tick", "pose", "strike", "tint")) and
          right["weapon"] == weapon and left["equipped_uid"] != right["equipped_uid"],
          f"{after}: equipment change reset animation or framing")


def compare_frame(evidence, frame):
    name = frame["image"]
    before, after = (read_png(regular(evidence / revision, Path(name))).convert("RGB") for revision in REVISIONS)
    check(before.size == after.size == (1280, 720), f"{name}: wrong native resolution")
    bounds = ImageChops.difference(before, after).getbbox()
    x, y = player_screen(frame)
    check(bounds and x - 41 <= bounds[0] < bounds[2] <= x + 41 and y - 76 <= bounds[1] < bounds[3] <= y + 6,
          f"{name}: missing change or pixels changed outside candidate bounds {bounds}")


def verify_matrix(tree, capture_folder):
    mask = read_png(regular(capture_folder, Path("hp-mask.png"))).getchannel("A")
    check(mask.size == (128, 128) and mask.getbbox() == (51, 15, 77, 21), "Unexpected native HP bar mask")
    pixels = [(x - 64, y - 80) for y in range(15, 21) for x in range(51, 77) if mask.getpixel((x, y))]
    check(len(pixels) == 156, "Incomplete rendered HP bar mask")
    scale = 0.625
    samples = [(int((x + 0.5) / scale + 64), int((y + 0.5) / scale + 120)) for x, y in pixels]
    blades = {name: read_png(tree / OUT / f"{name}.png").getchannel("A") for name in BLADES}
    overlays = {name: read_png(tree / DESIGN / "armor" / f"{name}.png").getchannel("A")
                for name in (*ARMOR, *DETAILS)}
    manifests = {group: tree / DESIGN / relative for group, relative in MANIFESTS.items()}
    layers = {group: load_layer_masks(path) for group, path in manifests.items()}
    tees = {(outfit, group): read_png(tree / DESIGN / outfit / "candidate" / group / "tee.png").getchannel("A")
            for outfit in DETAILS for group in MANIFESTS}
    pairs = Counter()
    for group, direction, action, index, (col, row), pose, _ in authored_poses(tree):
        local_col = col - COLUMNS[group]
        for name, atlas in blades.items():
            blade = crop_cell(atlas, col, row)
            label = f"{name} {direction}/{action}/{index}"
            check(not any(blade.getpixel(point) for point in samples), f"Native HP bar overlaps {label}")
            for outfit in OUTFITS:
                for armor in ("", *ARMOR):
                    visible = visible_blade(blade, pose, layers[group], tees.get((outfit, group)),
                                            overlays, outfit, armor, (local_col, col, row))
                    check(sum(visible.histogram()[1:]) >= 12, f"Blade lost to body order: {outfit}/{armor} {label}")
                    pairs[(name, outfit, armor)] += 1
    check(len(pairs) == 120 and set(pairs.values()) == {100}, "Incomplete blade/outfit/armor matrix")
    print("Verified native HP bar clearance and visible blade ink across 12,000 combinations")


def load_layer_masks(path):
    manifest = json.loads(path.read_text())
    return {layer: read_png(path.parent / file).getchannel("A") for layer, file in manifest["sheets"].items()}


def visible_blade(blade, pose, layers, tee, overlays, outfit, armor, cell):
    local_col, combined_col, row = cell
    after = pose["order"][pose["order"].index("sword") + 1:]
    visible = blade.copy()
    for layer in after:
        source = tee if layer == "tee" and tee is not None else layers[layer]
        visible = ImageChops.subtract(visible, crop_cell(source, local_col, row))
        if layer == "tee" and armor:
            visible = ImageChops.subtract(visible, crop_cell(overlays[armor], combined_col, row))
            if outfit in DETAILS:
                visible = ImageChops.subtract(visible, crop_cell(overlays[outfit], combined_col, row))
    return visible


def run_gut(scratch, evidence):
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
    check(regular(scratch, Path("before.sha")).read_text().strip() == BASE, "Wrong integration baseline")
    focus_cases = {}
    for suite in (*FOCUSED, "full"):
        base, baseline_failures, diagnostics, markers, *before_context = read_raw_gut(evidence / f"before-{suite}")
        now, failures, new_diagnostics, new_markers, *after_context = read_raw_gut(evidence / f"after-{suite}")
        added = {(f"test/unit/test_{name}.gd", case)
                 for name, cases in ADDITIONS.items() if suite in (name, "full") for case in cases}
        check(now.keys() == base.keys() | added,
              f"{suite}: unexpected cases {now.keys() - base.keys() - added}, missing {base.keys() - now.keys()}")
        check(all(now[key] == result for key, result in base.items()), f"{suite}: changed result or assertion count")
        check(all(now[key][0] == "pass" and now[key][1] > 0 for key in added), f"{suite}: incomplete new coverage")
        check(failures == baseline_failures, f"{suite}: changed failures {failures - baseline_failures}, {baseline_failures - failures}")
        check((diagnostics, markers) == (new_diagnostics, new_markers), f"{suite}: changed diagnostics or markers")
        check_log_context(suite, before_context, after_context)
        if suite != "full":
            check(len(base) == FOCUSED[suite] and {path for path, _ in base} == {f"test/unit/test_{suite}.gd"},
                  f"{suite}: wrong focused baseline")
            focus_cases.update(base)
    check((len(base), sum(baseline_failures.values()), sum(diagnostics.values()), sum(markers.values())) ==
          (1258, 22, 238, 197), "Wrong 1236/1258 integration baseline")
    check(all(base[key] == result for key, result in focus_cases.items()), "Focused and full baseline cases disagree")
    check(len(now) == 1263 and sum(result[0] == "pass" for result in now.values()) == 1241,
          "Expected 1241/1263 after five added cases")
    check_historical(historical, base, baseline_failures, before_context)


def check_historical(historical, base, baseline_failures, context):
    check(re.fullmatch(r"d6c3509[a-f0-9]{33}", regular(historical, Path("revision.sha")).read_text().strip()),
          "Wrong historical evidence revision")
    old, old_failures, _, _, old_run, old_summary = read_raw_gut(historical / "full")
    check(len(old) == 1177 and sum(old_failures.values()) == 24 and old.keys() <= base.keys(),
          "Historical case coverage does not match 1153/1177")
    failing = {key for key, result in base.items() if result[0] == "fail"}
    old_failing = {key for key, result in old.items() if result[0] == "fail"}
    check(failing <= old_failing and old_failing - failing == {PADDING_TEST, RAW_ART_TEST},
          "Historical failure identities or prior resolutions changed")
    check(all(base[key][0] == "pass" and base[key][1] > 0 for key in old_failing - failing), "Lost historical resolution")
    expected = Counter({key: count for key, count in old_failures.items() if key[:2] in failing})
    case = ("test/unit/test_floor1_grid.gd", "test_city_keeps_fountain_houses_and_torches")
    message = "guardian_hole decor at (239, 78) sits inside the city\n            at line "
    check(expected[(*case, message + "311")] == 1, "Missing historical guardian_hole assertion")
    expected[(*case, message + "312")] += expected.pop((*case, message + "311"))
    check(expected == baseline_failures, "Retained historical failure messages changed")
    historic_context = [{key: section.get(key, []) for key in failing} for section in (old_run, old_summary)]
    retained_context = [{key: section.get(key, []) for key in failing} for section in context]
    check_log_context("retained historical failures", historic_context, retained_context)
    print("Historical guardian_hole XML assertion line moved from 311 to 312")


def sync_metadata(imported, tree, log):
    separate(imported, tree, PROJECT)
    check_engine_log(log)
    prepared = {}
    for sidecar, source in SIDECARS.items():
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
    for path, metadata in prepared.items():
        with path.open("xb") as stream:
            stream.write(metadata)
        print(path.relative_to(tree))


def main():
    actions = {
        "assets": (verify_assets, 2), "stage": (stage_projects, 3), "import": (import_projects, 2),
        "capture": (capture, 2), "compare-captures": (compare_captures, 1), "matrix": (verify_matrix, 2),
        "gut": (run_gut, 2), "compare-gut": (compare_gut, 3), "sync-metadata": (sync_metadata, 3),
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
