import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

from PIL import Image, ImageChops

from gen_jgt18 import DESIGN, DIAL, MANIFESTS, NEEDLE, OUT, PAPER, PAPER_SHADE, SIZE as FRAME_SIZE
from verify_jgt7 import ANSI_SGR, DIAGNOSTICS, LOAD_ERROR, MARKERS, SUMMARY
from verify_jgt9 import check, read_gut
from verify_jgt10 import stage_jgt10
from verify_jgt13 import XVFB_VSYNC_WARNING, child_env, record_hashes
from verify_jgt16 import compare_log_context, git, regular, require_ancestor, separate
from verify_jgt17 import player_screen, verify_rendered_flash


BASE = "0ff4e06ea46865947d86b319068aaf8d3ce269c3"
HISTORICAL = "d6c3509"
TOOLS = Path(__file__).resolve().parent
DRIVER = Path("tools/capture_jgt18.gd")
SLOTS = ("tee", "pants")
ASSETS = tuple(OUT / group / f"{slot}.png" for group in MANIFESTS for slot in SLOTS)
SIZE = (1280, 720)
WORLD_SCALE = 0.625
PNG = b"\x89PNG\r\n\x1a\n"
SUITES = ("surveyor_outfit", "player_outfit", "player_design_candidate", "full")
ADDED = {
    "surveyor_outfit": "test_committed_surveyor_refreshes_selected_candidate",
    "player_design_candidate": "test_surveyor_clothing_covers_all_candidate_poses",
}
STRENGTHENED = ("test/unit/test_player_outfit.gd", "test_flagged_outfit_swaps_keep_pose_and_in_flight_strike")
RENDERERS = {"before": "player_design", "after": "player_design_128"}
FLOW = (
    ("neris-room", "cartographer_house", "default", False),
    ("neris-offer", "cartographer_house", "default", False),
    ("neris-claimed", "cartographer_house", "default", True),
    ("tavi-choose", "tavi_house", "default", True),
    ("tavi-selected", "tavi_house", "surveyor", True),
    ("tavi-surveyor", "tavi_house", "surveyor", True),
    ("neris-return-room", "cartographer_house", "surveyor", True),
    ("neris-return-claimed", "cartographer_house", "surveyor", True),
    ("continue-outside", "floor1", "surveyor", True),
    ("continue-neris-room", "cartographer_house", "surveyor", True),
    ("continue-neris-claimed", "cartographer_house", "surveyor", True),
)
UNOBSTRUCTED_FLOW = {"tavi-surveyor.png", "neris-return-room.png", "continue-neris-room.png"}
FORK = ("fork-west", "fork-cross-08", "fork-cross-16", "fork-cross-24", "fork-east")


def rgb(color):
    return tuple(bytes.fromhex(color[1:]))


def has_accessory(image, direction):
    colors = Counter(image.convert("RGB").get_flattened_data())
    if direction in ("down", "south"):
        return colors[rgb(DIAL)] + colors[rgb(NEEDLE)] >= 3
    return colors[rgb(PAPER)] + colors[rgb(PAPER_SHADE)] >= 4


def sample_accessory(image, direction, label):
    size = int(FRAME_SIZE * WORLD_SCALE)
    for horizontal in range(5):
        for vertical in range(5):
            sampled = image.transform(
                (size, size), Image.Transform.AFFINE,
                (1 / WORLD_SCALE, 0, horizontal / 5 / WORLD_SCALE,
                 0, 1 / WORLD_SCALE, vertical / 5 / WORLD_SCALE),
                resample=Image.Resampling.NEAREST,
            )
            check(has_accessory(sampled, direction), f"{label} accessory lost at sample phase {horizontal},{vertical}")


