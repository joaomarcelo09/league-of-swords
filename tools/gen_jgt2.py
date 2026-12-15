import argparse
import json
from pathlib import Path

from gen_jgt1 import (
    Canvas, DARK, FACINGS, FOLD, INK, ROOT, arm, blade, boot,
    gripping_hand, head, hero_shadow, pants, tee,
)


OUT = ROOT / "assets/characters/player_design/staged_locomotion/jgt2"
SIZE = 128
ANCHOR = (64, 120)
SCALE = 0.625
STEP = 6.8
COUNTS = {"idle": 5, "walk": 8}
LAYERS = ("shadow", "left_leg", "right_leg", "pants", "left_arm", "right_arm",
          "tee", "head", "sword", "grip")
BREATH = ((0, 0), (1, 0), (1, -1), (1, 1), (0, 1))
STRIDE = (13, 7, 0, -7, -14, -8, 2, 10)
LIFT = (0, 0, 0, 0, 0, 5, 8, 4)
SWING = (0, -2, -4, -3, 0, 2, 4, 3)
BOB = (0, 0, -1, -1, 0, 0, -1, -1)
SWAY = (0, -1, -1, -1, 0, 1, 1, 1)
VECTORS = {"south": (0, 1), "north": (0, -1), "east": (1, 0), "west": (-1, 0)}


def walking_leg(layer, hip, knee, ankle, ground, toe, color):
    x, y = hip
    kx, ky = knee
    fx, fy = ankle
    layer.poly(INK, (x - 6, y), (x + 6, y), (kx + 6, ky - 1),
               (fx + 5, fy), (fx - 6, fy + 1), (kx - 6, ky + 1))
    layer.poly(color, (x - 4, y + 1), (x + 4, y + 1), (kx + 4, ky),
               (fx + 3, fy), (fx - 4, fy), (kx - 4, ky))
    layer.poly(FOLD, (x - 3, y + 2), (x, y + 2), (kx + 1, ky - 3),
               (kx - 2, ky - 1), (kx - 4, ky - 2))
    boot(layer, fx, fy - 1, 120 - ground, toe, color)


def legs(layers, facing, action, frame, hip, right):
    dx, dy = VECTORS[facing]
    profile = dx != 0
    feet = {}
    for name, side, phase in (("right", right, frame), ("left", -right, (frame + 4) % 8)):
        toe = dx * (4 if action == "idle" else 2)
        color = DARK if side < 0 else "#2c3039"
        layer = layers[name + "_leg"]
        if action == "idle":
            x = 64 + side * (7 if profile else 9)
            y, lift = 120, 0
            boot(layer, x, 92, lift, toe, color)
        else:
            near = (name == "right") == (facing == "east")
            depth = 112
            if profile:
                depth = 120 if near else 117
                color = "#2c3039" if near else DARK
            x = 64 + (0 if profile else side * 9) + dx * STRIDE[phase]
            y = depth + dy * STRIDE[phase]
            lift = LIFT[phase]
            root_x = hip[0] + (side * 2 if profile else side * 6)
            knee_x = (root_x + x) // 2 + dx * (2 + lift // 2)
            ground = y - lift
            knee_y = min(ground - 14, (hip[1] + ground) // 2)
            walking_leg(layer, (root_x, hip[1] - 2), (knee_x, knee_y),
                        (x, ground - 15), ground, toe, color)
        feet[name] = {"sole": [x + toe, y - lift], "ground": [x + toe, y], "planted": lift == 0}
    return feet


def walk_shadow(feet, profile):
    layer = hero_shadow()
    if not profile:
        for foot in feet.values():
            x, y = foot["ground"]
            lift = y - foot["sole"][1]
            if 114 <= y <= 123 or lift > 5:
                continue
            color = "#18232930" if foot["planted"] else "#18232920"
            layer.poly(color, (x - 9, y), (x - 5, y - 3), (x + 6, y - 3),
                       (x + 9, y), (x + 5, min(y + 3, 128)), (x - 5, min(y + 3, 128)))
    return layer


def pose(facing, action, frame):
    layers = {name: Canvas(SIZE, SIZE) for name in LAYERS}
    dx, dy = VECTORS[facing]
    profile = dx != 0
    right = -1 if facing in ("south", "west") else 1
    far_hand = facing in ("north", "west")
    breathing, wrist = BREATH[frame] if action == "idle" else (0, 0)
    bob = BOB[frame] if action == "walk" else 0
    sway = SWAY[frame] if action == "walk" else 0
    swing = SWING[frame] if action == "walk" else 0
    hip = (64 + sway, 88 + bob)
    feet = legs(layers, facing, action, frame, hip, right)
    pants(layers["pants"], *hip)
    tee(layers["tee"], hip[0], 61 + bob + breathing, facing)
    head(layers["head"], facing, 64 + dx * 2, 32 + bob)
    shoulder = (hip[0] + right * (9 if profile else 11), 65 + bob + breathing)
    free_shoulder = (hip[0] - right * (9 if profile else 11), shoulder[1] + 1)
    hand = (hip[0] + right * (15 if profile else 19) + dx * swing,
            87 + bob + breathing + wrist + dy * swing)
    free = (hip[0] - right * (17 if profile else 19) - dx * swing * 2,
            87 + bob + breathing - dy * swing)
    arm(layers["right_arm"], shoulder, hand, right, far_hand, False)
    arm(layers["left_arm"], free_shoulder, free, -right, not far_hand, True)
    gripping_hand(layers["grip"], hand, far_hand)
    blade(layers["sword"], hand, (hand[0] + right * 8 + dx * swing, hand[1] - 59))

    left_first = right > 0
    if action == "walk":
        if profile:
            left_first = facing == "east"
        else:
            left_first = feet["left"]["ground"][1] <= feet["right"]["ground"][1]
        layers["shadow"] = walk_shadow(feet, profile)
    else:
        layers["shadow"] = hero_shadow()
    leg_order = ["left_leg", "right_leg"] if left_first else ["right_leg", "left_leg"]
    torso = ["tee", "left_arm", "head"] if far_hand else ["tee", "right_arm", "head"]
    if far_hand:
        order = ["shadow", "sword", *leg_order, "pants", "right_arm", "grip", *torso]
    else:
        order = ["shadow", *leg_order, "pants", "left_arm", *torso, "sword", "grip"]
    return layers, {"hip": hip, "grip": hand, "feet": feet, "shadow_origin": ANCHOR, "order": order}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=OUT)
    out = parser.parse_args().output
    out.mkdir(parents=True, exist_ok=True)
    sheets = {name: Canvas(SIZE * sum(COUNTS.values()), SIZE * len(FACINGS)) for name in LAYERS}
    frames = {}
    for row, facing in enumerate(FACINGS):
        frames[facing] = {}
        column = 0
        for action, count in COUNTS.items():
            frames[facing][action] = []
            for index in range(count):
                layers, frame = pose(facing, action, index)
                frame["cell"] = [column, row]
                frames[facing][action].append(frame)
                for name in LAYERS:
                    sheets[name].paste(layers[name], column * SIZE, row * SIZE)
                column += 1
    for name, sheet in sheets.items():
        sheet.write(out / (name + ".png"))
    metadata = {
        "canvas": [SIZE, SIZE], "ground_anchor": ANCHOR, "world_scale": SCALE,
        "sampling": "nearest", "weapon_hand": "right", "walk_step_source_px": STEP,
        "sheets": {name: name + ".png" for name in LAYERS}, "directions": frames,
    }
    (out / "frames.json").write_text(json.dumps(metadata, indent=2) + "\n")


if __name__ == "__main__":
    main()
