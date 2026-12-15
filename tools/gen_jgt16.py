import argparse
import json
from pathlib import Path

from PIL import Image

from gen_jgt1 import Canvas, ROOT


DESIGN = Path("assets/characters/player_design")
OUT = DESIGN / "wayfarer/candidate"
MANIFESTS = {
    "locomotion": "staged_locomotion/jgt2/frames.json",
    "action": "staged_action/jgt5/frames.json",
    "death": "staged_death/jgt5/frames.json",
}
SIZE = 128
INK = "#1c2228"
WOOL_DARK = "#2c3b3b"
WOOL = "#415753"
WOOL_LIGHT = "#566d62"
LEATHER_DARK = "#3b302b"
LEATHER = "#77543f"
LEATHER_LIGHT = "#a77a52"
BRASS = "#d3ac6e"
SCARF_DARK = "#874a30"
SCARF = "#bb6f3d"
SCARF_LIGHT = "#df9655"
CANVAS_DARK = "#555145"
CANVAS = "#82775b"
CANVAS_LIGHT = "#ad9a72"


class Garment:
    def __init__(self, mask, direction, fallen):
        self.left, self.top, right, bottom = mask.getbbox()
        self.canvas = Canvas(right - self.left, bottom - self.top)
        self.mask = mask.crop((self.left, self.top, right, bottom))
        self.direction = direction
        self.fallen = fallen

    def point(self, x, y):
        u, v = x / 32, y / 40
        if self.direction == "west":
            u = 1 - u
        if self.fallen:
            u, v = (v, 1 - u) if self.direction in ("south", "west") else (1 - v, u)
        return round(u * self.canvas.width), round(v * self.canvas.height)

    def rect(self, x, y, width, height, color):
        self.poly(color, (x, y), (x + width, y), (x + width, y + height), (x, y + height))

    def poly(self, color, *points):
        self.canvas.poly(color, *(self.point(x, y) for x, y in points))

    def paste(self, atlas, x, y):
        image = Image.frombytes("RGBA", self.mask.size, bytes(self.canvas.pixels))
        atlas.paste(image, (x + self.left, y + self.top), self.mask)


def jacket(cloth, direction):
    cloth.rect(0, 0, 32, 40, INK)
    cloth.poly(WOOL_DARK, (1, 2), (31, 2), (29, 21), (31, 37), (17, 40), (2, 38), (4, 24))
    cloth.poly(WOOL, (3, 3), (28, 3), (25, 16), (28, 28), (22, 36), (6, 37), (8, 25))
    cloth.poly(WOOL_LIGHT, (5, 6), (14, 9), (12, 21), (7, 26), (8, 18))
    cloth.poly(INK, (1, 30), (15, 33), (30, 29), (31, 35), (17, 37), (1, 35))
    cloth.poly(LEATHER, (2, 31), (15, 34), (29, 31), (29, 33), (16, 36), (3, 34))
    if direction == "north":
        bedroll(cloth)
    else:
        travel_kit(cloth, direction)


def bedroll(cloth):
    cloth.poly(INK, (3, 11), (9, 7), (24, 8), (28, 11), (29, 24), (25, 29), (6, 27), (3, 23))
    cloth.poly(CANVAS_DARK, (5, 12), (10, 9), (24, 10), (27, 13), (27, 24), (24, 27), (7, 25), (5, 21))
    cloth.poly(CANVAS, (7, 12), (11, 10), (23, 11), (25, 14), (23, 21), (7, 20))
    cloth.poly(CANVAS_LIGHT, (8, 13), (11, 11), (23, 12), (24, 15), (9, 15))
    cloth.poly(LEATHER_DARK, (10, 8), (14, 8), (13, 26), (9, 26))
    cloth.poly(LEATHER_DARK, (21, 8), (25, 9), (24, 28), (20, 28))
    cloth.rect(10, 16, 3, 3, BRASS)
    cloth.rect(21, 17, 3, 3, BRASS)
    cloth.poly(SCARF_DARK, (8, 3), (23, 3), (23, 7), (14, 10), (9, 7))
    cloth.poly(SCARF, (9, 3), (22, 3), (21, 6), (14, 8), (10, 6))


def travel_kit(cloth, direction):
    side = direction != "south"
    if side:
        cloth.poly(INK, (3, 17), (13, 18), (16, 25), (14, 33), (4, 32), (2, 28))
        cloth.poly(CANVAS, (4, 19), (12, 20), (14, 26), (12, 31), (5, 30), (4, 27))
        cloth.poly(CANVAS_LIGHT, (5, 20), (11, 21), (13, 24), (5, 24))
    cloth.poly(LEATHER_DARK, (9, 4), (15, 4), (26, 28), (28, 32), (22, 34), (19, 28))
    cloth.poly(LEATHER_LIGHT, (11, 7), (14, 7), (25, 29), (23, 30), (20, 26))
    cloth.poly(LEATHER_DARK, (15, 17), (20, 15), (23, 21), (18, 23))
    cloth.poly(BRASS, (16, 17), (19, 16), (21, 20), (18, 21))
    cloth.rect(18, 18, 2, 2, LEATHER_DARK)
    scarf_tip = 26 if side else 21
    cloth.poly(SCARF_DARK, (4, 4), (27, 3), (29, 9), (22, 13), (scarf_tip, 19), (16, 17), (14, 13), (7, 11))
    cloth.poly(SCARF, (6, 5), (26, 4), (27, 8), (20, 12), (scarf_tip - 2, 16), (17, 15), (15, 10), (8, 9))
    cloth.poly(SCARF_LIGHT, (7, 5), (24, 5), (22, 7), (15, 9), (9, 7))


def breeches(cloth):
    cloth.rect(0, 0, 32, 40, INK)
    cloth.poly("#344047", (2, 3), (29, 3), (30, 33), (19, 37), (15, 22), (11, 36), (2, 34))
    cloth.poly("#48565a", (4, 8), (12, 12), (11, 22), (4, 27))
    cloth.poly("#48565a", (19, 9), (27, 7), (27, 22), (21, 25))
    cloth.poly(LEATHER_DARK, (3, 25), (11, 24), (10, 31), (3, 32))
    cloth.poly(LEATHER, (4, 25), (10, 25), (9, 28), (4, 29))
    cloth.poly(LEATHER_DARK, (21, 25), (28, 24), (28, 32), (23, 33))
    cloth.poly(LEATHER, (22, 26), (27, 25), (27, 28), (23, 29))


def render_group(manifest, output):
    metadata = json.loads(manifest.read_text())
    for slot in ("tee", "pants"):
        fit = Image.open(manifest.parent / metadata["sheets"][slot]).getchannel("A")
        atlas = Image.new("RGBA", fit.size)
        for direction, actions in metadata["directions"].items():
            for action, frames in actions.items():
                for frame in frames:
                    x, y = (cell * SIZE for cell in frame["cell"])
                    mask = fit.crop((x, y, x + SIZE, y + SIZE))
                    garment = Garment(mask, direction, action == "death")
                    if slot == "tee":
                        jacket(garment, direction)
                    else:
                        breeches(garment)
                    garment.paste(atlas, x, y)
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
