import argparse
import hashlib
import json
import os
from pathlib import Path
import random
import re
import shutil
import subprocess
import tempfile

from PIL import Image, ImageChops, ImageDraw

from gen_world_tiles import Canvas, DEFAULT_SEED, draw_joined_tower
from verify_jgt9 import check, read_gut
from verify_jgt10 import stage_jgt10

BASE = "5dde198aa6dad81c6348cb6156622c28c3d70149"
ASSETS = Path("assets/tiles")
TILESET = Path("data/tilesets/floor1.json")
ATLASES = ("floor1_tiles.png", "world_tiles.png")
NATIVE = "landmark_props.png"
PROP_CELLS = {(x, 2) for x in range(2, 8)} | {(0, 3), (1, 3), (4, 3)}
TOWER_CELLS = {(x, y + 4) for y, inset in enumerate((2, 1, 0, 0, 1, 2)) for x in range(inset, 6 - inset)}
FOUNTAIN_CELLS = {(x, y) for x in (6, 7) for y in (4, 5)}
SUITES = (
    "world_tiles", "floor1_boss_gate", "floor1_northern_landmark", "floor1_supply_lane",
    "floor1_southeast_court", "floor1_hub_roads", "floor1_grid", "zone_view", "floor1_ruin",
    "floor1_western_circuit", "entity_draw_order", "floor1_houses", "full",
)
ADDITIONS = {
    "world_tiles": ("test_landmark_props_keep_native_silhouettes_and_legacy_samples",
                    "test_fountain_quadrants_join_and_isolated_landmarks_have_their_own_cells"),
    "floor1_boss_gate": ("test_gate_threshold_and_both_posts_stay_on_their_ground_cells",),
    "floor1_hub_roads": ("test_tower_modules_join_across_four_live_chunks_and_reload",),
    "floor1_grid": ("test_all_114_placed_landmarks_and_props_have_exact_visible_cells",),
}
SITES = {
    "town-fountain": [(93, 60), (94, 60), (93, 61), (94, 61)],
    "tower": [(95, 62), (96, 62), (95, 64), (96, 64)],
    "supply-lane": [(50, 59), (64, 59)],
    "southeast-court": [(142, 91)],
    "rubble": [(225, 17), (233, 17), (225, 21), (233, 21)],
    "boss-gate": [(x, 127) for x in range(161, 173)],
    "classic-fountain": [(8, 7), (9, 7), (8, 8), (9, 8)],
    "classic-arena": [(42, 30)],
    "isolated": [(1, 1), (3, 1)],
}
MOVING = {"tower", "supply-lane", "southeast-court", "boss-gate"}
STREAMING = ("tower-full", "tower-partial", "tower-unloaded", "tower-reloaded")
LOAD_ERROR = re.compile(r"Parse Error|Failed to (?:load|compile) script|(?:SCRIPT |SHADER )?ERROR:|WARNING:")
XVFB_VSYNC_WARNING = "WARNING: Could not set V-Sync mode, as changing V-Sync mode is not supported by the graphics driver."


def compare_gut(output, *, suites=SUITES, added_cases=ADDITIONS, baseline_totals=(1208, 1230)):
    for suite in suites:
        before, old_failures, old_diagnostics = read_gut(output / f"before-{suite}")
        after, failures, diagnostics = read_gut(output / f"after-{suite}")
        additions = {(f"test/unit/test_{name}.gd", case)
                     for name, cases in added_cases.items() if suite in (name, "full") for case in cases}
        check(after.keys() == before.keys() | additions, f"{suite}: changed test identities")
        for case, (status, assertions) in before.items():
            check(after[case][0] == status, f"{suite}: changed status for {case}")
            check(assertions == 0 or after[case][1] > 0, f"{suite}: lost assertions for {case}")
        for case in additions:
            check(after[case][0] == "pass" and after[case][1] > 0, f"{suite}: {case} did not pass with assertions")
        check(failures == old_failures,
              f"{suite}: added failures {failures - old_failures}, removed failures {old_failures - failures}")
        for kind, entries in old_diagnostics.items():
            check(entries == diagnostics[kind],
                  f"{suite}: added {kind} {diagnostics[kind] - entries}, removed {entries - diagnostics[kind]}")
        if suite == "full":
            passed = sum(status == "pass" for status, _ in before.values())
            check((passed, len(before)) == baseline_totals, "Unexpected full baseline totals")
            check(tuple(sum(entries.values()) for entries in old_diagnostics.values()) == (238, 197),
                  "Unexpected full baseline diagnostic totals")
        for script, case in sorted({(script, case) for script, case, _ in old_failures}):
            print(f"{suite}: retained {script} {case}")


def box(cell, size):
    x, y = cell
    return x * size, y * size, (x + 1) * size, (y + 1) * size