def verify_raw_poses(tree):
    count = 0
    appearances = json.loads(regular(tree, Path("data/appearances.json")).read_text())
    manifests = appearances["player_surveyor"]["candidate_128"]
    check(set(manifests["slots"]) == set(SLOTS), "Wrong Surveyor clothing slots")
    for group, path in MANIFESTS.items():
        relative = DESIGN / path
        check(manifests[group] == f"res://{relative}", f"Wrong {group} manifest")
        manifest = json.loads(regular(tree, relative).read_text())
        original = {key: Image.open(regular(tree, relative.parent / name)).convert("RGBA")
                    for key, name in manifest["sheets"].items()}
        clothes = {}
        for slot in SLOTS:
            asset = OUT / group / f"{slot}.png"
            check(manifests["slots"][slot][group] == f"res://{asset}", f"Wrong {group} {slot}")
            clothes[slot] = Image.open(regular(tree, asset)).convert("RGBA")
            check(clothes[slot].size == original[slot].size, f"Wrong atlas dimensions in {asset}")
            check(clothes[slot].getchannel("A").tobytes() == original[slot].getchannel("A").tobytes(),
                  f"Coverage changed in {asset}")
        for direction, actions in manifest["directions"].items():
            for action, poses in actions.items():
                for index, pose in enumerate(poses):
                    label = f"{direction} {action} {index}"
                    x, y = (value * FRAME_SIZE for value in pose["cell"])
                    rect = (x, y, x + FRAME_SIZE, y + FRAME_SIZE)
                    composite = Image.new("RGBA", (FRAME_SIZE, FRAME_SIZE))
                    for layer in pose["order"]:
                        frame = original[layer].crop(rect)
                        if layer in clothes:
                            ink = clothes[layer].crop(rect)
                            difference = ImageChops.difference(frame.convert("RGB"), ink.convert("RGB"))
                            visible = Image.new("RGB", ink.size)
                            visible.paste(difference, mask=ink.getchannel("A"))
                            check(visible.getbbox(), f"{label} unchanged {layer}")
                            frame = ink
                        composite.alpha_composite(frame)
                    sample_accessory(composite, direction, label)
                    count += 1
    check(count == 100, "Incomplete Surveyor pose matrix")
    print(f"{count} clothing composites verified across 25 nearest-sampling phases")


def verify_assets(tree, destination):
    separate(destination, tree, TOOLS.parent)
    destination.mkdir(parents=True)
    for run in (1, 2):
        trial = destination / str(run)
        subprocess.run([sys.executable, "-B", str(TOOLS / "gen_jgt18.py"),
                        "--source", str(tree), "--out", str(trial)], check=True)
        check({path.relative_to(trial) for path in trial.rglob("*.png")} ==
              {path.relative_to(OUT) for path in ASSETS}, "Unexpected generated sheets")
        for relative in ASSETS:
            source = regular(tree, relative).read_bytes()
            check(git(tree, "check-attr", "filter", "--", str(relative)).endswith(": filter: lfs"),
                  f"Missing LFS filter for {relative}")
            if git(tree, "ls-tree", "HEAD", "--", str(relative)):
                pointer = git(tree, "show", f"HEAD:{relative}")
                check(pointer == f"version https://git-lfs.github.com/spec/v1\noid sha256:{sha256(source).hexdigest()}\nsize {len(source)}",
                      f"Invalid committed LFS pointer for {relative}")
            check(source == regular(trial, relative.relative_to(OUT)).read_bytes(),
                  f"Regeneration differs for {relative}")
        record_hashes(trial, destination / f"generated-{run}.sha256")
    verify_raw_poses(tree)


def sidecars():
    return {Path(f"{source}{suffix}"): source for suffix, sources in ((".import", ASSETS), (".uid", (DRIVER,)))
            for source in sources}


def stage_projects(before, after, scratch):
    separate(scratch, before, after, TOOLS.parent)
    check(git(before, "rev-parse", "HEAD") == BASE, "Use the verified JGT-18 integration base")
    require_ancestor(BASE, after)
    scratch.mkdir(parents=True)
    for revision, tree in (("before", before), ("after", after)):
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
                check(stream.read(8) == PNG, f"Hydrate LFS input {path.relative_to(project)}")
        (scratch / f"{revision}.sha").write_text(git(tree, "rev-parse", "HEAD") + "\n")
        record_hashes(project, scratch / f"{revision}-inputs.sha256")


