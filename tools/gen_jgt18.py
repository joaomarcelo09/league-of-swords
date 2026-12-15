import argparse
import json
from pathlib import Path

from PIL import Image

from gen_jgt1 import Canvas, ROOT
from gen_jgt17 import DESIGN, MANIFESTS, NECK, SIZE, fit_garment


OUT = DESIGN / "surveyor/candidate"
INK = "#22232d"
CLOTH_DARK = "#303746"
CLOTH = "#3d4d60"
CLOTH_LIGHT = "#536377"
LEATHER_DARK = "#473039"
LEATHER = "#77473b"
LEATHER_LIGHT = "#a3684e"
GOLD = "#dca654"
HEM = "#b77b47"
PAPER = "#f2d79e"
PAPER_SHADE = "#c69c70"
DIAL = "#486d84"
NEEDLE = "#94d5d6"


def panel_at(canvas, x, y, side=1):
    def panel(color, *points):
        canvas.poly(color, *((x + side * px, y + py) for px, py in points))

    return panel


def map_case(panel):
    panel(INK, (-9, 9), (7, 8), (10, 11), (9, 23), (6, 26), (-8, 25), (-10, 21))
    panel(LEATHER_DARK, (-8, 10), (7, 9), (9, 12), (8, 23), (6, 25), (-7, 24), (-9, 20))
    panel(LEATHER, (-8, 11), (7, 10), (8, 12), (7, 22), (5, 24), (-7, 22))
    panel(PAPER_SHADE, (-6, 11), (5, 10), (6, 12), (5, 17), (0, 16), (-5, 19))
    panel(PAPER, (-6, 11), (5, 10), (5, 12), (-1, 13), (-4, 16), (-5, 16))
    panel(LEATHER_LIGHT, (-8, 19), (0, 17), (7, 18), (7, 20), (0, 19), (-7, 21))
    panel(GOLD, (-1, 18), (2, 18), (2, 21), (-1, 21))


def compass(panel, x, y):
    panel(INK, (x - 5, y - 2), (x - 2, y - 5), (x + 2, y - 5), (x + 5, y - 2),
          (x + 5, y + 2), (x + 2, y + 5), (x - 2, y + 5), (x - 5, y + 2))
    panel(HEM, (x - 4, y - 2), (x - 2, y - 4), (x + 2, y - 4), (x + 4, y - 2),
          (x + 4, y + 2), (x + 2, y + 4), (x - 2, y + 4), (x - 4, y + 2))
    panel(GOLD, (x - 4, y - 2), (x - 2, y - 4), (x + 2, y - 4), (x + 3, y - 3), (x - 3, y))
    panel(DIAL, (x - 3, y - 1), (x - 1, y - 3), (x + 2, y - 3), (x + 3, y - 1),
          (x + 3, y + 2), (x + 1, y + 3), (x - 2, y + 3), (x - 3, y + 1))
    panel(NEEDLE, (x + 1, y - 3), (x + 1, y), (x - 1, y + 2), (x - 1, y - 1))


def torso(canvas, direction, action):
    side = -1 if direction == "west" else 1
    panel = panel_at(canvas, 64, 61, side)
    panel(CLOTH_DARK, (-11, 2), (11, 2), (10, 22), (12, 34), (-12, 34), (-10, 21))
    panel(CLOTH, (-10, 4), (-5, 3), (1, 9), (8, 4), (10, 9), (7, 22), (8, 28), (-9, 29), (-8, 17))
    panel(CLOTH_LIGHT, (-10, 5), (-5, 4), (-1, 8), (-5, 12), (-9, 13))
    panel(LEATHER_DARK, (-10, 27), (10, 25), (11, 31), (-11, 33))
    panel(HEM, (-10, 28), (10, 26), (10, 27), (-10, 30))
    if direction == "north":
        panel(LEATHER_DARK, (-10, 4), (-6, 3), (-3, 14), (-8, 16))
        panel(LEATHER_LIGHT, (6, 4), (9, 5), (7, 14), (4, 14))
        map_case(panel)
        return
    panel(LEATHER_DARK, (-10, 5), (-6, 4), (8, 23), (10, 29), (6, 29), (-2, 17))
    panel(LEATHER_LIGHT, (-9, 6), (-7, 5), (7, 24), (7, 26), (-1, 15))
    panel(GOLD, (-10, 6), (-6, 5), (-3, 8), (-4, 10), (-8, 9))
    if direction == "south":
        x, y = (-7, 25) if action == "death" else (2, 18)
        compass(panel, x, y)
    else:
        map_case(panel_at(canvas, 64 - 4 * side, 66, side))
        compass(panel, 4, 15)


def waist(canvas, direction, _action):
    side = -1 if direction == "west" else 1
    panel = panel_at(canvas, 64, 88, side)
    panel(CLOTH_DARK, (-12, 1), (12, 1), (12, 8), (8, 12), (4, 11), (0, 8), (-5, 12), (-11, 10))
    panel(CLOTH, (-11, 4), (-3, 4), (-3, 8), (-6, 11), (-10, 9))
    panel(CLOTH_LIGHT, (4, 6), (9, 5), (11, 7), (9, 9), (5, 10))
    panel(LEATHER_DARK, (-11, 1), (11, 1), (11, 5), (2, 6), (-11, 5))
    panel(LEATHER, (-10, 2), (10, 2), (10, 3), (-10, 4))
    panel(HEM, (-9, 4), (-7, 4), (-6, 7), (-8, 8))


def render_group(manifest, output):
    metadata = json.loads(manifest.read_text())
    for slot, draw in (("tee", torso), ("pants", waist)):
        with Image.open(manifest.parent / metadata["sheets"][slot]) as source:
            atlas = Image.new("RGBA", source.size)
            for direction, actions in metadata["directions"].items():
                for action, frames in actions.items():
                    design = Canvas(SIZE, SIZE)
                    draw(design, direction, action)
                    for frame in frames:
                        x, y = (cell * SIZE for cell in frame["cell"])
                        original = source.crop((x, y, x + SIZE, y + SIZE))
                        ink = fit_garment(original, design, direction, action, slot)
                        ink = Image.alpha_composite(Image.new("RGBA", original.size, INK), ink)
                        if slot == "tee":
                            neck = Image.frombytes("L", original.size, bytes(
                                255 if pixel == NECK else 0 for pixel in original.get_flattened_data()
                            ))
                            ink.paste(original, mask=neck)
                        ink.putalpha(original.getchannel("A"))
                        atlas.paste(ink, (x, y), ink.getchannel("A"))
        canvas = Canvas(*atlas.size)
        canvas.pixels[:] = atlas.tobytes()
        canvas.write(output / f"{slot}.png")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, default=ROOT)
    parser.add_argument("--out", type=Path, default=ROOT / OUT)
    args = parser.parse_args()
    for group, relative in MANIFESTS.items():
        output = args.out / group
        output.mkdir(parents=True, exist_ok=True)
        render_group(args.source / DESIGN / relative, output)


if __name__ == "__main__":
    main()
