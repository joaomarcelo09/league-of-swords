import argparse
from collections import Counter
from contextlib import redirect_stdout
from io import StringIO
from itertools import product
import json
from math import ceil, floor
from pathlib import Path
import re

from verify_jgt9 import check, read_gut

SUITES = ("world_tiles", "tileset_data", "floor1_layout", "floor1_city_wall", "floor1_grid", "zone_view")
ADDITIONS = {
    ("test/unit/test_world_tiles.gd", "test_native_stonework_cells_are_opaque_and_inside_the_atlas"),
    ("test/unit/test_zone_view.gd", "test_stonework_variants_and_aliases_keep_world_alignment"),
}
LEGACY_FAILURES = {
    "floor1_city_wall": "test_no_spawn_within_three_tiles_of_the_city_wall",
    "floor1_grid": "test_city_keeps_fountain_houses_and_torches",
}
LEGACY_ATLASES = ("floor1_tiles.png", "world_tiles.png")
STONE_CELLS = {(0, 0), (1, 0), (3, 0), (4, 0), (5, 0), (6, 0), (7, 0),
               (2, 1), (3, 1), (4, 1), (2, 3)}
COURT = (5, 1)
SITES = ("hub", "court", "wall-corner", "corridor", "unknown")


def compare_gut(output):
    for suite in (*SUITES, "full"):
        with redirect_stdout(StringIO()):
            before, prior_failures, prior_diagnostics = read_gut(output / f"before-{suite}")
            after, failures, diagnostics = read_gut(output / f"after-{suite}")
        additions = {identity for identity in ADDITIONS if suite == "full" or identity[0].endswith(f"test_{suite}.gd")}
        check(after.keys() == before.keys() | additions, f"{suite}: missing or unexpected test identities")
        for identity, (status, count) in before.items():
            check(after[identity][0] == status, f"{suite}: changed status for {identity}")
            check(count == 0 or after[identity][1] > 0, f"{suite}: no assertions left for {identity}")
        check(all(after[test][0] == "pass" and after[test][1] > 0 for test in additions),
              f"{suite}: new cases did not pass with assertions")
        if suite != "full":
            expected_failures = {LEGACY_FAILURES[suite]} if suite in LEGACY_FAILURES else set()
            check({test for _, test, _ in prior_failures} == expected_failures,
                  f"{suite}: unexpected baseline failure identities")
        check(failures == prior_failures,
              f"{suite}: changed failure assertions. Added {failures - prior_failures}, removed {prior_failures - failures}")
        for kind, expected in prior_diagnostics.items():
            current = diagnostics[kind]
            check(current == expected,
                  f"{suite}: changed {kind}. Added {current - expected}, removed {expected - current}")
        for label, cases, log_diagnostics in (("before", before, prior_diagnostics), ("after", after, diagnostics)):
            passed = sum(status == "pass" for status, _ in cases.values())
            print(f"{label}-{suite}: {passed}/{len(cases)} cases passed")
            for kind, entries in log_diagnostics.items():
                print(f"{label}-{suite}: {sum(entries.values())} {kind}")
        for script, test in sorted({(script, test) for script, test, _ in failures}):
            print(f"{suite}: retained {script} {test}")


def tile_box(cell, size):
    x, y = cell
    return x * size, y * size, (x + 1) * size, (y + 1) * size


def verify_tiles(before, after, generated):
    from PIL import Image

    before, after = (tree / "assets" / "tiles" for tree in (before, after))
    with Image.open(after / "stonework.png") as image:
        check(image.mode == "RGBA" and image.size == (512, 256), "Invalid native atlas dimensions or format")
        native = image.copy()
    used = STONE_CELLS | {COURT}
    for cell in product(range(8), range(4)):
        tile = native.crop(tile_box(cell, 64))
        if cell in used:
            check(tile.getchannel("A").getextrema() == (255, 255), f"Nonopaque stonework at {cell}")
            legacy = tile.resize((32, 32), Image.Resampling.NEAREST)
            check(legacy.resize((64, 64), Image.Resampling.NEAREST).tobytes() != tile.tobytes(),
                  f"Stonework at {cell} lacks native pixel detail")
        else:
            check(not any(tile.tobytes()), f"Unexpected art outside assigned cells at {cell}")
    for name in LEGACY_ATLASES:
        with Image.open(before / name) as baseline, Image.open(after / name) as candidate:
            check(baseline.size == candidate.size == (256, 224), f"{name}: legacy geometry changed")
            changed = set()
            for cell in product(range(8), range(7)):
                box = tile_box(cell, 32)
                original = baseline.crop(box).tobytes()
                current = candidate.crop(box).tobytes()
                if original != current:
                    changed.add(cell)
                if cell in STONE_CELLS:
                    tile = native.crop(tile_box(cell, 64))
                    sampled = bytes(value for y in range(1, 64, 2) for x in range(1, 64, 2)
                                    for value in tile.getpixel((x, y)))
                    check(current == sampled, f"{name}: incorrect legacy sample at {cell}")
            check(changed == STONE_CELLS, f"{name}: unexpected changed cells {changed ^ STONE_CELLS}")
            check(baseline.crop(tile_box((3, 3), 32)).tobytes() == candidate.crop(tile_box((3, 3), 32)).tobytes(),
                  f"{name}: road art changed")
    for name in (*LEGACY_ATLASES, "stonework.png"):
        with Image.open(generated / name) as expected, Image.open(after / name) as candidate:
            check(expected.size == candidate.size and expected.mode == candidate.mode
                  and expected.tobytes() == candidate.tobytes(), f"{name}: regenerated pixels differ")
    for name in ("routes.png", "meadow.png", "foliage.png", "road_edges.svg"):
        check((before / name).read_bytes() == (after / name).read_bytes(), f"Unrelated asset changed: {name}")
    print("Exact legacy cell changes, native source pixels, road pixels and unrelated terrain verified.")


