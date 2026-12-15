import argparse
from collections import Counter
from hashlib import sha256
import json
from math import isfinite
from pathlib import Path
import re
import shutil
import subprocess
import sys

from PIL import Image, ImageChops

from gen_jgt17 import DESIGN, MANIFESTS, OUT, SIZE as FRAME_SIZE, STEEL, STEEL_LIGHT
from verify_jgt7 import ANSI_SGR, DIAGNOSTICS, LOAD_ERROR, MARKERS, SUMMARY
from verify_jgt9 import check, read_gut
from verify_jgt10 import stage_jgt10
from verify_jgt13 import XVFB_VSYNC_WARNING, child_env, record_hashes
from verify_jgt16 import compare_log_context, git, regular, require_ancestor, separate


BASE = "57d92ce87655c52e7d26f08dfc3f0247f4f72f6f"
TOOLS = Path(__file__).resolve().parent
DRIVER = Path("tools/capture_jgt17.gd")
ASSETS = tuple(OUT / group / (slot + ".png") for group in MANIFESTS for slot in ("tee", "pants"))
SIZE = (1280, 720)
CAPTURE_COUNT = 97
WORLD_SCALE = 0.625
STEEL_COLORS = tuple(tuple(bytes.fromhex(color[1:])) for color in (STEEL, STEEL_LIGHT))
PNG = b"\x89PNG\r\n\x1a\n"
SUITES = ("workshop_outfit", "player_outfit", "player_design_candidate", "full")
ADDED = {
    "workshop_outfit": "test_workshop_art_restores_after_travel_and_continue",
    "player_design_candidate": "test_workshop_clothing_covers_all_candidate_poses",
}
STRENGTHENED = ("test/unit/test_player_outfit.gd", "test_flagged_outfit_swaps_keep_pose_and_in_flight_strike")
RENDERERS = {"before": "player_design", "after": "player_design_128"}
SHOP_FRAMES = {
    "orrin-room": ("orrin_workshop", "default", []),
    "orrin-offer": ("orrin_workshop", "default", []),
    "orrin-claimed": ("orrin_workshop", "default", ["workshop"]),
    "tavi-choose": ("tavi_house", "default", ["workshop"]),
    "tavi-selected": ("tavi_house", "workshop", ["workshop"]),
    "tavi-workshop": ("tavi_house", "workshop", ["workshop"]),
    "orrin-return-room": ("orrin_workshop", "workshop", ["workshop"]),
    "orrin-return-claimed": ("orrin_workshop", "workshop", ["workshop"]),
    "continue-outside": ("floor1", "workshop", ["workshop"]),
    "continue-orrin-room": ("orrin_workshop", "workshop", ["workshop"]),
    "continue-orrin-claimed": ("orrin_workshop", "workshop", ["workshop"]),
}
MERCHANT_UI = {"tavi-selected.png", "orrin-return-claimed.png", "continue-orrin-claimed.png"}


def diagnostic_counts(prefix):
    log = ANSI_SGR.sub("", prefix.with_suffix(".log").read_text())
    summary = SUMMARY.search(log)
    check(summary is not None, f"No run summary in {prefix}")
    return (
        Counter(line.strip() for line in log.splitlines() if DIAGNOSTICS.search(line.strip())),
        Counter(line.strip() for line in log[:summary.start()].splitlines() if MARKERS.search(line)),
    )


def compare_gut(evidence, scratch):
    baseline = (scratch / "before.sha").read_text().strip()
    print(f"GUT base {baseline}, candidate {(scratch / 'after.sha').read_text().strip()}")
    for suite in SUITES:
        old_prefix = evidence / f"before-{suite}"
        new_prefix = evidence / f"after-{suite}"
        before, old_failures, _ = read_gut(old_prefix)
        after, failures, _ = read_gut(new_prefix)
        old_context = diagnostic_counts(old_prefix)
        context = diagnostic_counts(new_prefix)
        additions = {(f"test/unit/test_{name}.gd", case) for name, case in ADDED.items() if suite in (name, "full")}
        check(after.keys() == before.keys() | additions,
              f"{suite}: added tests {after.keys() - before.keys() - additions}, missing {before.keys() - after.keys()}")
        if suite != "full":
            check({path for path, _ in before} == {f"test/unit/test_{suite}.gd"}, f"Wrong focused suite {suite}")
        for identity, previous in before.items():
            result = after[identity]
            if identity == STRENGTHENED:
                check(previous[0] == result[0] == "pass" and result[1] > previous[1] > 0,
                      f"{suite}: expected more passing assertions for {identity}: {previous} -> {result}")
            else:
                check(result == previous, f"{suite}: changed result or assertion count for {identity}")
        for identity in additions:
            status, assertions = after[identity]
            check(status == "pass" and assertions > 0, f"{suite}: incomplete addition {identity}")
        check(failures == old_failures,
              f"{suite}: added failures {failures - old_failures}, removed {old_failures - failures}")
        for kind, prior, current in zip(("diagnostics", "markers"), old_context, context):
            check(current == prior, f"{suite}: added {kind} {current - prior}, removed {prior - current}")
        compare_log_context(evidence, suite)
        if suite == "full" and baseline == BASE:
            check((len(before), len(old_failures), *(sum(items.values()) for items in old_context)) ==
                  (1249, 22, 238, 197), "Recorded base totals differ from the supplied full GUT run")
        for script, case in sorted({(script, case) for script, case, _ in old_failures}):
            print(f"{suite}: retained {script} {case}")