def capture(scratch, evidence):
    separate(evidence, scratch, TOOLS.parent)
    evidence.mkdir(parents=True)
    for revision, renderer in RENDERERS.items():
        project = scratch / revision / "project"
        destination = evidence / revision
        destination.mkdir()
        log = evidence / f"{revision}.log"
        command = ["xvfb-run", "-a", "-s", "-screen 0 1600x900x24", "tools/godot",
                   "--audio-driver", "Dummy", "--rendering-method", "gl_compatibility",
                   "--rendering-driver", "opengl3", "--resolution", "1280x720", "--fixed-fps", "30",
                   "--script", f"res://{DRIVER}", "--", str(destination), renderer, "--character-128"]
        with log.open("wb") as stream:
            status = subprocess.run(command, cwd=project, env=child_env(evidence / f"{revision}-runtime"),
                                    stdout=stream, stderr=subprocess.STDOUT, timeout=600).returncode
        check(status == 0, f"{revision} capture exited {status}. See {log}")
        for line in ANSI_SGR.sub("", log.read_text()).splitlines():
            check(line == XVFB_VSYNC_WARNING or not (DIAGNOSTICS.search(line.strip()) or LOAD_ERROR.search(line)),
                  f"{revision} capture diagnostic {line}. See {log}")
    compare_captures(evidence)


def read_trace(evidence, revision, renderer):
    folder = evidence / revision
    trace = json.loads((folder / "trace.json").read_text())
    check(trace["size"] == list(SIZE) and trace["tick_hz"] == 30, f"{revision} wrong capture size or rate")
    frames = trace["frames"]
    names = {frame["image"] for frame in frames}
    check({path.name for path in folder.glob("*.png")} == names and len(frames) == len(names),
          f"{revision} frame inventory mismatch")
    for frame in frames:
        expected = "player_design_128" if frame["outfit"] == "default" else renderer
        check(frame.pop("renderer") == expected and frame["zoom"] == 1, f"{revision} wrong renderer or zoom")
    return frames


def check_fork(frames):
    check([frame["image"] for frame in frames] == [name + ".png" for name in FORK], "Missing eastern fork crossing")
    check(len({tuple(frame["camera"]) for frame in frames}) == 1, "Fork camera moved")
    check(frames[0]["pose"][:2] == ["idle", "right"], "Wrong eastern fork starting pose")
    for first, last in zip(frames, frames[1:]):
        check(first["tick"] < last["tick"] and first["feet"][0] < last["feet"][0]
              and last["pose"][:2] == ["walk", "right"], "Fork crossing did not walk east")
    check(frames[-1]["feet"][0] - frames[0]["feet"][0] >= 5 * 32, "Fork crossing ended early")


def check_motion(frames):
    check([frame["tick"] for frame in frames] == list(range(1, len(frames) + 1)), "Meadow ticks are discontinuous")
    check(len({tuple(frame["camera"]) for frame in frames}) == 1, "Meadow camera moved")
    for label, direction, sign in (("east-walk", "right", 1), ("west-walk", "left", -1)):
        stride = [frame for frame in frames if frame["image"].startswith(label)]
        check(len(stride) == 16 and all(frame["pose"][:2] == ["walk", direction] for frame in stride)
              and {frame["pose"][2] for frame in stride} == set(range(8))
              and all(sign * (b["feet"][0] - a["feet"][0]) > 0 for a, b in zip(stride, stride[1:])),
              f"Incomplete {label} sequence")
    for label, direction in (("south-swing", "down"), ("north-swing", "up")):
        swing = [frame for frame in frames if frame["image"].startswith(label)]
        contact = [frame for frame in swing if frame["strike_contact"]]
        check(len(contact) == 1 and contact[0]["strike_count"] == 1
              and contact[0]["pose"][:2] == ["attack", direction], f"Missing {label} contact")
        for action, count in (("attack", 6), ("recovery", 3)):
            check({frame["pose"][2] for frame in swing if frame["pose"][:2] == [action, direction]}
                  == set(range(count)), f"Missing {label} {action} poses")
    skill = [frame for frame in frames if frame["image"].startswith("skill-")]
    check(len(skill) == 5 and all(frame["pose"] == ["skill", "up", 0] and frame["skill_cue"] for frame in skill[:4])
          and skill[4]["pose"][0] == "idle" and not skill[4]["skill_cue"], "Missing skill cue or expiry")
    hurt = [frame for frame in frames if frame["image"].startswith("hurt-")]
    check(len(hurt) == 6 and all(frame["pose"] == ["hurt", "up", 0] for frame in hurt[:4])
          and all(frame["pose"][0] == "idle" for frame in hurt[4:]), "Missing hurt or flash tail")
    check(hurt[-1]["tint"] == [1] * 4 and all(
        a["tint"][channel] > b["tint"][channel] >= 1 for a, b in zip(hurt, hurt[1:]) for channel in range(3)
    ), "Flash did not fade to white")
    check([frame["image"] for frame in frames[-8:]] == [f"held-death-{index:02}.png" for index in range(8)]
          and all(frame["pose"] == ["death", "up", 0] and frame["hp"] == 0 for frame in frames[-8:]),
          "Missing held death")
    return hurt


