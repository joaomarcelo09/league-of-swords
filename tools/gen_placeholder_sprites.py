#!/usr/bin/env python3
"""
tools/gen_placeholder_sprites.py

Procedurally generates original placeholder character sprite sheets for the layered
sprite system. Compatible with the layout defined in data/sprites/layout.json.
World tiles have their own generator in tools/gen_world_tiles.py.
Uses Python standard library only (struct, zlib, json, math) - NO third-party packages.
"""

import argparse
import json
import math
import os
import struct
import zlib


def write_png(filename: str, width: int, height: int, rgba_bytes: bytearray) -> None:
    """Writes an RGBA PNG file using only struct and zlib."""
    def chunk(chunk_type: bytes, data: bytes) -> bytes:
        return (
            struct.pack(">I", len(data))
            + chunk_type
            + data
            + struct.pack(">I", zlib.crc32(chunk_type + data) & 0xFFFFFFFF)
        )

    magic = b"\x89PNG\r\n\x1a\n"
    ihdr = chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))

    scanlines = bytearray()
    row_bytes = width * 4
    for y in range(height):
        scanlines.append(0)  # Filter type 0 (None)
        start = y * row_bytes
        scanlines.extend(rgba_bytes[start : start + row_bytes])

    idat = chunk(b"IDAT", zlib.compress(bytes(scanlines), 9))
    iend = chunk(b"IEND", b"")

    os.makedirs(os.path.dirname(os.path.abspath(filename)), exist_ok=True)
    with open(filename, "wb") as f:
        f.write(magic + ihdr + idat + iend)


