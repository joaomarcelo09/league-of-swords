import argparse
import json
from math import atan2, degrees
from pathlib import Path

from gen_jgt1 import (
    Canvas, DARK, FACINGS, ROOT, arm, blade, gripping_hand, head, pants, tee,
)
from gen_jgt2 import ANCHOR, LAYERS, SCALE, SIZE, VECTORS, pose, walking_leg


ASSETS = ROOT / "assets/characters/player_design"
ACTION = {
    "south": (
        (-2, -1, -1, (48, 73), (40, 34)), (-3, -2, -2, (52, 64), (73, 25)),
        (-1, 1, 2, (45, 91), (22, 115)), (3, 3, 4, (47, 100), (9, 105)),
        (4, 3, 3, (59, 100), (17, 108)), (3, 2, 2, (69, 93), (29, 111)),
        (2, 1, 2, (67, 88), (28, 88)), (1, 0, 0, (54, 89), (34, 39)),
    ),
    "north": (
        (2, 1, -1, (85, 76), (105, 37)), (3, 2, -2, (91, 71), (116, 52)),
        (1, -1, 2, (86, 64), (81, 12)), (-2, -3, 3, (80, 64), (40, 16)),
        (-4, -2, 3, (66, 67), (17, 33)), (-3, 0, 2, (57, 77), (12, 64)),
        (-2, 1, 2, (63, 88), (22, 58)), (-1, 0, 0, (74, 89), (83, 34)),
    ),
    "east": (
        (-3, 0, 1, (69, 77), (46, 28)), (-5, -2, -2, (58, 70), (16, 36)),
        (2, -1, 3, (93, 76), (120, 70)), (5, 1, 5, (97, 83), (120, 105)),
        (6, 3, 5, (89, 94), (113, 117)), (4, 3, 3, (79, 101), (114, 115)),
        (3, 2, 2, (75, 95), (118, 95)), (1, 0, 0, (78, 89), (107, 43)),
    ),
    "west": (
        (3, 0, 1, (58, 77), (86, 28)), (5, -2, -2, (68, 69), (113, 41)),
        (-2, -1, 3, (34, 76), (7, 70)), (-5, 1, 5, (30, 83), (7, 104)),
        (-6, 3, 5, (38, 94), (14, 117)), (-4, 3, 3, (49, 101), (13, 115)),
        (-3, 2, 2, (53, 95), (9, 95)), (-1, 0, 0, (50, 89), (21, 43)),
    ),
}
HURT = {
    "south": (2, 2, -2, (46, 85), (28, 32)),
    "north": (-2, 3, -1, (85, 88), (98, 33)),
    "east": (-5, 2, -2, (76, 91), (93, 35)),
    "west": (5, 2, -2, (52, 91), (35, 35)),
}
DEATH = {
    "south": (-1, (44, 106), (19, 97), (60, 105), (77, 104), (107, 117), (42, 114), (23, 111)),
    "north": (1, (87, 106), (110, 97), (66, 92), (53, 104), (21, 117), (92, 114), (34, 78)),
    "east": (1, (86, 107), (108, 100), (91, 108), (53, 104), (21, 117), (92, 114), (54, 111)),
    "west": (-1, (42, 107), (20, 100), (38, 95), (75, 104), (107, 117), (59, 113), (7, 73)),
}
EFFECTS = {
    "south": ((-57, -10), (-35, 1), (-8, 3), (11, -4), (-5, 5), (-37, 5)),
    "north": ((17, -60), (11, -77), (-16, -86), (-41, -78), (-20, -90), (8, -84)),
    "east": ((38, -66), (56, -56), (60, -36), (49, -24), (54, -38), (50, -55)),
    "west": ((-38, -66), (-56, -56), (-60, -36), (-49, -24), (-54, -38), (-50, -55)),
}


def point(x, y, offset):
    return x + offset[0], y + offset[1]


def occupied(canvas):
    for y in range(SIZE):
        for x in range(SIZE):
            start = 4 * (y * SIZE + x)
            if canvas.pixels[start + 3]:
                yield x, y, start


def turn(canvas, origin, destination, facing, ground=None):
    result = Canvas(SIZE, SIZE)
    points = [(destination[0] + facing * (origin[1] - y),
               destination[1] + facing * (x - origin[0]), start)
              for x, y, start in occupied(canvas)]
    offset = 0 if ground is None else ground - max(y for _, y, _ in points)
    for x, y, start in points:
        y += offset
        if not (0 < x < SIZE - 1 and 0 < y <= ANCHOR[1]):
            raise ValueError((x, y))
        end = 4 * (y * SIZE + x)
        result.pixels[end:end + 4] = canvas.pixels[start:start + 4]
    return result