def verify_assets(tree, destination):
    separate(destination, tree, TOOLS.parent)
    destination.mkdir(parents=True)
    for number in (1, 2):
        trial = destination / str(number)
        subprocess.run([sys.executable, "-B", str(TOOLS / "gen_jgt17.py"),
                        "--source", str(tree), "--out", str(trial)], check=True)
        check({p.relative_to(trial) for p in trial.rglob("*.png")} ==
              {relative.relative_to(OUT) for relative in ASSETS}, "Unexpected generated files")
        for relative in ASSETS:
            source = regular(tree, relative).read_bytes()
            check(git(tree, "check-attr", "filter", "--", str(relative)).endswith(": filter: lfs"),
                  f"Missing LFS filter for {relative}")
            if git(tree, "ls-tree", "HEAD", "--", str(relative)):
                pointer = git(tree, "show", f"HEAD:{relative}")
                check(pointer == f"version https://git-lfs.github.com/spec/v1\noid sha256:{sha256(source).hexdigest()}\nsize {len(source)}",
                      f"Invalid committed LFS pointer for {relative}")
            check(source == (trial / relative.relative_to(OUT)).read_bytes(), f"{relative} differs from regeneration")
        record_hashes(trial, destination / f"generated-{number}.sha256")
    verify_tool_poses(tree)


def connected_steel(image):
    pixels = image.load()
    remaining = {(x, y) for y in range(image.height) for x in range(image.width)
                 if pixels[x, y] in STEEL_COLORS}
    while remaining:
        start = remaining.pop()
        cluster = [start]
        for x, y in cluster:
            for neighbor in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                if neighbor in remaining:
                    remaining.remove(neighbor)
                    cluster.append(neighbor)
        if len(cluster) < 6:
            continue
        columns, rows = zip(*cluster)
        if max(columns) - min(columns) >= 3 and max(rows) > min(rows):
            if {pixels[point] for point in cluster} == set(STEEL_COLORS):
                return True
    return False


def verify_tool_poses(tree):
    manifest = tree / DESIGN / MANIFESTS["locomotion"]
    metadata = json.loads(manifest.read_text())
    sheets = {}
    for layer, name in metadata["sheets"].items():
        if layer in ("tee", "pants"):
            source = tree / OUT / "locomotion" / f"{layer}.png"
        else:
            source = manifest.parent / name
        with Image.open(source) as image:
            sheets[layer] = image.convert("RGBA")
    count = 0
    for direction, actions in metadata["directions"].items():
        for action in ("idle", "walk"):
            for index, frame in enumerate(actions[action]):
                x, y = (cell * FRAME_SIZE for cell in frame["cell"])
                region = (x, y, x + FRAME_SIZE, y + FRAME_SIZE)
                composite = Image.new("RGBA", (FRAME_SIZE, FRAME_SIZE))
                for layer in frame["order"]:
                    composite.alpha_composite(sheets[layer].crop(region))
                verify_tool_sampling(composite, f"{direction} {action} {index}")
                count += 1
    check(count == 52, "Expected all 52 idle and walk poses")
    print(f"Connected steel tool at gameplay scale for all {count} composited idle and walk poses")


def verify_tool_sampling(composite, label):
    step = 1 / WORLD_SCALE
    for dx in range(8):
        for dy in range(8):
            offset_x = 26 * step + dx / 8 * step
            offset_y = 44 * step + dy / 8 * step
            belt = composite.transform((28, 16), Image.Transform.AFFINE, (step, 0, offset_x, 0, step, offset_y),
                                       resample=Image.Resampling.NEAREST).convert("RGB")
            check(connected_steel(belt), f"Steel tool obscured in {label} at sampling phase {dx}/8, {dy}/8")


