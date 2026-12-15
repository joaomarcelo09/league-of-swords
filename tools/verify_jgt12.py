import argparse
from pathlib import Path
import json

from PIL import Image, ImageChops

from verify_jgt9 import check, read_gut

SUITES = (
    "floor1_houses", "floor1_shops", "floor1_workshop_street", "world_tiles",
    "chunk_save_resume", "zone_view", "full",
)
ADDITIONS = {
    ("test/unit/test_floor1_houses.gd", "test_assembled_architecture_seams_across_chunks"),
    ("test/unit/test_world_tiles.gd", "test_native_architecture_modules_and_legacy_samples"),
}
TAVI_ROUTE = ("test/unit/test_chunk_save_resume.gd", "test_tavi_house_route_and_legacy_positions")
ATLASES = ("floor1_tiles.png", "world_tiles.png")
NATIVE = "architecture.png"
SITES = ("red-house", "slate-house", "workshop-street", "standalone", "tavi-approach")


def compare_gut(output):
    for suite in SUITES:
        before, prior_failures, prior_diagnostics = read_gut(output / f"before-{suite}")
        after, failures, diagnostics = read_gut(output / f"after-{suite}")
        additions = {case for case in ADDITIONS if suite == "full" or case[0].endswith(f"test_{suite}.gd")}
        check(after.keys() == before.keys() | additions, f"{suite}: changed case identities")
        for case, (status, assertions) in before.items():
            check(after[case][0] == status, f"{suite}: changed status for {case}")
            check(assertions == 0 or after[case][1] > 0, f"{suite}: lost assertions for {case}")
        for case in additions:
            check(after[case][0] == "pass" and after[case][1] > 0, f"{suite}: {case} did not pass with assertions")
        if suite in ("chunk_save_resume", "full"):
            check(TAVI_ROUTE in after and after[TAVI_ROUTE][0] == "pass" and after[TAVI_ROUTE][1] > 0,
                  f"{suite}: Tavi's repeated travel and legacy resume route did not pass")
        check(failures == prior_failures,
              f"{suite}: changed failure assertions. Added {failures - prior_failures}, removed {prior_failures - failures}")
        for kind, entries in prior_diagnostics.items():
            check(diagnostics[kind] == entries,
                  f"{suite}: changed {kind}. Added {diagnostics[kind] - entries}, removed {entries - diagnostics[kind]}")
        if suite == "full":
            passed = sum(status == "pass" for status, _ in before.values())
            check((passed, len(before)) == (1206, 1228), "Full run did not match the verified JGT-11 case totals")
            counts = tuple(sum(entries.values()) for entries in prior_diagnostics.values())
            check(counts == (238, 197),
                  "Full baseline did not match the verified diagnostics and marker totals")
        for script, test in sorted({(script, test) for script, test, _ in failures}):
            print(f"{suite}: retained {script} {test}")


def cell_box(cell, size):
    x, y = cell
    return x * size, y * size, (x + 1) * size, (y + 1) * size


