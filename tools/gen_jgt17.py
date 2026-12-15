import argparse
import json
from pathlib import Path

from PIL import Image

from gen_jgt1 import Canvas, ROOT, SKIN_DARK
from gen_jgt5 import DEATH


DESIGN = Path("assets/characters/player_design")
OUT = DESIGN / "workshop/candidate"
MANIFESTS = {
    "locomotion": "staged_locomotion/jgt2/frames.json",
    "action": "staged_action/jgt5/frames.json",
    "death": "staged_death/jgt5/frames.json",
}
SIZE = 128
INK = "#201b20"
TWILL_DARK = "#323039"
TWILL = "#46424a"
TWILL_LIGHT = "#5a555a"
HIDE_DARK = "#4a2c29"
HIDE = "#834d37"
HIDE_LIGHT = "#aa6848"
HEM = "#c48b61"
BRASS = "#dbac70"
STEEL = "#707d8a"
STEEL_LIGHT = "#b2bfca"
NECK = (*bytes.fromhex(SKIN_DARK[1:]), 255)


def torso(canvas, direction):
    def panel(color, *points):
        canvas.poly(color, *((64 + x, 61 + y) for x, y in points))

    panel(TWILL_DARK, (-11, 3), (11, 3), (11, 23), (12, 32), (-12, 32), (-10, 20))
    panel(TWILL, (-10, 6), (-4, 5), (0, 11), (7, 6), (10, 8), (7, 21), (-9, 23))
    if direction == "north":
        panel(HIDE_DARK, (-10, 6), (-6, 5), (9, 24), (5, 27))
        panel(HIDE_LIGHT, (-9, 7), (-7, 6), (7, 24), (6, 25))
        panel(HIDE_DARK, (6, 5), (10, 6), (-4, 25), (-9, 29), (-10, 25))
        panel(HIDE, (7, 6), (9, 7), (-5, 26), (-8, 27), (-8, 25))
        panel(BRASS, (-2, 15), (1, 14), (3, 17), (0, 19), (-2, 18))
        panel(HIDE_DARK, (-12, 26), (12, 25), (12, 31), (-12, 32))
        panel(HIDE, (-11, 27), (11, 26), (11, 28), (-11, 30))
    else:
        bib(canvas, direction)
    tool(canvas, direction)


def bib(canvas, direction):
    profile = direction in ("east", "west")
    side = -1 if direction == "west" else 1
    shift = 3 if profile else 0

    def panel(color, *points):
        canvas.poly(color, *((64 + side * (x + shift), 61 + y) for x, y in points))

    panel(HIDE_DARK, (-10, 5), (-6, 4), (-2, 11), (-5, 14))
    panel(HIDE_LIGHT, (-9, 6), (-7, 5), (-3, 12), (-5, 12))
    if not profile:
        panel(HIDE_DARK, (6, 4), (10, 5), (5, 14), (3, 11))
    panel(HIDE_DARK, (-6, 10), (6, 10), (7, 22), (11, 31), (3, 34), (-10, 32), (-8, 23))
    panel(HIDE, (-5, 11), (5, 12), (5, 23), (9, 30), (3, 33), (-8, 31), (-6, 22))
    panel(HIDE_LIGHT, (-4, 12), (4, 12), (4, 15), (-2, 16), (-3, 24), (-6, 26))
    panel(HIDE_DARK, (-3, 20), (5, 20), (6, 27), (3, 30), (-3, 28))
    panel(HIDE_LIGHT, (-3, 20), (5, 20), (5, 22), (-3, 22))
    panel(BRASS, (-5, 12), (-3, 12), (-3, 14), (-5, 14))
    for y in (19, 23, 27):
        x = -5 if y < 27 else -7
        panel(HEM, (x, y), (x + 1, y), (x + 1, y + 2), (x, y + 2))