def stage_projects(before, after, scratch):
    separate(scratch, before, after, TOOLS.parent)
    require_ancestor(BASE, before)
    require_ancestor(git(before, "rev-parse", "HEAD"), after)
    scratch.mkdir(parents=True)
    for revision, tree in (("before", before), ("after", after)):
        project = scratch / revision / "project"
        stage_jgt10(tree, project)
        copies = [DRIVER]
        if revision == "after":
            copies.extend(ASSETS)
            copies.extend(sidecar for sidecar in sidecars() if (after / sidecar).exists())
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
        for line in log.read_text().splitlines():
            check(line == XVFB_VSYNC_WARNING or not (DIAGNOSTICS.search(line.strip()) or LOAD_ERROR.search(line)),
                  f"{revision} capture diagnostic: {line}. See {log}")
    compare_captures(evidence)


def read_trace(evidence, revision, renderer):
    folder = evidence / revision
    trace = json.loads((folder / "trace.json").read_text())
    check(trace["size"] == list(SIZE) and trace["tick_hz"] == 30, f"{revision}: wrong capture size or rate")
    frames = trace["frames"]
    names = {frame["image"] for frame in frames}
    check({p.name for p in folder.glob("*.png")} == names and len(frames) == len(names) == CAPTURE_COUNT,
          f"{revision}: frame inventory mismatch")
    for frame in frames:
        expected = "player_design_128" if frame["outfit"] == "default" else renderer
        check(frame.pop("renderer") == expected and frame["zoom"] == 1, f"{revision}: wrong renderer or zoom")
    return frames


def check_motion(meadow):
    check([f["tick"] for f in meadow] == list(range(1, len(meadow) + 1)), "Meadow ticks are discontinuous")
    check(len({tuple(f["camera"]) for f in meadow}) == 1, "Meadow camera moved")
    check(all((f["zone"], f["outfit"], f["unlocked"]) == ("floor1", "workshop", ["workshop"]) for f in meadow),
          "Meadow did not keep Workshop equipped")
    for label, direction, sign in (("east-walk", "right", 1), ("west-walk", "left", -1)):
        stride = [f for f in meadow if f["image"].startswith(label)]
        check(len(stride) == 16 and all(f["pose"][:2] == ["walk", direction] for f in stride)
              and {f["pose"][2] for f in stride} == set(range(8))
              and all(sign * (b["feet"][0] - a["feet"][0]) > 0 for a, b in zip(stride, stride[1:])),
              f"Missing full {label} motion")
    for label, direction in (("south-swing", "down"), ("north-swing", "up")):
        swing = [f for f in meadow if f["image"].startswith(label)]
        strike = [f for f in swing if f["strike_contact"]]
        check(len(strike) == 1 and strike[0]["strike_count"] == 1 and strike[0]["pose"][:2] == ["attack", direction],
              f"Missing {label} contact")
        for action, count in (("attack", 6), ("recovery", 3)):
            check({f["pose"][2] for f in swing if f["pose"][:2] == [action, direction]} == set(range(count)),
                  f"Missing {label} {action} poses")
    hurt = [f for f in meadow if f["image"].startswith("hurt-")]
    check(len(hurt) == 6 and [f["pose"] for f in hurt[:4]] == [["hurt", "up", 0]] * 4,
          "Missing four hurt frames and two flash tail samples")
    check(all(f["pose"][0] == "idle" for f in hurt[4:]), "Hurt did not return to idle")
    tints = [f["tint"] for f in hurt]
    for tint in tints:
        check(isinstance(tint, list) and len(tint) == 4
              and all(isinstance(channel, (float, int)) and isfinite(channel) for channel in tint)
              and tint[3] == 1.0, f"Invalid flash RGBA {tint}")
    check(tints[-1] == [1.0] * 4 and all(tints[0][channel] > 1.0 for channel in range(3)),
          "Flash did not fall from above white to white")
    for early, late in zip(tints, tints[1:]):
        check(all(early[channel] > late[channel] >= 1.0 for channel in range(3)),
              f"Flash did not strictly fade from {early} to {late}")
    check(len(meadow) >= 8 and all(f["image"].startswith("held-death-") and f["pose"] == ["death", "up", 0]
                                  and f["hp"] == 0 for f in meadow[-8:]), "Missing held death")


def player_screen(frame):
    return tuple(size / 2 + feet - camera for size, feet, camera in zip(SIZE, frame["feet"], frame["camera"]))