def stance(layers, direction, hip, spread):
    dx, dy = VECTORS[direction]
    right = -1 if direction in ("south", "west") else 1
    feet = {}
    for name, side in (("right", right), ("left", -right)):
        ground = 120 - (max(0, spread) if name == "left" else 0)
        foot = (64 + side * (8 + spread), ground - 15)
        root = (hip[0] + side * 6, hip[1] - 2)
        knee = ((root[0] + foot[0]) // 2 + dx * 2, min(foot[1] - 3, 98 + dy))
        walking_leg(layers[name + "_leg"], root, knee, foot, ground, dx * 4,
                    "#2c3039" if name == "right" else DARK)
        sole = (foot[0] + dx * 4, ground)
        feet[name] = {"sole": sole, "ground": sole, "planted": True}
    return feet


def standing(direction, shape):
    lean, drop, spread, grip, tip = shape
    layers, idle = pose(direction, "idle", 0)
    for name in LAYERS[1:]:
        layers[name] = Canvas(SIZE, SIZE)
    dx, _ = VECTORS[direction]
    profile = dx != 0
    side = -1 if direction in ("south", "west") else 1
    far = direction in ("north", "west")
    hip = (64 + lean // 2, 88 + drop)
    feet = stance(layers, direction, hip, spread)
    pants(layers["pants"], *hip)
    tee(layers["tee"], 64 + lean, 61 + drop, direction)
    head(layers["head"], direction, 64 + dx * 2 + lean, 32 + drop)
    shoulder = (64 + lean + side * (9 if profile else 11), 65 + drop)
    free_shoulder = (64 + lean - side * (9 if profile else 11), 66 + drop)
    free_hand = (64 - side * (20 + spread) - lean, 87 - abs(lean) + drop)
    arm(layers["right_arm"], shoulder, grip, side, far, False)
    arm(layers["left_arm"], free_shoulder, free_hand, -side, not far, True)
    gripping_hand(layers["grip"], grip, far)
    blade(layers["sword"], grip, tip)
    order = idle["order"]
    if direction == "west" and grip[0] < 43:
        order = ["shadow", "sword", "right_leg", "left_leg", "pants",
                 "tee", "left_arm", "head", "right_arm", "grip"]
    return layers, {"hip": hip, "grip": grip, "sword_tip": tip, "feet": feet, "order": order}


def death(direction):
    side, shoulder, head_at, grip, hip, boot, free, tip = DEATH[direction]
    layers, idle = pose(direction, "idle", 0)
    for name in LAYERS:
        layers[name] = Canvas(SIZE, SIZE)

    head_source = Canvas(SIZE, SIZE)
    head(head_source, direction, 64, 32)
    layers["head"] = turn(head_source, (64, 48), head_at, side)
    torso = Canvas(SIZE, SIZE)
    tee(torso, 64, 61, direction)
    layers["tee"] = turn(torso, (64, 65), shoulder, side)
    belt = Canvas(SIZE, SIZE)
    pants(belt, 64, 88)
    layers["pants"] = turn(belt, (64, 92), hip, side)

    for name, depth, bent in (("right_leg", 0, 0), ("left_leg", -10, 5)):
        leg = Canvas(SIZE, SIZE)
        walking_leg(leg, (64, 88), (64 + bent, 98), (64, 115), 120, 0,
                    "#2c3039" if name == "right_leg" else DARK)
        ground = ANCHOR[1] if name == "right_leg" else None
        layers[name] = turn(leg, (64, 115), (boot[0] + side * bent, boot[1] + depth - 5), side, ground)
    arm(layers["right_arm"], shoulder, grip, side, direction in ("north", "west"), False)
    arm(layers["left_arm"], (shoulder[0], shoulder[1] - 7), free, -side, True, True)
    gripping_hand(layers["grip"], grip, direction in ("north", "west"))
    blade(layers["sword"], grip, tip)
    layers["shadow"].poly("#18232955", (9, 115), (28, 109), (97, 109), (119, 116),
                          (113, 123), (92, 125), (28, 125), (13, 122))
    contact_x = min((x for x, y, _ in occupied(layers["right_leg"]) if y == ANCHOR[1]),
                    key=lambda x: abs(x - boot[0]))
    return layers, {"hip": hip, "grip": grip, "sword_tip": tip,
                    "ground_contact": (contact_x, ANCHOR[1]), "order": idle["order"]}


def idle_pose(direction):
    layers, entry = pose(direction, "idle", 0)
    x, y = entry["grip"]
    side = -1 if direction in ("south", "west") else 1
    entry["sword_tip"] = (x + side * 8, y - 59)
    return layers, entry


def skill(direction):
    layers, idle = idle_pose(direction)
    accent = Canvas(SIZE, SIZE)
    x, y = idle["grip"]
    side = -1 if direction in ("south", "west") else 1
    for px, py, length in ((x + side * 13, y - 38, 4), (x + side * 16, y - 46, 2),
                           (x + side * 9, y - 52, 2)):
        accent.rect(px, py, 2, length, "#9be4ef")
    layers["accent"] = accent
    return layers, idle


def slash(direction):
    layer = Canvas(SIZE, SIZE)
    points = [point(*ANCHOR, p) for p in EFFECTS[direction]]
    layer.poly("#b3d7e3a0", *points)
    layer.poly("#e5f5f5", points[1], points[2], points[3], points[4])
    return layer


def validate_padding(name, layer):
    last_row = 124 if name in ("shadow", "slash") else ANCHOR[1]
    for x, y, _ in occupied(layer):
        if x in (0, SIZE - 1) or y == 0 or y > last_row:
            raise ValueError(f"{name} exceeds padding at {(x, y)}")


def validate_layers(layers, entry):
    grip_x, grip_y = entry["grip"]
    for name in ("grip", "sword", "right_arm"):
        if layers[name].pixels[4 * (grip_y * SIZE + grip_x) + 3] == 0:
            raise ValueError(f"{name} misses the grip at {entry['grip']}")
    for name, layer in layers.items():
        validate_padding(name, layer)


def save_set(out, counts, make_pose):
    out.mkdir(parents=True, exist_ok=True)
    names = (*LAYERS, "accent") if "skill" in counts else LAYERS
    sheets = {name: Canvas(SIZE * sum(counts.values()), SIZE * len(FACINGS)) for name in names}
    frames = {}
    for row, facing in enumerate(FACINGS):
        frames[facing] = {}
        column = 0
        for action, count in counts.items():
            entries = []
            for index in range(count):
                layers, entry = make_pose(facing, action, index)
                entry["cell"] = (column, row)
                entry["sword_pivot"] = entry["grip"]
                dx = entry["sword_tip"][0] - entry["grip"][0]
                dy = entry["sword_tip"][1] - entry["grip"][1]
                entry["sword_angle_degrees"] = round(degrees(atan2(dy, dx)), 4)
                entry["shadow_origin"] = ANCHOR
                validate_layers(layers, entry)
                for name, layer in layers.items():
                    sheets[name].paste(layer, column * SIZE, row * SIZE)
                if "accent" in layers:
                    entry["order"] = [*entry["order"], "accent"]
                entries.append(entry)
                column += 1
            frames[facing][action] = entries

    for name, sheet in sheets.items():
        sheet.write(out / (name + ".png"))
    metadata = {"canvas": (SIZE, SIZE), "ground_anchor": ANCHOR, "world_scale": SCALE,
                "sampling": "nearest", "weapon_hand": "right",
                "sheets": {name: name + ".png" for name in sheets}, "directions": frames}
    if "attack" in counts:
        timing = json.loads((ROOT / "data/balance.json").read_text())["combat"]["player_swing"]
        metadata["timing"] = timing
        metadata["contact_frame"] = int(timing["strike_s"] * counts["attack"] / timing["attack_s"] + 1e-9)
        metadata["slash"] = {"sheet": "slash.png", "directions": dict(zip(FACINGS, range(len(FACINGS))))}
        sheet = Canvas(SIZE, SIZE * len(FACINGS))
        for row, facing in enumerate(FACINGS):
            effect = slash(facing)
            validate_padding("slash", effect)
            sheet.paste(effect, 0, row * SIZE)
        sheet.write(out / "slash.png")
    (out / "frames.json").write_text(json.dumps(metadata, indent=2) + "\n")


def action_pose(direction, action, index):
    if action == "hurt":
        return standing(direction, HURT[direction])
    if action == "skill":
        return skill(direction)
    if action == "attack":
        return standing(direction, ACTION[direction][index])
    if index == 2:
        return idle_pose(direction)
    return standing(direction, ACTION[direction][6 + index])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--assets", type=Path, default=ASSETS)
    root = parser.parse_args().assets
    save_set(root / "staged_action/jgt5", {"attack": 6, "recovery": 3, "hurt": 1, "skill": 1}, action_pose)
    save_set(root / "staged_death/jgt5", {"death": 1}, lambda direction, _action, _index: death(direction))


if __name__ == "__main__":
    main()