def waist(canvas, direction):
    side = -1 if direction == "west" else 1

    def panel(color, *points):
        canvas.poly(color, *((64 + side * x, 88 + y) for x, y in points))

    panel(TWILL_DARK, (-11, 2), (11, 2), (12, 8), (8, 12), (3, 11), (0, 8), (-5, 12), (-10, 11), (-12, 8))
    panel(TWILL_LIGHT, (-10, 7), (-6, 8), (-4, 10), (-9, 10))
    if direction == "south":
        panel(HIDE_DARK, (-10, 3), (10, 3), (10, 9), (7, 13), (3, 11), (0, 8), (-4, 12), (-9, 11))
        panel(HIDE, (-8, 4), (-1, 4), (-2, 9), (-5, 11), (-8, 10))
        panel(HIDE_LIGHT, (1, 4), (8, 4), (9, 8), (7, 12), (4, 10))
        panel(HEM, (7, 9), (9, 8), (8, 10), (6, 11))
    elif direction != "north":
        panel(HIDE_DARK, (0, 3), (12, 3), (11, 10), (7, 13), (2, 10))
        panel(HIDE, (2, 4), (11, 4), (10, 9), (7, 12), (4, 10))
        panel(HEM, (8, 10), (10, 8), (11, 8), (9, 11))


def tool(canvas, direction):
    side = -1 if direction == "west" else 1
    x = 1 if direction == "south" else -1
    y = 24 if direction == "north" else 23

    def panel(color, *points):
        canvas.poly(color, *((64 + side * (x + px), 61 + y + py) for px, py in points))

    panel(INK, (-6, -2), (-3, -3), (2, -2), (5, -3), (6, -1), (6, 3),
          (3, 4), (2, 3), (2, 8), (-2, 9), (-3, 3), (-6, 3))
    panel(HIDE_LIGHT, (-2, 2), (0, 2), (1, 7), (-1, 8))
    panel(HIDE_DARK, (-4, 6), (3, 5), (3, 7), (-4, 8))
    panel(HEM, (-3, 6), (2, 5), (2, 6), (-3, 7))
    panel(STEEL, (-5, -1), (-3, -2), (2, -1), (5, -2), (5, 2), (3, 3), (1, 2), (-5, 2))
    panel(STEEL_LIGHT, (-5, -1), (-3, -2), (2, -1), (4, -1), (4, 1), (-5, 1))


def fit_garment(original, design, direction, action, slot):
    ink = Image.frombytes("RGBA", original.size, bytes(design.pixels))
    fitted = Image.new("RGBA", original.size)
    origin = (64, 61) if slot == "tee" else (64, 88)
    if action == "death":
        side, shoulder, _, _, hip, _, _, _ = DEATH[direction]
        destination = shoulder if slot == "tee" else hip
        pivot = (64, origin[1] + 4)
        if side == 1:
            ink = ink.transpose(Image.Transpose.ROTATE_270)
            origin = (SIZE - 1 - pivot[1], pivot[0])
        else:
            ink = ink.transpose(Image.Transpose.ROTATE_90)
            origin = (pivot[1], SIZE - 1 - pivot[0])
    else:
        _, top, _, _ = original.getbbox()
        left, _, right, _ = original.crop((0, top, SIZE, top + 1)).getbbox()
        destination = ((left + right) // 2, top)
    fitted.paste(ink, (destination[0] - origin[0], destination[1] - origin[1]))
    return fitted


def render_group(manifest, output):
    metadata = json.loads(manifest.read_text())
    for slot, draw in (("tee", torso), ("pants", waist)):
        with Image.open(manifest.parent / metadata["sheets"][slot]) as source:
            atlas = Image.new("RGBA", source.size)
            for direction, actions in metadata["directions"].items():
                design = Canvas(SIZE, SIZE)
                draw(design, direction)
                for action, frames in actions.items():
                    for frame in frames:
                        x, y = (cell * SIZE for cell in frame["cell"])
                        original = source.crop((x, y, x + SIZE, y + SIZE))
                        ink = fit_garment(original, design, direction, action, slot)
                        art = Image.new("RGBA", original.size, INK)
                        art.alpha_composite(ink)
                        if slot == "tee":
                            neck = Image.frombytes("L", original.size, bytes(
                                255 if pixel == NECK else 0 for pixel in original.get_flattened_data()
                            ))
                            art.paste(original, mask=neck)
                        art.putalpha(original.getchannel("A"))
                        atlas.paste(art, (x, y), art.getchannel("A"))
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
