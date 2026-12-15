import json
from pathlib import Path
import sys

from PIL import Image, ImageChops


SIZE = (1280, 720)
DIRECTIONS = {"south", "north", "east", "west"}
MODES = ("baseline", "a", "b")


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def read_manifests(output):
    manifests = {}
    for mode in MODES:
        data = json.loads((output / mode / "manifest.json").read_text())
        require(data.pop("mode") == mode, f"Wrong manifest for {mode}")
        heights = data.pop("standing_heights")
        require(set(heights) == DIRECTIONS, f"{mode} lacks a standing measurement")
        if mode in ("a", "b"):
            target = 44 if mode == "a" else 55
            for facing, measurement in heights.items():
                require(
                    measurement == {"source_rows": 88, "bottom": 120, "screen_px": target},
                    f"{mode}/{facing} has unexpected standing measurement {measurement}",
                )
        require(data["viewport"] == list(SIZE) and data["zoom"] == 1 and data["tile_px"] == 32,
                f"{mode} changed native framing")
        manifests[mode] = data
    require(manifests["baseline"] == manifests["a"] == manifests["b"], "Capture traces differ")
    return manifests["a"]


def pair_frames(output, manifest):
    seen = {}
    stills = manifest["stills"]
    for row in manifest["frames"]:
        facing, tick = row["direction"], row["tick"]
        ticks = seen.setdefault(facing, [])
        require(tick == len(ticks), f"Missing or out-of-order tick in {facing}")
        ticks.append(tick)
        x, y = row["player_screen"]
        require(abs(x - 640) <= 1 and abs(y - 360) <= 1, f"Camera did not follow {facing}/{tick}")
        filename = f"{tick:03}.png"
        frames = {}
        for mode in MODES:
            with Image.open(output / mode / facing / filename) as image:
                require(image.size == SIZE, f"{mode}/{facing}/{filename} was resized")
                frames[mode] = image.convert("RGB")
        difference = ImageChops.difference(frames["a"], frames["b"]).getbbox()
        require(difference is not None, f"Missing scale difference in {facing}/{filename}")
        left, top, right, bottom = difference
        require(left >= x - 42 and right <= x + 42 and top >= y - 76 and bottom <= y + 6,
                f"Unexpected non-hero difference in {facing}/{filename}")
        pair = Image.new("RGB", (SIZE[0] * 2, SIZE[1]))
        pair.paste(frames["a"], (0, 0))
        pair.paste(frames["b"], (SIZE[0], 0))
        folder = output / "ab" / facing
        folder.mkdir(parents=True, exist_ok=True)
        pair.save(folder / filename)
        for name, still_tick in stills.items():
            if still_tick == tick:
                save_still(output / "ab" / "stills" / facing, name, pair)
                for mode, frame in frames.items():
                    save_still(output / mode / "stills" / facing, name, frame)
    require(set(seen) == DIRECTIONS and all(len(ticks) == 54 for ticks in seen.values()),
            "Expected all 54 consecutive ticks in each of the four facings")


def save_still(folder, name, image):
    folder.mkdir(parents=True, exist_ok=True)
    image.save(folder / f"{name}.png")


if __name__ == "__main__":
    output_dir = Path(sys.argv[1])
    pair_frames(output_dir, read_manifests(output_dir))
    print(f"Verified and paired 216 native frames and 20 named stills in {output_dir}")
