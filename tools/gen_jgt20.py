import argparse
from functools import lru_cache
import json
from math import hypot
from pathlib import Path

from PIL import Image, ImageDraw

from gen_jgt1 import Canvas, ROOT
from gen_jgt19 import ATLAS_SIZE, COLUMNS, DESIGN, MANIFESTS, SIZE


OUT = DESIGN / "weapons"
BLADES = {
    "default": (0.94, "#202a35", "#637889", "#aabac2", "#e7e9d7", "#a57749",
                ((7, -4), (77, -4), (100, 0), (77, 4), (7, 4))),
    "iron_sword": (1.06, "#222833", "#747e8e", "#b3c5cf", "#edf4ef", "#7c7065",
                   ((7, -6), (81, -6), (100, -2), (94, 2), (81, 5), (7, 5))),
    "training_sword": (0.82, "#39251d", "#875232", "#b7834e", "#e4bb76", "#cec19a",
                       ((7, -5), (82, -6), (96, -4), (100, -1), (98, 3), (87, 6), (7, 5))),
    "stalker_fang": (0.88, "#242438", "#4f566f", "#9e82a3", "#e3c9e2", "#647e72",
                     ((7, -3), (46, -4), (73, -9), (100, -12), (91, -5), (75, 2), (53, 5), (7, 4))),
    "wardens_edge": (1.12, "#26313a", "#507276", "#8ebfc1", "#e3f8d7", "#e1ac59",
                     ((7, -3), (20, -7), (70, -7), (86, -5), (100, 0), (86, 5), (70, 7), (20, 7), (7, 3))),
    "ruin_sword": (1.0, "#29252e", "#595361", "#92877c", "#c9ac8a", "#aa6344",
                   ((7, -6), (49, -6), (53, -3), (61, -6), (83, -7), (96, -5), (100, -2),
                    (86, 6), (76, 5), (71, 2), (65, 6), (7, 6))),
}
GUARDS = {
    "default": ((3, -8), (7, -8), (9, -4), (9, 4), (7, 8), (3, 8)),
    "iron_sword": ((1, -10), (4, -11), (9, -6), (9, 6), (4, 11), (1, 10), (4, 5), (4, -5)),
    "training_sword": ((2, -8), (8, -8), (8, 8), (2, 8)),
    "stalker_fang": ((0, -10), (4, -9), (8, -4), (9, 5), (6, 9), (2, 10), (4, 4), (4, -4)),
    "wardens_edge": ((2, -7), (9, -12), (12, -10), (9, -4), (9, 4), (12, 10), (9, 12), (2, 7)),
    "ruin_sword": ((2, -9), (7, -10), (10, -5), (8, 5), (5, 10), (2, 8)),
}
BAR_CLEARANCE = (40, 14, 89, 28)
PADDING = 16


def authored_poses(source):
    manifests = {group: json.loads((source / DESIGN / path).read_text()) for group, path in MANIFESTS.items()}
    for group, manifest in manifests.items():
        for direction, actions in manifest["directions"].items():
            ready = manifests["action"]["directions"][direction]["recovery"][-1]
            ready_axis = tuple(tip - grip for tip, grip in zip(ready["sword_tip"], ready["grip"]))
            for action, frames in actions.items():
                for index, pose in enumerate(frames):
                    col, row = pose["cell"]
                    axis = ready_axis
                    if "sword_tip" in pose:
                        axis = tuple(tip - grip for tip, grip in zip(pose["sword_tip"], pose["grip"]))
                    yield group, direction, action, index, (COLUMNS[group] + col, row), pose, axis


def draw_weapon(name, grip, axis, length):
    _, ink, shade, edge, shine, trim, silhouette = BLADES[name]
    dx, dy = (coord / hypot(*axis) for coord in axis)
    across = 1 if dx >= 0 else -1
    gx, gy = grip
    image = Image.new("RGBA", (SIZE + 2 * PADDING,) * 2)
    draw = ImageDraw.Draw(image)

    def polygon(color, points):
        draw.polygon([(round(gx + dx * u - dy * v * across) + PADDING,
                       round(gy + dy * u + dx * v * across) + PADDING) for u, v in points], fill=color)

    blade = [(7 + (length - 7) * (u - 7) / 93, v) for u, v in silhouette]
    tip_cross = blade[max(range(len(blade)), key=lambda index: blade[index][0])][1]
    polygon(ink, blade)
    polygon(shade, [
        (7 + (u - 7) * (length - 9) / (length - 7), v * 0.69) for u, v in blade
    ])
    polygon(edge, ((8, -2), (length * 0.49, -2), (length - 3, tip_cross + 1),
                   (length * 0.52, 0), (8, 1)))
    polygon(shine, ((10, -2), (length * 0.48, -2), (length * 0.68, tip_cross * 0.46), (10, -1)))
    if name == "training_sword":
        polygon(shade, ((length * 0.47, 2), (length * 0.79, 1), (length * 0.87, 3), (length * 0.54, 3)))
    elif name == "wardens_edge":
        polygon(shine, ((13, 2), (17, 1), (20, 3), (17, 5)))
    elif name == "ruin_sword":
        polygon(trim, ((10, 2), (length * 0.37, 2), (length * 0.48, 4), (10, 4)))
    polygon(ink, ((-10, -3), (-7, -4), (6, -3), (6, 3), (-7, 4), (-10, 3)))
    polygon(trim, ((-9, -2), (-6, -2), (-6, 2), (-9, 2)))
    polygon(shade, ((-5, -2), (5, -2), (5, 2), (-5, 2)))
    polygon(ink, GUARDS[name])
    guard_half = 6 if name in ("iron_sword", "wardens_edge") else 5
    polygon(trim, ((5, -guard_half), (7, -guard_half), (7, guard_half), (5, guard_half)))
    return image


@lru_cache(maxsize=None)
def fitted_weapon(name, grip, axis):
    ratio = BLADES[name][0]
    length = min(round(hypot(*axis) * ratio), 65)
    for fitted in range(length, 15, -1):
        art = draw_weapon(name, grip, axis, fitted)
        alpha = art.getchannel("A")
        left, top, right, bottom = alpha.getbbox()
        if min(left, top) < PADDING + 3 or max(right, bottom) > PADDING + SIZE - 3:
            continue
        clearance = tuple(coord + PADDING for coord in BAR_CLEARANCE)
        if alpha.crop(clearance).getbbox():
            continue
        return art.crop((PADDING, PADDING, PADDING + SIZE, PADDING + SIZE))
    raise ValueError(f"No blade fits {name} at {grip} along {axis}")


def generate(source, destination):
    atlases = {name: Image.new("RGBA", ATLAS_SIZE) for name in BLADES}
    for _, _, _, _, (col, row), pose, axis in authored_poses(source):
        for name, atlas in atlases.items():
            art = fitted_weapon(name, tuple(pose["grip"]), axis)
            atlas.paste(art, (col * SIZE, row * SIZE))
    destination.mkdir(parents=True, exist_ok=True)
    for name, atlas in atlases.items():
        canvas = Canvas(*atlas.size)
        canvas.pixels[:] = atlas.tobytes()
        canvas.write(destination / f"{name}.png")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, default=ROOT)
    parser.add_argument("--out", type=Path, default=ROOT / OUT)
    args = parser.parse_args()
    generate(args.source, args.out)


if __name__ == "__main__":
    main()
