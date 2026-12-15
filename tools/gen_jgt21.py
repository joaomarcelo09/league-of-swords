import argparse
from math import cos, radians, sin
from pathlib import Path

from PIL import Image, ImageDraw

from gen_jgt1 import Canvas, ROOT
from gen_jgt20 import ATLAS_SIZE, BAR_CLEARANCE, OUT, PADDING, SIZE, authored_poses


BOW_ID = "hunting_bow"
NEAREST_SAMPLES = tuple(tuple((8 * pixel + 4 - offset) // 5 for pixel in range(SIZE * 5 // 8))
                        for offset in range(5))
ANGLES = {
    "south": {"idle": (-18,), "walk": (-18, -22, -26, -22, -18, -14, -10, -14),
              "attack": (-28, 34, -38, -83, -106, -89), "recovery": (-69, -40, -18),
              "hurt": (-33,), "skill": (-18,), "death": (-81,)},
    "north": {"idle": (20,), "walk": (20, 16, 11, 16, 20, 24, 28, 24),
              "attack": (34, 58, -8, -44, -75, -67), "recovery": (-42, 5, 20),
              "hurt": (26,), "skill": (20,), "death": (-71,)},
    "east": {"idle": (14,), "walk": (14, 8, 4, 8, 14, 20, 24, 20),
             "attack": (-25, -54, 56, 83, 106, 114), "recovery": (91, 36, 14),
             "hurt": (22,), "skill": (14,), "death": (-85,)},
    "west": {"idle": (-14,), "walk": (-14, -8, -4, -8, -14, -20, -24, -20),
             "attack": (25, 54, -56, -83, -106, -114), "recovery": (-91, -36, -14),
             "hurt": (-22,), "skill": (-14,), "death": (-58,)},
}


def draw_bow(grip, angle, length, depth):
    image = Image.new("RGBA", (SIZE + 2 * PADDING,) * 2)
    draw = ImageDraw.Draw(image)
    angle = radians(angle)
    dx, dy = sin(angle), -cos(angle)

    def points(coords):
        return [(round(grip[0] + u * dx * length - v * dy * depth) + PADDING,
                 round(grip[1] + u * dy * length + v * dx * depth) + PADDING) for u, v in coords]

    def polygon(color, coords):
        draw.polygon(points(coords), fill=color)

    def line(color, coords, width=1):
        draw.line(points(coords), fill=color, width=width, joint="curve")

    line("#a79a81", ((-29, 16), (30, 16)), 4)
    line("#beb092", ((-19, 16), (7, 16)), 2)
    line("#302026", ((-29, 16), (-25, 10), (-22, 7), (-15, 2), (-7, 0), (7, 0),
                     (15, 2), (21, 6), (26, 11), (30, 16)), 5)
    polygon("#302026", ((-31, 16), (-27, 11), (-24, 6), (-17, 0), (-8, -3),
                        (7, -3), (16, -1), (23, 4), (28, 10), (32, 16),
                        (29, 18), (25, 13), (20, 9), (13, 5), (6, 3),
                        (-7, 3), (-14, 5), (-21, 10), (-26, 15), (-29, 18)))
    polygon("#95512e", ((-29, 15), (-24, 8), (-16, 2), (-8, -2), (7, -2), (15, 0),
                        (22, 5), (29, 14), (29, 16), (23, 11), (19, 7), (12, 4),
                        (5, 2), (-6, 2), (-14, 4), (-20, 8), (-26, 14)))
    line("#d08a49", ((-25, 11), (-19, 5), (-12, 1), (-7, 0)))
    line("#db9956", ((8, 0), (15, 2), (21, 6), (25, 10)))
    line("#e4b971", ((-29, 15), (-27, 13)), 2)
    line("#e4b971", ((27, 13), (29, 15)), 2)
    polygon("#3e3430", ((-8, -3), (7, -3), (8, 3), (-8, 3)))
    line("#967454", ((-8, -2), (-9, 2)), 2)
    line("#ae895d", ((7, -2), (8, 2)), 2)
    draw.point(points(((0, 0),))[0], fill="#594438")
    return image


def fitted_bow(grip, direction, action, index):
    angles = ANGLES[direction][action]
    angle = angles[index % len(angles)]
    depth = {"south": -1.0, "north": 1.0, "east": 0.75, "west": -0.75}[direction]
    crop = (PADDING, PADDING, PADDING + SIZE, PADDING + SIZE)
    clearance = tuple(point + PADDING for point in BAR_CLEARANCE)
    for size in (1.0, 0.93, 0.86, 0.79, 0.72, 0.65):
        art = draw_bow(grip, angle, size, depth * size)
        alpha = art.getchannel("A")
        left, top, right, bottom = alpha.getbbox()
        if min(left, top) < PADDING + 3 or max(right, bottom) > PADDING + SIZE - 3:
            continue
        if alpha.crop(clearance).getbbox():
            continue
        return art.crop(crop)
    raise ValueError(f"Bow exceeds pose bounds at {direction}/{action}/{index}: {grip}")


def one_alpha_region(remaining):
    if not remaining:
        return False
    frontier = [remaining.pop()]
    while frontier:
        x, y = frontier.pop()
        neighbors = {(x + dx, y + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)}
        connected = remaining.intersection(neighbors)
        remaining.difference_update(connected)
        frontier.extend(connected)
    return not remaining


def require_connected_alpha(art, pose):
    alpha = art.getchannel("A").tobytes()
    for offset_y, rows in enumerate(NEAREST_SAMPLES):
        for offset_x, columns in enumerate(NEAREST_SAMPLES):
            points = {(x, y) for y, row in enumerate(rows) for x, column in enumerate(columns)
                      if alpha[row * SIZE + column]}
            if not one_alpha_region(points):
                raise ValueError(f"Bow alpha is empty or disconnected in {pose} "
                                 f"at screen offset ({offset_x}/8, {offset_y}/8)")


def generate(source, destination):
    atlas = Image.new("RGBA", ATLAS_SIZE)
    cells = set()
    for _, direction, action, index, (col, row), pose, _ in authored_poses(source):
        art = fitted_bow(tuple(pose["grip"]), direction, action, index)
        require_connected_alpha(art, f"{direction}/{action}/{index}")
        atlas.paste(art, (col * SIZE, row * SIZE))
        cells.add((col, row))
    if len(cells) != 100:
        raise ValueError(f"Expected 100 bow poses, found {len(cells)}")
    destination.mkdir(parents=True, exist_ok=True)
    canvas = Canvas(*atlas.size)
    canvas.pixels[:] = atlas.tobytes()
    canvas.write(destination / f"{BOW_ID}.png")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, default=ROOT)
    parser.add_argument("--out", type=Path, default=ROOT / OUT)
    args = parser.parse_args()
    generate(args.source, args.out)


if __name__ == "__main__":
    main()