def compare_frame(evidence, frame):
    images = []
    name = frame["image"]
    for revision in RENDERERS:
        with Image.open(regular(evidence, Path(revision) / name)) as image:
            check(image.size == SIZE, f"Wrong image size {name}")
            images.append(image.convert("RGB"))
    x, y = map(round, player_screen(frame))
    area = (x - 88, y - 112, x + 88, y + 32)
    bounds = ImageChops.difference(*images).getbbox()
    if frame["outfit"] == "default":
        check(bounds is None, f"Default comparison changed in {name}")
    elif bounds:
        check(area[0] <= bounds[0] < bounds[2] <= area[2] and area[1] <= bounds[1] < bounds[3] <= area[3],
              f"Difference outside the player area in {name}: {bounds}")
    unobstructed = frame["zone"] == "floor1" or name in UNOBSTRUCTED_FLOW
    if unobstructed and frame["outfit"] == "surveyor":
        check(bounds, f"Equipped candidate looks unchanged in {name}")
        if frame["tint"] == [1] * 4:
            check(has_accessory(images[1].crop((x - 34, y - 53, x + 34, y + 1)), frame["pose"][1]),
                  f"Missing native accessory pixels in {name}")
    if frame["skill_cue"]:
        cue = (155, 228, 239)
        check(cue in images[1].crop(area).get_flattened_data(), f"Missing visible skill accent in {name}")


def compare_captures(evidence):
    before, after = (read_trace(evidence, revision, renderer) for revision, renderer in RENDERERS.items())
    check(before == after, "Capture traces differ in ticks, framing, pose or player state")
    check(len(after) == 107, f"Expected 107 frames, found {len(after)}")
    for frame, (name, zone, outfit, unlocked) in zip(after, FLOW):
        check((frame["image"], frame["zone"], frame["outfit"], frame["unlocked"])
              == (name + ".png", zone, outfit, ["surveyor"] if unlocked else []), f"Wrong flow state {name}")
    for index in (6, 9):
        check(all(after[index][key] == after[0][key] for key in ("camera", "feet")),
              "Neris room changed framing on return")
    world = after[len(FLOW):]
    check(all((frame["zone"], frame["outfit"], frame["unlocked"]) == ("floor1", "surveyor", ["surveyor"])
              for frame in world), "Surveyor was lost outdoors")
    check_fork(world[:len(FORK)])
    hurt = check_motion(world[len(FORK):])
    for revision in RENDERERS:
        verify_rendered_flash(hurt[0], hurt[3], evidence / revision)
    for frame in after:
        compare_frame(evidence, frame)
    print(f"{len(after)} matched native frames per revision")


def read_raw_gut(prefix):
    log = prefix.with_suffix(".log").read_text()
    clean = ANSI_SGR.sub("", log)
    banner = "Godot Engine v4.7.2.stable.official.ed1daf0bf - https://godotengine.org"
    check(banner in clean.splitlines(), f"{prefix} missing pinned Godot v4.7.2 startup banner")
    summary = SUMMARY.search(clean)
    check(summary and not LOAD_ERROR.search(clean), f"{prefix} has an incomplete run or load errors")
    cases, failures, _ = read_gut(prefix)
    diagnostics = Counter(line.strip() for line in clean.splitlines() if DIAGNOSTICS.search(line.strip()))
    markers = Counter(line.strip() for line in clean[:summary.start()].splitlines() if MARKERS.search(line))
    return cases, failures, diagnostics, markers