def verify_rendered_flash(early, late, folder):
    check(all(early[key] == late[key] for key in ("camera", "feet", "pose")),
          "Rendered flash needs matched player framing and hurt poses")
    x, y = map(round, player_screen(early))
    torso = (x - 12, y - 48, x + 12, y - 12)
    with Image.open(folder / early["image"]) as bright, Image.open(folder / late["image"]) as fading:
        bright_pixels = bright.convert("RGB").crop(torso).get_flattened_data()
        fading_pixels = fading.convert("RGB").crop(torso).get_flattened_data()
    brighter = sum(a[0] >= b[0] + 8 and a[1] >= b[1] and a[2] >= b[2]
                   for a, b in zip(bright_pixels, fading_pixels))
    check(brighter >= 12, f"{folder.name}: flash did not visibly brighten the matching hurt pose")


def compare_captures(evidence):
    before, after = (read_trace(evidence, revision, renderer) for revision, renderer in RENDERERS.items())
    check(before == after, "Capture traces differ in ticks, pose, player state or camera")
    shop = after[:len(SHOP_FRAMES)]
    check([f["image"] for f in shop] == [name + ".png" for name in SHOP_FRAMES], "Missing Workshop flow frames")
    for frame, state in zip(shop, SHOP_FRAMES.values()):
        check((frame["zone"], frame["outfit"], frame["unlocked"]) == state, f"Wrong flow state in {frame['image']}")
    for index in (6, 9):
        check(shop[index]["camera"] == shop[0]["camera"] and shop[index]["feet"] == shop[0]["feet"],
              "Orrin's room framing changed after equipping or continuing")
    meadow = after[len(shop):]
    check_motion(meadow)
    hurt = [frame for frame in meadow if frame["image"].startswith("hurt-")]
    for revision in RENDERERS:
        verify_rendered_flash(hurt[0], hurt[3], evidence / revision)
    for frame in after:
        images = []
        for revision in RENDERERS:
            with Image.open(evidence / revision / frame["image"]) as image:
                check(image.size == SIZE, f"Wrong image dimensions for {frame['image']}")
                images.append(image.convert("RGB"))
        x, y = player_screen(frame)
        unobstructed = frame["image"] not in MERCHANT_UI and frame["tint"] == [1.0] * 4
        if unobstructed and frame["outfit"] == "workshop" and frame["pose"][0] in ("idle", "walk"):
            cx, cy = round(x), round(y)
            belt = images[1].crop((cx - 14, cy - 32, cx + 14, cy - 12))
            check(connected_steel(belt), f"Workshop tool obscured in native {frame['image']}")
        bounds = ImageChops.difference(*images).getbbox()
        check(bool(bounds) == (frame["outfit"] == "workshop"), f"Unexpected visible difference in {frame['image']}")
        if bounds:
            left, top, right, bottom = bounds
            check(x - 88 <= left <= right <= x + 88 and y - 112 <= top <= bottom <= y + 32,
                  f"Difference outside the player area in {frame['image']}: {bounds}")
    print(f"{len(after)} matched native frames per revision")


def sidecars():
    return {Path(str(source) + suffix): source for suffix, sources in ((".import", ASSETS), (".uid", (DRIVER,)))
            for source in sources}


def sync_metadata(imported, tree):
    separate(imported, tree, TOOLS.parent)
    generated = {}
    for sidecar, relative in sidecars().items():
        source = regular(tree, relative)
        check(regular(imported, relative).read_bytes() == source.read_bytes(), f"Source changed: {relative}")
        metadata = regular(imported, sidecar).read_bytes()
        portable = metadata.decode()
        if sidecar.suffix == ".import":
            for field in ('type="CompressedTexture2D"', 'compress/mode=0', 'mipmaps/generate=false',
                          f'source_file="res://{relative}"'):
                check(field in portable, f"Invalid {sidecar}: {field}")
            check(re.search(r'^uid="uid://[a-z0-9]+"$', portable, re.M), f"Missing texture UID in {sidecar}")
        else:
            check(re.fullmatch(r"uid://[a-z0-9]+", portable.strip()), f"Invalid script UID in {sidecar}")
        if (tree / sidecar).exists():
            check(regular(tree, sidecar).read_bytes() == metadata, f"Pinned metadata differs for {sidecar}")
        else:
            generated[sidecar] = metadata
    for sidecar, metadata in generated.items():
        with (tree / sidecar).open("xb") as target:
            target.write(metadata)
        print(sidecar)


def main():
    actions = {
        "assets": (verify_assets, 2), "stage": (stage_projects, 3), "capture": (capture, 2),
        "compare-captures": (compare_captures, 1), "compare-gut": (compare_gut, 2),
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