def rgba_image(path):
    with Image.open(path) as image:
        return image.convert("RGBA")


def verify_tower(native):
    size = (384, 384)
    assembled = Image.new("RGBA", size)
    check(len(TOWER_CELLS) == 24, "Expected the 24 tower modules")
    for x, y in TOWER_CELLS:
        assembled.paste(native.crop(box((x, y), 64)), (x * 64, (y - 4) * 64))
    source = Canvas(*size)
    draw_joined_tower(source, random.Random(DEFAULT_SEED))
    check(assembled.tobytes() == bytes(source.data),
          "Reassembled tower differs from the complete pre-pack RGBA artwork")

    alpha = assembled.getchannel("A")
    opaque = alpha.point(lambda value: 255 if value >= 128 else 0)
    bounds = opaque.getbbox()
    check(bounds is not None, "Tower has no structural pixels")
    row = opaque.crop((bounds[0], bounds[1], bounds[2], bounds[1] + 1))
    first_x = bounds[0] + row.tobytes().index(255)
    ImageDraw.floodfill(opaque, (first_x, bounds[1]), 128)
    check(opaque.getextrema()[1] == 128, "Tower has disconnected pixels at alpha >= 128")
    return alpha


def verify_tiles(before, after, generated):
    check((after / TILESET).read_bytes() == (before / TILESET).read_bytes(), "Floor 1 atlas mappings changed")
    zones = Path("data/zones/floor1")
    check({p.relative_to(before) for p in (before / zones).rglob("*") if p.is_file()} ==
          {p.relative_to(after) for p in (after / zones).rglob("*") if p.is_file()}, "Floor 1 map inventory changed")
    for path in (before / zones).rglob("*"):
        if path.is_file():
            check(path.read_bytes() == (after / path.relative_to(before)).read_bytes(), f"{path.name} changed")
    for path in (before / ASSETS).iterdir():
        if path.is_file() and path.name not in ATLASES:
            check(path.read_bytes() == (after / ASSETS / path.name).read_bytes(), f"{path.name}: unrelated asset changed")
    for name in (*ATLASES, NATIVE):
        check((after / ASSETS / name).read_bytes() == (generated / name).read_bytes(),
              f"{name}: committed PNG differs from regeneration")
    native = rgba_image(after / ASSETS / NATIVE)
    check(native.size == (512, 640), "Expected the native 64 px atlas")
    for y in range(10):
        for x in range(8):
            cell = (x, y)
            populated = native.crop(box(cell, 64)).getchannel("A").getbbox() is not None
            check(populated == (cell in PROP_CELLS | TOWER_CELLS | FOUNTAIN_CELLS), f"Unexpected native module at {cell}")
    for name in ATLASES:
        old, new = (rgba_image(tree / ASSETS / name) for tree in (before, after))
        check(old.size == new.size == (256, 224), f"{name}: legacy dimensions changed")
        for y in range(7):
            for x in range(8):
                cell = (x, y)
                prior, current = (image.crop(box(cell, 32)).tobytes() for image in (old, new))
                if cell in PROP_CELLS:
                    art = native.crop(box(cell, 64)).resize((32, 32), Image.Resampling.NEAREST)
                    check(prior != current == art.tobytes(), f"{name}: incorrect redrawn sample at {cell}")
                else:
                    check(prior == current, f"{name}: unrelated pixels changed at {cell}")
        print(f"{name}: nine redrawn cells and all unrelated pixels preserved")
    tower = verify_tower(native)
    fountain = native.crop((384, 256, 512, 384)).getchannel("A")
    for name, alpha, seam in (("tower", tower, 192), ("fountain", fountain, 64)):
        horizontal = sum(alpha.getpixel((x, seam - 1)) == alpha.getpixel((x, seam)) == 255
                         for x in range(alpha.width))
        vertical = sum(alpha.getpixel((seam - 1, y)) == alpha.getpixel((seam, y)) == 255
                       for y in range(alpha.height))
        check(horizontal > 60 and vertical > 26, f"{name}: missing continuous opaque crossings")
    print("Native tower and basin modules join across both axes")


