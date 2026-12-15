import argparse
import json
from pathlib import Path

from PIL import Image

from gen_jgt1 import Canvas, ROOT
from gen_jgt17 import DESIGN, MANIFESTS, NECK, SIZE, fit_garment


OUT = DESIGN / "armor"
COLUMNS = {"locomotion": 0, "action": 13, "death": 24}
ATLAS_SIZE = (25 * SIZE, 4 * SIZE)
DETAILS = {
    "wayfarer": {"874a30", "bb6f3d", "df9655", "555145", "82775b", "ad9a72", "d3ac6e", "3b302b", "a77a52"},
    "workshop": {"aa6848", "c48b61", "dbac70", "707d8a", "b2bfca"},
    "surveyor": {"473039", "77473b", "a3684e", "dca654", "b77b47", "f2d79e", "c69c70", "486d84", "94d5d6"},
}


def leather(panel, direction):
    panel("#382522", (-13, 5), (-7, 3), (-2, 10), (4, 10), (8, 3), (13, 5),
          (10, 14), (11, 26), (7, 29), (-9, 28), (-11, 24), (-10, 13))
    panel("#754331", (-11, 6), (-7, 5), (-4, 13), (5, 13), (9, 5), (11, 6),
          (8, 15), (9, 25), (6, 27), (-8, 26), (-9, 24), (-8, 13))
    panel("#aa6a45", (-10, 6), (-7, 6), (-4, 14), (-5, 19), (-8, 20), (-8, 13))
    panel("#9b5438", (5, 15), (8, 13), (7, 22), (8, 25), (4, 26))
    if direction == "north":
        panel("#552e27", (-2, 13), (0, 12), (1, 26), (-2, 26))
    else:
        panel("#532e26", (-2, 13), (1, 12), (1, 27), (-2, 26))
        for y in (16, 22):
            panel("#d99a65", (-3, y), (3, y - 1), (3, y + 1), (-3, y + 2))
    panel("#bf845c", (-8, 24), (-5, 25), (1, 25), (6, 24), (6, 25), (1, 26), (-7, 26))


def trail(panel, direction):
    panel("#252d24", (-14, 5), (-7, 3), (-1, 8), (6, 3), (14, 5), (10, 15),
          (13, 29), (8, 34), (1, 31), (-10, 34), (-13, 29), (-10, 16))
    panel("#4b5b33", (-12, 6), (-7, 5), (-1, 10), (6, 5), (12, 6), (8, 16),
          (11, 29), (8, 32), (1, 29), (-10, 32), (-11, 28), (-8, 16))
    panel("#78864d", (-10, 7), (-6, 6), (-1, 11), (-5, 14), (-7, 23), (-10, 26), (-8, 15))
    panel("#8b7548", (-9, 28), (-4, 26), (3, 27), (10, 26), (10, 28), (3, 29), (-8, 30))
    if direction == "north":
        panel("#34432f", (-6, 16), (-1, 19), (7, 15), (6, 21), (-1, 24), (-7, 21))
        panel("#a7a269", (-5, 16), (-1, 18), (6, 15), (6, 16), (-1, 20), (-5, 18))
    else:
        panel("#34432f", (-6, 17), (4, 15), (7, 18), (5, 25), (-5, 24))
        panel("#a7a269", (-6, 17), (4, 15), (6, 17), (0, 20), (-5, 19))
        panel("#d1b477", (-1, 19), (1, 19), (1, 21), (-1, 21))


def reinforced(panel, direction):
    panel("#2b2430", (-15, 5), (-7, 3), (0, 8), (7, 3), (15, 5), (13, 13),
          (10, 16), (11, 29), (7, 31), (-9, 31), (-12, 28), (-10, 17), (-14, 12))
    panel("#634050", (-13, 6), (-7, 5), (0, 10), (7, 5), (13, 6), (11, 12),
          (8, 16), (9, 28), (6, 29), (-8, 29), (-10, 27), (-8, 17), (-12, 12))
    panel("#b17771", (-12, 6), (-7, 6), (-4, 8), (-9, 11), (-12, 10))
    panel("#967566", (7, 6), (12, 7), (11, 10), (7, 10), (4, 9))
    for y in (13, 20):
        panel("#422f43", (-8, y), (1, y - 2), (8, y), (7, y + 5), (0, y + 7), (-8, y + 5))
        panel("#875b66", (-7, y + 1), (1, y - 1), (7, y + 1), (6, y + 3), (0, y + 4), (-7, y + 4))
        rivet = -3 if direction == "north" else 3
        for x in (rivet - 5, rivet + 1):
            panel("#e0b07f", (x, y + 2), (x + 1, y + 2), (x + 1, y + 3), (x, y + 3))