def compare_gut(evidence, scratch, historical):
    check((scratch / "before.sha").read_text().strip() == BASE, "Wrong integration baseline")
    print(f"GUT {BASE} -> {(scratch / 'after.sha').read_text().strip()}")
    check(re.fullmatch(f"{HISTORICAL}[a-f0-9]{{33}}", (historical / "revision.sha").read_text().strip()),
          "Wrong historical evidence revision")
    old_cases, old_failures, _, _ = read_raw_gut(historical / "full")
    historical_failed = {key for key, value in old_cases.items() if value[0] == "fail"}
    check((len(old_cases), len(historical_failed), sum(old_failures.values())) == (1177, 24, 24),
          "Historical evidence does not match the 1153/1177 baseline")
    for suite in SUITES:
        base, baseline_failures, diagnostics, markers = read_raw_gut(evidence / f"before-{suite}")
        current, failures, new_diagnostics, new_markers = read_raw_gut(evidence / f"after-{suite}")
        added = {(f"test/unit/test_{name}.gd", case) for name, case in ADDED.items() if suite in (name, "full")}
        check(current.keys() == base.keys() | added,
              f"{suite} added cases {current.keys() - base.keys() - added}, missing {base.keys() - current.keys()}")
        if suite != "full":
            check({path for path, _ in base} == {f"test/unit/test_{suite}.gd"}, f"Wrong focused suite {suite}")
        for key, result in base.items():
            if key == STRENGTHENED:
                check(result[0] == current[key][0] == "pass" and current[key][1] > result[1] > 0,
                      f"{suite} expected stronger passing assertions for {key}")
            else:
                check(current[key] == result, f"{suite} changed result or assertions for {key}")
        check(all(current[key][0] == "pass" and current[key][1] > 0 for key in added), f"{suite} new tests failed")
        check(failures == baseline_failures, f"{suite} failure messages differ: {failures - baseline_failures}, {baseline_failures - failures}")
        check((diagnostics, markers) == (new_diagnostics, new_markers), f"{suite} changed diagnostics or markers")
        compare_log_context(evidence, suite)
        if suite == "full":
            failing = {key for key, value in base.items() if value[0] == "fail"}
            check((len(base), len(failing), sum(diagnostics.values()), sum(markers.values())) ==
                  (1251, 22, 238, 197), "Integration evidence does not match the 1229/1251 baseline")
            check(old_cases.keys() <= base.keys(), f"Historical cases missing from base: {old_cases.keys() - base.keys()}")
            check(failing <= historical_failed, f"Regressed historical cases: {failing - historical_failed}")
            for key in sorted(historical_failed - failing):
                check(current[key][0] == "pass", f"Historical resolution lost for {key}")
                print(f"Retained historical resolution {key}")
            for key in sorted(failing):
                print(f"Retained baseline failure {key}")


def sync_metadata(imported, tree):
    separate(imported, tree, TOOLS.parent)
    missing = {}
    for sidecar, relative in sidecars().items():
        check(regular(imported, relative).read_bytes() == regular(tree, relative).read_bytes(),
              f"Source changed: {relative}")
        metadata = regular(imported, sidecar).read_bytes()
        portable = metadata.decode()
        if sidecar.suffix == ".import":
            for field in ('type="CompressedTexture2D"', 'compress/mode=0', 'mipmaps/generate=false',
                          f'source_file="res://{relative}"'):
                check(field in portable, f"Invalid {sidecar} field {field}")
            check(re.search(r'^uid="uid://[a-z0-9]+"$', portable, re.M), f"Missing texture UID in {sidecar}")
        else:
            check(re.fullmatch(r"uid://[a-z0-9]+", portable.strip()), f"Invalid script UID in {sidecar}")
        if (tree / sidecar).exists():
            check(regular(tree, sidecar).read_bytes() == metadata, f"Pinned metadata differs for {sidecar}")
        else:
            missing[sidecar] = metadata
    for sidecar, metadata in missing.items():
        with (tree / sidecar).open("xb") as target:
            target.write(metadata)
        print(sidecar)


def main():
    actions = {
        "assets": (verify_assets, 2), "stage": (stage_projects, 3), "capture": (capture, 2),
        "compare-captures": (compare_captures, 1), "compare-gut": (compare_gut, 3),
        "sync-metadata": (sync_metadata, 2),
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