class Canvas:
    def __init__(self, width: int, height: int):
        self.width = width
        self.height = height
        self.data = bytearray(width * height * 4)

    def set_pixel(self, x: int, y: int, r: int, g: int, b: int, a: int = 255) -> None:
        if 0 <= x < self.width and 0 <= y < self.height:
            idx = (y * self.width + x) * 4
            self.data[idx] = r
            self.data[idx + 1] = g
            self.data[idx + 2] = b
            self.data[idx + 3] = a

    def fill_rect(self, x: int, y: int, w: int, h: int, r: int, g: int, b: int, a: int = 255) -> None:
        for py in range(max(0, y), min(self.height, y + h)):
            for px in range(max(0, x), min(self.width, x + w)):
                self.set_pixel(px, py, r, g, b, a)

    def fill_circle(self, cx: int, cy: int, radius: int, r: int, g: int, b: int, a: int = 255) -> None:
        r2 = radius * radius
        for py in range(cy - radius, cy + radius + 1):
            for px in range(cx - radius, cx + radius + 1):
                if (px - cx) ** 2 + (py - cy) ** 2 <= r2:
                    self.set_pixel(px, py, r, g, b, a)

    def draw_line(self, x0: int, y0: int, x1: int, y1: int, r: int, g: int, b: int, a: int = 255, thickness: int = 1) -> None:
        dx = abs(x1 - x0)
        dy = abs(y1 - y0)
        sx = 1 if x0 < x1 else -1
        sy = 1 if y0 < y1 else -1
        err = dx - dy
        x, y = x0, y0
        while True:
            if thickness <= 1:
                self.set_pixel(x, y, r, g, b, a)
            else:
                self.fill_circle(x, y, thickness // 2, r, g, b, a)
            if x == x1 and y == y1:
                break
            e2 = 2 * err
            if e2 > -dy:
                err -= dy
                x += sx
            if e2 < dx:
                err += dx
                y += sy


class FrameCanvas(Canvas):
    def set_pixel(self, x, y, r, g, b, a=255):
        if not (0 < x < self.width - 1 and 0 < y < self.height - 1):
            raise ValueError(f"Pixel touches frame edge at {x}, {y}")
        super().set_pixel(x, y, r, g, b, a)


INK = (28, 31, 39)
SKIN = (184, 113, 78)
LIGHT_SKIN = (233, 167, 112)
SKIN_SHADE = (133, 75, 63)
SHIRT = (61, 112, 111)
SHIRT_LIGHT = (105, 158, 139)
SHIRT_SHADE = (42, 73, 79)
PANTS = (69, 64, 79)
PANTS_LIGHT = (97, 91, 104)
BOOT = (73, 51, 49)
BOOT_LIGHT = (128, 89, 65)
COAT = (55, 74, 102)
COAT_LIGHT = (90, 116, 142)
COAT_SHADE = (38, 51, 75)
BRASS = (197, 147, 79)
HAIR = (82, 51, 46)
HAIR_LIGHT = (140, 87, 57)
STEEL = (116, 154, 165)
STEEL_LIGHT = (211, 229, 219)


class Pose:
    def __init__(self, anim, facing, frame):
        self.side = {"left": -1, "right": 1}.get(facing, 0)
        self.facing = facing
        walk = anim == "walk"
        slash = anim == "slash"
        self.angle = (0, 12, 32, 57, 78, 88)[frame] if anim == "hurt" else 0
        self.fall_pivot_y = (45, 44, 44, 45, 49, 49)[frame] if anim == "hurt" else 45
        bob = (0, 0, -1, -2, -1, 0, -1, -2, -1)[frame] if walk else 0
        sway = (0, 1, 1, 0, 0, -1, -1, 0, 0)[frame] if walk else 0
        stride = (0, 2, 4, 3, 1, -2, -4, -3, -1)[frame] if walk else 0
        lean = (0, -2, -1, 3, 4, 1)[frame] if slash else 0
        rise = -1 if anim == "idle" and frame == 1 else 0
        self.x = 32 + sway + lean * (self.side or 1)
        self.y = 34 + bob + rise
        self.width = 5 if self.side else 7
        hand_side = self.side or (1 if facing == "up" else -1)
        hand_x = self.x + hand_side * (self.width + 3)
        hand_y = self.y + 13 + stride // 2
        if slash:
            hand_x = self.x + hand_side * (7, 8, 10, 11, 9, 7)[frame]
            hand_y = self.y + (13, 3, -1, 7, 13, 14)[frame]
        if anim == "hurt":
            hand_x = self.x - 3
            hand_y = self.y + 8
        self.hand = (hand_x, hand_y)
        self.free_hand = (self.x - hand_side * (self.width + 3), self.y + 12 - stride // 2)
        self.shoulder = (self.x + hand_side * (self.width - 1), self.y + 3)
        self.free_shoulder = (self.x - hand_side * (self.width - 1), self.y + 3)
        if self.side:
            self.feet = [(31 - stride, 61 - max(stride, 0)), (33 + stride, 61 - max(-stride, 0))]
        else:
            depth = -stride if facing == "up" else stride
            self.feet = [(27 + sway, 61 - max(depth, 0)), (37 + sway, 61 - max(-depth, 0))]


def cluster(canvas, x, y, rows, palette):
    for dy, row in enumerate(rows):
        for dx, key in enumerate(row):
            if key in palette:
                canvas.set_pixel(x + dx, y + dy, *palette[key])


def arm(canvas, shoulder, hand):
    canvas.draw_line(*shoulder, *hand, *INK, thickness=5)
    canvas.draw_line(*shoulder, *hand, *SKIN_SHADE, thickness=3)
    cluster(canvas, hand[0] - 2, hand[1] - 2, ("..##.", ".#SL#", "#SLH#", ".#SS#", "..##."),
            {"#": INK, "S": SKIN_SHADE, "L": SKIN, "H": LIGHT_SKIN})


def draw_body_frame(canvas, pose, _anim, _frame):
    x, y = pose.x, pose.y
    for index, (foot_x, foot_y) in enumerate(sorted(pose.feet, key=lambda foot: foot[1])):
        hip_x = x + (index * 2 - 1) * (2 if pose.side else 4)
        canvas.draw_line(hip_x, y + 13, foot_x, foot_y - 3, *INK, thickness=7)
        canvas.draw_line(hip_x, y + 13, foot_x, foot_y - 3, *PANTS, thickness=5)
        canvas.draw_line(hip_x - 1, y + 15, foot_x - 1, foot_y - 5, *PANTS_LIGHT)
        toe = pose.side or (index * 2 - 1)
        boot_x = foot_x - 3 + toe
        cluster(canvas, boot_x, foot_y - 5, (".####..", "##BB##.", "#BLLB#.", "#BBBB##", "#######"),
                {"#": INK, "B": BOOT, "L": BOOT_LIGHT})
    arm(canvas, pose.free_shoulder, pose.free_hand)
    arm(canvas, pose.shoulder, pose.hand)
    canvas.fill_rect(x - pose.width, y, 2 * pose.width + 1, 15, *INK)
    canvas.fill_rect(x - pose.width + 1, y + 1, 2 * pose.width - 1, 13, *SKIN_SHADE)
    head_x = x + pose.side
    cluster(canvas, head_x - 7, y - 15, (
        "....#######....", "..##HHHHHHH##..", ".#HHHHHHHHHHH#.", ".#HHHHHHHHHHH#.",
        "#HHLHHHHHHHHHH#", "#HHLHHHHHHHHHH#", "#HHLHHHHHHHHHS#", "#HHLHHHHHHHHHS#",
        "#HHLHHHHHHHSSS#", ".#SSHHHHHHHSS#.", ".#SSHHHHHHSSS#.", "..#SSHHHHSSS#..",
        "...##SSSSS##...", "....##SSS##....", ".....#SSS#.....", ".....#####.....",
    ), {"#": INK, "H": SKIN, "L": LIGHT_SKIN, "S": SKIN_SHADE})
    if pose.facing == "down":
        canvas.fill_rect(head_x - 4, y - 8, 2, 2, *INK)
        canvas.fill_rect(head_x + 3, y - 8, 2, 2, *INK)
        canvas.fill_rect(head_x, y - 6, 2, 1, *LIGHT_SKIN)
        canvas.fill_rect(head_x - 1, y - 4, 3, 1, *SKIN_SHADE)
    elif pose.side:
        eye_x = head_x + pose.side * 4
        canvas.fill_rect(eye_x, y - 8, 2, 2, *INK)
        canvas.set_pixel(head_x + pose.side * 7, y - 6, *SKIN)
        canvas.set_pixel(head_x + pose.side * 7, y - 5, *INK)


def draw_hair_frame(canvas, pose, _anim, _frame):
    x = pose.x + pose.side
    y = pose.y
    cap = (
        ".....#######.....", "...##LLLLLLL##...", "..#LHHHHHHHHHH#..", ".#LLHHHHHHHHHSS#.",
        ".#LHHLHHHHHHHSS#.", "#LHHHHHHHSSSSSSS#", "#HHSSSSSSS...SSS#", "#HSS#.........SS#",
    )
    if pose.facing == "up":
        cap += ("#HHHSSHHHHSSSSSS#", "#HHSSHHHHSSSSSSS#", ".#HSSHHHSSSSSSS#.",
                ".#HHSSHHHHSSSS#..", "..#HSSHHSSSS##...", "...###SSS###.....")
    elif pose.side:
        cap = cap[:6] + ("#HHHHSSSSS...SSS#", "#HHHSSSSS..SS#...", "#HHSSSSS...S#....",
                         ".#HSSSS.....#....", ".#SSSSS#.........", "..#SS##..........")
        if pose.side < 0:
            cap = tuple(row[::-1] for row in cap)
    else:
        cap += (".#HS#.........S#.", "..##...........#.")
    cluster(canvas, x - 8, y - 16, cap, {"#": INK, "L": HAIR_LIGHT, "H": HAIR, "S": (56, 39, 41)})


def draw_clothes_frame(canvas, pose, _anim, _frame):
    x, y, width = pose.x, pose.y, pose.width
    for shoulder, hand in [(pose.shoulder, pose.hand), (pose.free_shoulder, pose.free_hand)]:
        cuff_x = shoulder[0] + (hand[0] - shoulder[0]) * 2 // 3
        cuff_y = shoulder[1] + (hand[1] - shoulder[1]) * 2 // 3
        canvas.draw_line(*shoulder, cuff_x, cuff_y, *INK, thickness=7)
        canvas.draw_line(*shoulder, cuff_x, cuff_y, *SHIRT_SHADE, thickness=5)
        canvas.draw_line(shoulder[0] - 1, shoulder[1], cuff_x - 1, cuff_y, *SHIRT_LIGHT)
    canvas.fill_rect(x - width, y + 1, 2 * width + 1, 13, *INK)
    canvas.fill_rect(x - width + 1, y + 2, 2 * width - 1, 11, *SHIRT)
    canvas.fill_rect(x - width + 1, y + 10, 2 * width - 1, 3, *SHIRT_SHADE)
    canvas.fill_rect(x - 3, y + 1, 7, 2, *SHIRT_LIGHT)
    canvas.fill_rect(x + pose.side, y + 3, 1, 5, *SHIRT_LIGHT)


def draw_armor_frame(canvas, pose, _anim, _frame):
    x, y, width = pose.x, pose.y, pose.width
    cluster(canvas, x - width - 1, y + 1, ("..####.", ".#LLLC#", "#LCCCC#", "#CSCS#.", ".####.."),
            {"#": INK, "L": COAT_LIGHT, "C": COAT, "S": COAT_SHADE})
    cluster(canvas, x + width - 5, y + 1, (".####..", "#LCCC#.", "#CCCCS#", ".#CSSS#", "..####."),
            {"#": INK, "L": COAT_LIGHT, "C": COAT, "S": COAT_SHADE})
    if pose.facing == "up":
        canvas.fill_rect(x - width + 1, y + 5, 2 * width - 1, 9, *COAT_SHADE)
        canvas.fill_rect(x - width + 2, y + 5, 2 * width - 3, 7, *COAT)
        canvas.fill_rect(x - 3, y + 5, 7, 2, *COAT_LIGHT)
    else:
        buckle_x = x + pose.side * 2
        canvas.fill_rect(x - width + 1, y + 7, 2 * width - 1, 2, *COAT)
        canvas.draw_line(x - width + 1, y + 5, buckle_x, y + 10, *COAT_LIGHT, thickness=2)
        canvas.draw_line(x + width - 1, y + 5, buckle_x + 1, y + 9, *COAT_SHADE, thickness=2)
        canvas.fill_rect(buckle_x - 1, y + 11, 3, 2, *BRASS)
    canvas.fill_rect(x - width + 1, y + 13, 2 * width - 1, 2, *BOOT)
    canvas.fill_rect(x - width + 1, y + 15, 3, 5, *COAT_SHADE)
    canvas.fill_rect(x + width - 3, y + 15, 3, 4, *COAT)
    canvas.fill_rect(x + width - 2, y + 16, 1, 2, *COAT_LIGHT)


def draw_weapon_frame(canvas, pose, anim, frame):
    x, y = pose.hand
    side = pose.side or (1 if pose.facing == "up" else -1)
    if anim == "slash":
        dx, dy = [(-4, -15), (2, -16), (12, -13), (13, 1), (11, 9), (4, 12)][frame]
        dx *= side
    elif anim == "hurt":
        dx, dy = -1, -16
    elif pose.facing == "up":
        dx, dy = 6, -14
    else:
        dx, dy = side * 5, 11
    tip_x, tip_y = x + dx, y + dy
    guard_x, guard_y = x + round(dx / 4), y + round(dy / 4)
    canvas.draw_line(x - round(dx / 5), y - round(dy / 5), guard_x, guard_y, *INK, thickness=4)
    canvas.draw_line(x - round(dx / 5), y - round(dy / 5), x, y, *BOOT_LIGHT, thickness=2)
    base_x = guard_x + round(dx / 7)
    base_y = guard_y + round(dy / 7)
    canvas.draw_line(guard_x, guard_y, tip_x, tip_y, *INK, thickness=5)
    canvas.draw_line(base_x, base_y, tip_x, tip_y, *STEEL, thickness=3)
    canvas.draw_line(base_x - 1, base_y - 1, tip_x - 1, tip_y - 1, *STEEL_LIGHT)
    cross_x, cross_y = round(dy / 5), -round(dx / 5)
    canvas.draw_line(guard_x - cross_x, guard_y - cross_y, guard_x + cross_x, guard_y + cross_y, *INK, thickness=3)
    canvas.draw_line(guard_x - cross_x, guard_y - cross_y, guard_x + cross_x, guard_y + cross_y, *BRASS)


def rotate_fall(frame, angle, pivot_y):
    rotated = FrameCanvas(frame.width, frame.height)
    sine = math.sin(math.radians(angle))
    cosine = math.cos(math.radians(angle))
    for y in range(frame.height):
        for x in range(frame.width):
            sx = round(32 + (x - 32) * cosine + (y - pivot_y) * sine)
            sy = round(45 - (x - 32) * sine + (y - pivot_y) * cosine)
            if 0 <= sx < frame.width and 0 <= sy < frame.height:
                pixel = (sy * frame.width + sx) * 4
                if frame.data[pixel + 3]:
                    rotated.set_pixel(x, y, *frame.data[pixel:pixel + 4])
    return rotated


def stamp_frame(sheet, tile, fx, fy):
    for y in range(tile.height):
        start = y * tile.width * 4
        end = start + tile.width * 4
        target = ((fy + y) * sheet.width + fx) * 4
        sheet.data[target:target + tile.width * 4] = tile.data[start:end]


DRAW_HANDLERS = {
    "body": draw_body_frame,
    "hair": draw_hair_frame,
    "clothes": draw_clothes_frame,
    "armor": draw_armor_frame,
    "weapon": draw_weapon_frame,
}


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate original placeholder character art.")
    parser.add_argument(
        "--layers",
        default="",
        help="Comma-separated character layers to regenerate (default: every layer with a drawer).",
    )
    parser.add_argument("--out", help="Directory for the generated sheets.")
    args = parser.parse_args()
    only_layers = {x.strip() for x in args.layers.split(",") if x.strip()}

    script_dir = os.path.dirname(os.path.abspath(__file__))
    root_dir = os.path.dirname(script_dir)

    layout_path = os.path.join(root_dir, "data", "sprites", "layout.json")

    with open(layout_path, "r", encoding="utf-8") as f:
        layout = json.load(f)

    frame_w = layout.get("frame_width", 64)
    frame_h = layout.get("frame_height", 64)

    # Determine sheet dimensions
    max_row = 0
    for anim_data in layout.get("animations", {}).values():
        for row in anim_data.get("rows", {}).values():
            if row > max_row:
                max_row = row

    sheet_cols = 13
    sheet_rows = max(max_row + 1, 21)
    sheet_w = sheet_cols * frame_w
    sheet_h = sheet_rows * frame_h

    out_dir = args.out or os.path.join(root_dir, "assets", "characters", "placeholder")
    os.makedirs(out_dir, exist_ok=True)

    layers = layout.get("layer_draw_order", ["body", "hair", "clothes", "armor", "weapon"])

    for layer in layers:
        if only_layers and layer not in only_layers:
            continue
        handler = DRAW_HANDLERS.get(layer)
        if not handler:
            print(f"Skipping unknown layer: {layer}")
            continue

        canvas = Canvas(sheet_w, sheet_h)

        for anim_name, anim_data in layout.get("animations", {}).items():
            if anim_data.get("source_anim"):
                continue  # alias (e.g. death -> hurt) reuses the source rows; drawing it would overdraw them
            frame_count = anim_data.get("frame_count", 1)
            rows = anim_data.get("rows", {})
            # Group directions sharing a row so each row is drawn only once
            row_to_dirs = {}
            for direction, row_idx in rows.items():
                row_to_dirs.setdefault(row_idx, []).append(direction)

            for row_idx, dirs in row_to_dirs.items():
                # Prefer front-facing ("down") if multiple directions share the row
                direction = "down" if "down" in dirs else dirs[0]
                fy = row_idx * frame_h
                for f_idx in range(frame_count):
                    fx = f_idx * frame_w
                    tile = FrameCanvas(frame_w, frame_h)
                    pose = Pose(anim_name, direction, f_idx)
                    handler(tile, pose, anim_name, f_idx)
                    if pose.angle:
                        tile = rotate_fall(tile, pose.angle, pose.fall_pivot_y)
                    stamp_frame(canvas, tile, fx, fy)

        out_path = os.path.join(out_dir, f"{layer}.png")
        write_png(out_path, sheet_w, sheet_h, canvas.data)
        print(f"Generated {out_path} ({sheet_w}x{sheet_h})")


if __name__ == "__main__":
    main()