def iron(panel, direction):
    panel("#212831", (-16, 4), (-9, 2), (-3, 7), (3, 7), (9, 2), (16, 4), (16, 10),
          (12, 15), (11, 26), (14, 31), (10, 35), (-10, 35), (-14, 31), (-11, 26), (-12, 15), (-16, 11))
    panel("#5b7080", (-14, 5), (-9, 4), (-3, 9), (3, 9), (9, 4), (14, 5), (14, 10),
          (10, 14), (9, 24), (5, 28), (-6, 27), (-9, 24), (-10, 14), (-14, 10))
    panel("#a2b4bb", (-13, 5), (-9, 4), (-4, 8), (-8, 10), (-13, 9))
    panel("#879da8", (9, 4), (13, 5), (13, 8), (7, 9), (5, 8))
    if direction == "north":
        panel("#3f505f", (-8, 13), (-3, 15), (1, 12), (8, 13), (6, 22), (1, 25), (-6, 22))
        panel("#9aaeb9", (-7, 14), (-3, 16), (1, 13), (3, 14), (0, 17), (-3, 18), (-7, 16))
    else:
        panel("#a2b4bb", (-8, 13), (0, 10), (8, 12), (6, 15), (-2, 16), (-5, 21), (-8, 19))
        panel("#d1dcd8", (-7, 13), (-1, 11), (4, 12), (0, 14), (-6, 15))
        panel("#384a5a", (3, 16), (8, 14), (7, 22), (2, 25), (-6, 24), (0, 21))
    panel("#899da6", (-10, 26), (-5, 28), (5, 28), (10, 25), (11, 28), (5, 31), (-7, 31), (-11, 29))
    panel("#536676", (-11, 31), (-6, 32), (6, 32), (11, 30), (10, 33), (-8, 33))


ARMOR = {"leather_vest": leather, "trail_vest": trail, "reinforced_vest": reinforced, "iron_plate": iron}


def draw_armor(draw, source, direction, action):
    canvas = Canvas(SIZE, SIZE)
    side = -1 if direction == "west" else 1
    bias = 1 if direction in ("east", "west") else 0

    def panel(color, *points):
        canvas.poly(color, *((64 + side * (x + bias), 61 + y) for x, y in points))

    draw(panel, direction)
    fitted = fit_garment(source, canvas, direction, action, "tee")
    fitted.putalpha(Image.frombytes("L", source.size, bytes(
        alpha if pixel[3] and pixel != NECK else 0
        for pixel, alpha in zip(source.get_flattened_data(), fitted.getchannel("A").get_flattened_data())
    )))
    return fitted


def copy_detail(source, palette):
    detail = Image.new("RGBA", source.size)
    detail.putdata([pixel if pixel in palette else (0, 0, 0, 0) for pixel in source.get_flattened_data()])
    return detail


def read_png(path):
    with Image.open(path) as image:
        return image.convert("RGBA")


def render_group(source, group, manifest, atlases):
    metadata = json.loads(manifest.read_text())
    tee = read_png(manifest.parent / metadata["sheets"]["tee"])
    outfits = {name: read_png(source / DESIGN / name / "candidate" / group / "tee.png") for name in DETAILS}
    palettes = {name: {(*bytes.fromhex(color), 255) for color in colors} for name, colors in DETAILS.items()}
    for direction, actions in metadata["directions"].items():
        for action, frames in actions.items():
            for frame in frames:
                col, row = frame["cell"]
                x, y = col * SIZE, row * SIZE
                box = (x, y, x + SIZE, y + SIZE)
                target = ((COLUMNS[group] + col) * SIZE, y)
                original = tee.crop(box)
                for name, draw in ARMOR.items():
                    overlay = draw_armor(draw, original, direction, action)
                    atlases[name].paste(overlay, target, overlay.getchannel("A"))
                for name, palette in palettes.items():
                    atlases[name].paste(copy_detail(outfits[name].crop(box), palette), target)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, default=ROOT)
    parser.add_argument("--out", type=Path, default=ROOT / OUT)
    args = parser.parse_args()
    atlases = {name: Image.new("RGBA", ATLAS_SIZE) for name in (*ARMOR, *DETAILS)}
    for group, relative in MANIFESTS.items():
        render_group(args.source, group, args.source / DESIGN / relative, atlases)
    args.out.mkdir(parents=True, exist_ok=True)
    for name, atlas in atlases.items():
        canvas = Canvas(*atlas.size)
        canvas.pixels[:] = atlas.tobytes()
        canvas.write(args.out / f"{name}.png")


if __name__ == "__main__":
    main()