def verify_captures(output):
    from PIL import Image, ImageChops

    region = (544, 272, 736, 448)

    def frame_image(directory, frame):
        with Image.open(directory / frame["image"]) as image:
            check(image.size == (1280, 720), (directory.name, frame["image"], image.size))
            return image.convert("RGB")

    for mode in ("configured", "fallback"):
        before, after = (output / f"{revision}-{mode}" for revision in ("before", "after"))
        trace_path = before / "trace.json"
        check(trace_path.read_bytes() == (after / "trace.json").read_bytes(), f"{mode}: tick, camera or player traces differ")
        trace = json.loads(trace_path.read_text())
        check(trace["size"] == [1280, 720] and trace["tick_hz"] == 30, mode)
        frames = trace["frames"]
        for suffix in (".log", "-import.log", "-check.log"):
            warnings = [Counter(re.findall(r"^\s*(WARNING:[^\n]+)", (output / (directory.name + suffix)).read_text(), re.M))
                        for directory in (before, after)]
            check(warnings[0] == warnings[1], (mode, suffix, warnings[1] - warnings[0], warnings[0] - warnings[1]))
        check(len(frames) == len(SITES) * 94 and all(frame["zoom"] == 1.0 for frame in frames), mode)
        for directory in (before, after):
            check({p.name for p in directory.glob("*.png")} == {frame["image"] for frame in frames}, directory)
            records = json.loads((directory / "ground.json").read_text())
            check(records.keys() == set(SITES), directory)
            check(records["unknown"]["coord"] == [3, 0], (directory, "fallback coordinate"))
            px = 64 if directory == after else 32
            atlas = "res://assets/tiles/stonework.png" if directory == after else trace["atlas"]
            check(all(record["source_px"] == px and record["atlas"] == atlas for record in records.values()), directory)
        for site in SITES:
            sequence = [frame for frame in frames if frame["site"] == site]
            walk = [frame for frame in sequence if frame["sequence"] == "walk"]
            check([frame["tick"] for frame in walk] == list(range(0, 151, 3)), (mode, site))
            check(walk[0]["player"] != walk[-1]["player"] and walk[0]["camera"] != walk[-1]["camera"], (mode, site))
            check(any(frame["pose"][0] == "walk" for frame in walk), (mode, site, "no walking pose"))
            pan = [frame for frame in sequence if frame["sequence"] != "walk"]
            check(len(pan) == 43 and pan[0]["sequence"] == "pan-reference", (mode, site))
            old = frame_image(before, pan[0]).crop(region)
            new = frame_image(after, pan[0]).crop(region)
            check(ImageChops.difference(old, new).getbbox(), (mode, site, "no changed art in landmark crop"))
            for directory in (before, after):
                for frame in walk:
                    frame_image(directory, frame)
                reference = frame_image(directory, pan[0])
                ties = Counter()
                for frame in pan:
                    delta = [a - b for a, b in zip(frame["camera"], pan[0]["camera"])]
                    image = frame_image(directory, frame).crop(region)
                    check((0, 255, 255) not in image.getdata(), (directory, frame["image"], "uncovered seam"))

                    def matches(dx, dy):
                        shifted = tuple(value + (dx if index % 2 == 0 else dy) for index, value in enumerate(region))
                        return ImageChops.difference(image, reference.crop(shifted)).getbbox() is None

                    if any(abs(d - floor(d) - 0.5) < 0.00001 for d in delta):
                        shifts = product(*(sorted({floor(d), ceil(d)}) for d in delta))
                        ties["whole-pixel match" if any(matches(dx, dy) for dx, dy in shifts) else "mixed sampling"] += 1
                    else:
                        check(matches(*(floor(d + 0.5) for d in delta)), (directory, frame["image"], delta))
                check(sum(ties.values()) == 12, (directory, site, ties))
                print(f"{directory.name}/{site}: {len(walk)} motion frames, 31 integer/non-tie pans, 12 tie pans {dict(ties)}")


def main():
    parser = argparse.ArgumentParser()
    modes = parser.add_subparsers(dest="mode", required=True)
    tiles = modes.add_parser("tiles")
    for arg in ("before", "after", "generated"):
        tiles.add_argument(arg, type=Path)
    for mode in ("gut", "captures"):
        modes.add_parser(mode).add_argument("output", type=Path)
    args = parser.parse_args()
    if args.mode == "tiles":
        verify_tiles(args.before, args.after, args.generated)
    elif args.mode == "gut":
        compare_gut(args.output)
    else:
        verify_captures(args.output)


if __name__ == "__main__":
    main()