def trace_for(folder, atlas):
    trace = json.loads((folder / "trace.json").read_text())
    check(trace.pop("atlas") == f"res://assets/tiles/{atlas}", f"{folder}: wrong base atlas")
    check(trace["size"] == [1280, 720] and trace["tick_hz"] == 30, f"{folder}: wrong size or tick rate")
    expected = []
    for site in SITES:
        expected.extend((site, tick) for tick in (range(0, 61, 6) if site in MOVING else (0,)))
        if site == "tower":
            expected.extend((phase, 60) for phase in STREAMING)
    frames = trace["frames"]
    check([(frame["site"], frame["tick"]) for frame in frames] == expected, f"{folder}: incomplete frame sequence")
    check(all(frame["zoom"] == 1 for frame in frames), f"{folder}: unexpected zoom")
    for site in MOVING:
        motion = [frame for frame in frames if frame["site"] == site]
        check(len({tuple(frame["player"]) for frame in motion}) >= 3, f"{folder}: hero did not move at {site}")
    motion = [frame for frame in frames if frame["site"] == "tower"]
    for axis, seam in enumerate((96 * 32, 64 * 32)):
        check(motion[0]["camera"][axis] < seam < motion[-1]["camera"][axis], f"{folder}: camera missed tower seam")
    stages = {frame["site"]: frame for frame in frames if frame["site"] in STREAMING}
    check(stages["tower-partial"]["chunks"] == ["floor1_x2_y1"], f"{folder}: partial view did not isolate NW")
    check(stages["tower-unloaded"]["chunks"] == ["floor1_x6_y2"], f"{folder}: tower chunks did not unload")
    check(stages["tower-full"]["chunks"] == stages["tower-reloaded"]["chunks"], f"{folder}: reload changed chunk set")
    return trace


def screen_box(frame, cell):
    x = round(cell[0] * 32 - frame["camera"][0] + 640)
    y = round(cell[1] * 32 - frame["camera"][1] + 360)
    return x, y, x + 32, y + 32


def compare_captures(output):
    traces = []
    for mode, atlas in zip(("configured", "fallback"), ATLASES):
        before, after = (output / f"{revision}-{mode}" for revision in ("before", "after"))
        for folder in (before, after):
            traces.append(trace_for(folder, atlas))
        montage = Image.new("RGB", (1280, 200 * (len(SITES) + 4)), (29, 32, 38))
        labels = ImageDraw.Draw(montage)
        row = 0
        for frame in traces[-1]["frames"]:
            name, site = frame["image"], frame["site"]
            old, new = (rgba_image(folder / name).convert("RGB") for folder in (before, after))
            check(old.size == new.size == (1280, 720), f"{mode}/{name}: wrong size")
            cells = SITES.get(site, SITES["tower"])
            if site == "tower-partial":
                cells = [(95, 62)]
            if site == "tower-unloaded":
                check(old.tobytes() == new.tobytes(), f"{mode}/{name}: stale tower art after unloading")
            else:
                for cell in cells:
                    region = screen_box(frame, cell)
                    delta = ImageChops.difference(old.crop(region), new.crop(region))
                    check(delta.getbbox() is not None, f"{mode}/{name}: no visible change at {cell}")
            if frame["tick"] == 0 or site in STREAMING:
                labels.text((10, row * 200 + 3), f"{site}   Before / After", fill="white")
                for x, image in ((0, old), (640, new)):
                    preview = image.resize((640, 360), Image.Resampling.NEAREST)
                    montage.paste(preview.crop((0, 90, 640, 270)), (x, row * 200 + 20))
                row += 1
        for folder in (before, after):
            initial = rgba_image(folder / "tower-full-060.png")
            reloaded = rgba_image(folder / "tower-reloaded-060.png")
            check(initial.tobytes() == reloaded.tobytes(), f"{folder}: reloading changed the full frame")
            frame = next(frame for frame in traces[-1]["frames"] if frame["site"] == "tower-full")
            partial = rgba_image(folder / "tower-partial-060.png")
            region = screen_box(frame, (95, 62))
            check(initial.crop(region).tobytes() == partial.crop(region).tobytes(), f"{folder}: NW module changed on partial load")
        montage.save(output / f"comparison-{mode}.png")
        print(f"{mode}: {len(traces[-1]['frames'])} paired frames with matching framing and streaming")
    check(all(trace == traces[0] for trace in traces), "Simulation, camera, streaming or hero pose changed")


def child_env(folder):
    return {**os.environ, "XDG_DATA_HOME": str(folder / "user"),
            "XDG_CONFIG_HOME": str(folder / "config"), "XDG_CACHE_HOME": str(folder / "cache")}


def run(command, project, log, timeout, allow_failure=False, *, allow_xvfb_vsync_warning=False):
    with log.open("wb") as stream:
        status = subprocess.run(command, cwd=project, env=child_env(project.parent),
                                stdout=stream, stderr=subprocess.STDOUT, timeout=timeout).returncode
    if not allow_failure:
        check(status == 0, f"See {log} for failure or diagnostics")
        for line in log.read_text().split("\n"):
            if allow_xvfb_vsync_warning and line == XVFB_VSYNC_WARNING:
                continue
            check(not LOAD_ERROR.search(line), f"See {log} for failure or diagnostics")
    return status