def verify_tiles(before, after, generated):
    tileset = Path("data/tilesets/floor1.json")
    check((after / tileset).read_bytes() == (before / tileset).read_bytes(), "Floor 1 mapping changed")
    decor = json.loads((after / tileset).read_text())["decor"]
    architecture = {
        tuple(cell) for role, cell in decor.items()
        if role == "house" or role.startswith(("house_", "shop_"))
    }
    check(len(architecture) == 28, "Architecture module set is incomplete")
    assets = Path("assets/tiles")
    candidate = after / assets
    for name in (*ATLASES, NATIVE):
        check((candidate / name).read_bytes() == (generated / name).read_bytes(), f"{name}: differs from regeneration")
    for name in ("foliage.png", "routes.png", "stonework.png", "smith_cues.svg", "apothecary_cues.svg",
                 "watchkeeper_cues.svg", "cartographer_cues.svg"):
        check((candidate / name).read_bytes() == (before / assets / name).read_bytes(), f"{name}: out-of-scope change")
    with Image.open(candidate / NATIVE) as image:
        native = image.convert("RGBA")
    check(native.size == (512, 448), "Expected a 64px native architecture grid")
    for name in ATLASES:
        with Image.open(before / assets / name) as base, Image.open(candidate / name) as current:
            check(base.size == current.size == (256, 224), f"{name}: legacy dimensions changed")
            for y in range(7):
                for x in range(8):
                    cell = (x, y)
                    old = base.crop(cell_box(cell, 32)).convert("RGBA")
                    new = current.crop(cell_box(cell, 32)).convert("RGBA")
                    art = native.crop(cell_box(cell, 64))
                    if cell not in architecture:
                        check(old.tobytes() == new.tobytes() and not art.getbbox(), f"{name} {cell}: unrelated pixels changed")
                        continue
                    check(old.tobytes() != new.tobytes(), f"{name} {cell}: architecture module was not redrawn")
                    expected = art.resize((32, 32), Image.Resampling.NEAREST)
                    for corner in ((0, 0), (0, 31), (31, 0), (31, 31)):
                        expected.putpixel(corner, (0, 0, 0, 0))
                    check(expected.tobytes() == new.tobytes(), f"{name} {cell}: incorrect native sample")
        print(f"{name}: all 28 architecture cells redrawn and all other cells preserved")


def normalized_trace(path):
    trace = json.loads((path / "trace.json").read_text())
    atlas = trace.pop("atlas")
    check(trace["size"] == [1280, 720] and trace["tick_hz"] == 30, f"{path}: unexpected size or tick rate")
    frames = trace["frames"]
    expected = [(site, 0) for site in SITES[:-1]] + [(SITES[-1], tick) for tick in range(0, 61, 3)]
    check([(frame["site"], frame["tick"]) for frame in frames] == expected, f"{path}: incomplete capture")
    check(all(frame["zoom"] == 1 for frame in frames), f"{path}: unexpected zoom")
    approach = frames[len(SITES) - 1:]
    check(approach[0]["player"] == [62.5, 61.5], f"{path}: incorrect approach start")
    x, y = approach[-1]["player"]
    check(abs(x - 62.5) < 0.05 and abs(y - 58.5) < 0.05, f"{path}: hero is not in front of Tavi's door")
    check(len({tuple(frame["player"]) for frame in approach}) > 3, f"{path}: hero did not walk")
    return atlas, trace


def compare_captures(output):
    traces = []
    for mode, atlas_name in zip(("configured", "legacy"), ATLASES):
        before, after = (output / f"{revision}-{mode}" for revision in ("before", "after"))
        for folder in (before, after):
            atlas, trace = normalized_trace(folder)
            check(atlas == f"res://assets/tiles/{atlas_name}", f"{folder}: unexpected atlas")
            traces.append(trace)
        for frame in traces[-1]["frames"]:
            name = frame["image"]
            with Image.open(before / name) as old, Image.open(after / name) as new:
                check(old.size == new.size == (1280, 720), f"{mode}/{name}: unexpected dimensions")
                crop = (320, 200, 960, 520)
                delta = ImageChops.difference(old.crop(crop).convert("RGB"), new.crop(crop).convert("RGB"))
                check(delta.getbbox() is not None, f"{mode}/{name}: no visible changes around the building")
        print(f"{mode}: {len(traces[-1]['frames'])} native pairs with visible changes")
    check(all(trace == traces[0] for trace in traces), "Capture framing, simulation or poses changed between runs")


def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("gut", "captures"):
        commands.add_parser(name).add_argument("output", type=Path)
    tiles = commands.add_parser("tiles")
    for name in ("before", "after", "generated"):
        tiles.add_argument(name, type=Path)
    args = parser.parse_args()
    if args.command == "gut":
        compare_gut(args.output)
    elif args.command == "tiles":
        verify_tiles(args.before, args.after, args.generated)
    else:
        compare_captures(args.output)


if __name__ == "__main__":
    main()