def snapshot(tree, project, candidate):
    stage_jgt10(tree, project)
    if candidate:
        for relative in (ASSETS / NATIVE, Path("tools/gen_world_tiles.py"), Path("tools/capture_jgt13.gd")):
            source = tree / relative
            check(source.is_file() and source.resolve() == source, f"Expected regular file {relative}")
            shutil.copyfile(source, project / relative)
    for path in (project / ASSETS).glob("*.png"):
        check(path.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"), f"Hydrate LFS asset {path.name} first")


def record_hashes(project, output):
    lines = []
    for path in sorted(project.rglob("*")):
        if path.is_file():
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            lines.append(f"{digest}  {path.relative_to(project)}\n")
    output.write_text("".join(lines))


def verify(before, after, evidence):
    before, after, evidence = before.resolve(strict=True), after.resolve(strict=True), evidence.resolve()
    for tree in (before, after):
        check(evidence != tree and tree not in evidence.parents, "Choose evidence storage outside both checkouts")
    revisions = {name: subprocess.check_output(["git", "-C", str(tree), "rev-parse", "HEAD"], text=True).strip()
                 for name, tree in (("before", before), ("after", after))}
    check(revisions["before"] == BASE, "Incorrect JGT-13 baseline")
    evidence.mkdir()
    (evidence / "revisions.json").write_text(json.dumps(revisions, indent=2) + "\n")
    harness = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
    (evidence / "harness.sha256").write_text(f"{harness}  verify_jgt13.py\n")
    with tempfile.TemporaryDirectory(prefix="scratch-", dir=evidence) as directory:
        scratch = Path(directory)
        base_snapshot, candidate_snapshot = (scratch / phase / "snapshot" for phase in ("before", "after"))
        snapshot(before, base_snapshot, candidate=False)
        snapshot(after, candidate_snapshot, candidate=True)
        for revision, stage in (("before", base_snapshot), ("after", candidate_snapshot)):
            record_hashes(stage, evidence / f"{revision}-inputs.sha256")
        for repetition in (1, 2):
            generated = evidence / f"generated-{repetition}"
            generated.mkdir()
            subprocess.run(["python3", "-B", "tools/gen_world_tiles.py", "--out", str(generated / ATLASES[1]),
                            "--landmark-props-dir", str(generated)], cwd=candidate_snapshot, check=True)
            subprocess.run(["python3", "-B", "tools/gen_world_tiles.py", "--out", str(generated / ATLASES[0]),
                            "--floor1-base", str(base_snapshot / ASSETS / ATLASES[0])], cwd=candidate_snapshot, check=True)
            verify_tiles(base_snapshot, candidate_snapshot, generated)
        for revision, stage in (("before", base_snapshot), ("after", candidate_snapshot)):
            project = scratch / f"{revision}-tests" / "project"
            shutil.copytree(stage, project)
            run(["tools/godot", "--headless", "--audio-driver", "Dummy", "--import"],
                project, evidence / f"{revision}-tests-import.log", 300)
            if revision == "after":
                sidecar = f"{NATIVE}.import"
                shutil.copyfile(project / ASSETS / sidecar, evidence / sidecar)
            for suite in SUITES:
                prefix = evidence / f"{revision}-{suite}"
                select = "" if suite == "full" else f"test_{suite}.gd"
                status = run(["bash", "tools/test.sh", select, "--audio-driver", "Dummy", "-gdisable_colors",
                              f"-gjunit_xml_file={prefix.with_suffix('.xml')}"], project, prefix.with_suffix(".log"), 900, True)
                prefix.with_suffix(".exit").write_text(f"{status}\n")
            shutil.rmtree(project.parent)
        compare_gut(evidence)
        for revision, stage in (("before", base_snapshot), ("after", candidate_snapshot)):
            for mode in ("configured", "fallback"):
                name = f"{revision}-{mode}"
                project = scratch / name / "project"
                shutil.copytree(stage, project)
                if mode == "fallback":
                    tileset = project / TILESET
                    config = json.loads(tileset.read_text())
                    config["atlas"] = f"res://{ASSETS / ATLASES[1]}"
                    tileset.write_text(json.dumps(config, indent=2))
                destination = evidence / name
                destination.mkdir()
                run(["tools/godot", "--headless", "--audio-driver", "Dummy", "--import"],
                    project, evidence / f"{name}-import.log", 300)
                run(["xvfb-run", "-a", "-s", "-screen 0 1600x900x24", "tools/godot", "--audio-driver", "Dummy",
                     "--rendering-method", "gl_compatibility", "--rendering-driver", "opengl3",
                     "--resolution", "1280x720", "--fixed-fps", "30",
                     "--script", str(candidate_snapshot / "tools/capture_jgt13.gd"),
                     "--", str(destination), mode], project, evidence / f"{name}.log", 300,
                    allow_xvfb_vsync_warning=True)
                shutil.rmtree(project.parent)
        compare_captures(evidence)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Verify JGT-13 on isolated Linux snapshots")
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    parser.add_argument("evidence", type=Path)
    args = parser.parse_args()
    verify(args.before, args.after, args.evidence)
