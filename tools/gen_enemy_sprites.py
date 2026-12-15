#!/usr/bin/env python3
"""
tools/gen_enemy_sprites.py

Procedurally draws the original sprite sheets for the Floor 1 enemies:
ash_stalker (ash-grey humanoid predator), bog_slime (blue-black gel) and
cinder_bat (ember-orange bat).

The sheets are written to assets/characters/<enemy_id>/body.png. The PNG writer
is reused from tools/gen_placeholder_sprites.py.
"""

import argparse
import json
import math
import os
import sys

# Keep the tools/ folder free of __pycache__ when this script imports the PNG writer.
sys.dont_write_bytecode = True

from gen_placeholder_sprites import Canvas, write_png


# --- drawing helpers ------------------------------------------------------------------


class PixelCanvas(Canvas):
    """Canvas with antialias-free ellipse and polygon fills for pixel art."""

    def fill_ellipse(self, cx: float, cy: float, rx: float, ry: float, r: int, g: int, b: int, a: int = 255) -> None:
        if rx <= 0 or ry <= 0:
            return
        for py in range(int(round(cy - ry)), int(round(cy + ry)) + 1):
            rel = (py - cy) / ry
            span = rx * math.sqrt(max(0.0, 1.0 - rel * rel))
            for px in range(int(round(cx - span)), int(round(cx + span)) + 1):
                self.set_pixel(px, py, r, g, b, a)

    def fill_poly(self, points: list, r: int, g: int, b: int, a: int = 255) -> None:
        if len(points) < 3:
            return
        ys = [p[1] for p in points]
        for py in range(int(math.floor(min(ys))), int(math.ceil(max(ys))) + 1):
            crossings = []
            count = len(points)
            for i in range(count):
                x1, y1 = points[i]
                x2, y2 = points[(i + 1) % count]
                if y1 == y2:
                    continue
                if (y1 <= py < y2) or (y2 <= py < y1):
                    t = (py - y1) / (y2 - y1)
                    crossings.append(x1 + t * (x2 - x1))
            crossings.sort()
            for i in range(0, len(crossings) - 1, 2):
                for px in range(int(round(crossings[i])), int(round(crossings[i + 1])) + 1):
                    self.set_pixel(px, py, r, g, b, a)


def stroke_poly(canvas: PixelCanvas, points: list, color: tuple, thickness: int = 1) -> None:
    count = len(points)
    for i in range(count):
        x1, y1 = points[i]
        x2, y2 = points[(i + 1) % count]
        canvas.draw_line(int(x1), int(y1), int(x2), int(y2), *color, thickness=thickness)


# --- ash stalker ----------------------------------------------------------------------

ASH_OUTLINE = (35, 29, 42, 255)
ASH_DARK = (60, 50, 62, 255)
ASH_MID = (91, 83, 93, 255)
ASH_LIGHT = (125, 108, 116, 255)
ASH_RIM = (155, 137, 141, 255)
ASH_CLAW = (177, 154, 146, 255)
ASH_EYE = (249, 163, 95, 255)
ASH_SHADOW = (32, 24, 37, 106)

ASH_FACING = {"up": (0, -1), "left": (-1, 0), "down": (0, 1), "right": (1, 0)}
ASH_WALK = (
    (-11, 0, 10, 7, 0), (-7, 0, 13, 3, 2), (-1, 0, 10, 0, 4),
    (6, 4, 3, 0, 3), (12, 8, -5, 0, 1), (13, 3, -9, 0, 2),
    (9, 0, -12, 0, 4), (2, 0, -8, 4, 3), (-7, 0, 1, 8, 1),
)
ASH_SLASH = ((-5, 3, 3), (-9, 0, 10), (8, -3, 30), (17, 3, 41), (11, 5, 29), (4, 2, 16))
ASH_HURT = ((-4, 2), (-10, 0), (-13, 5), (-8, 8), (-4, 4), (-1, 2))
ASH_DEATH = ((-6, 5), (-8, 13), (2, 25), (12, 39), (23, 51), (26, 52))


class BoundedPoseCanvas(PixelCanvas):
    def __init__(self, width: int, height: int, frame_w: int, frame_h: int, drawer) -> None:
        super().__init__(width, height)
        self.drawer = drawer
        self.frame_w = frame_w
        self.frame_h = frame_h
        self.frame_x = 0
        self.frame_y = 0
        self.pose = ""

    def draw_pose(self, x: int, y: int, anim: str, direction: str, frame: int) -> None:
        self.frame_x = x
        self.frame_y = y
        self.pose = f"{self.drawer.__name__} {anim} {direction} frame {frame}"
        self.drawer(self, x, y, anim, direction, frame)

    def _check_pixel(self, x: int, y: int) -> None:
        local_x, local_y = x - self.frame_x, y - self.frame_y
        if not (0 <= local_x < self.frame_w and 0 <= local_y < self.frame_h):
            raise ValueError(f"{self.pose}: pixel ({local_x}, {local_y}) outside frame at sheet ({x}, {y})")

    def set_pixel(self, x: int, y: int, r: int, g: int, b: int, a: int = 255) -> None:
        self._check_pixel(x, y)
        super().set_pixel(x, y, r, g, b, a)

    def fill_rect(self, x: int, y: int, w: int, h: int, r: int, g: int, b: int, a: int = 255) -> None:
        if w > 0 and h > 0:
            self._check_pixel(x, y)
            self._check_pixel(x + w - 1, y + h - 1)
        super().fill_rect(x, y, w, h, r, g, b, a)


def ash_patch(canvas, anchor, color, *points, mirror=1, vertical=1):
    x, y = anchor
    canvas.fill_poly([(x + dx * mirror, y + dy * vertical) for dx, dy in points], *color)


def ash_limb(canvas, joint, bend, tip, width, color):
    for start, end in ((joint, bend), (bend, tip)):
        canvas.draw_line(*start, *end, *ASH_OUTLINE, thickness=width)
        canvas.draw_line(*start, *end, *color, thickness=width - 4)
    light_end = ((joint[0] + bend[0]) // 2, (joint[1] + bend[1]) // 2)
    if color != ASH_DARK:
        canvas.draw_line(*joint, *light_end, *ASH_LIGHT, thickness=3)


def ash_leg(canvas, hip, foot, toe, color):
    x, y = foot
    hock = ((hip[0] + x) // 2 - toe * 5, y - min(13, (y - hip[1]) // 2))
    ash_limb(canvas, hip, hock, (x, y - 4), 11, color)
    ash_patch(canvas, foot, ASH_OUTLINE, (-7, 0), (-4, -7), (4, -8), (11, -3), (10, 0), mirror=toe)
    ash_patch(canvas, foot, color, (-4, -2), (0, -6), (5, -5), (8, -2), mirror=toe)
    ash_patch(canvas, foot, ASH_RIM, (4, -4), (8, -4), (10, -2), (5, -2), mirror=toe)


def ash_arm(canvas, shoulder, elbow, hand, claw_dir, color, claw_vertical=1):
    ash_limb(canvas, shoulder, elbow, hand, 13, color)
    ash_patch(canvas, hand, ASH_OUTLINE, (-6, -4), (3, -6), (8, 0), (10, 9), (5, 8),
              (2, 12), (-1, 8), (-5, 10), (-6, 3), mirror=claw_dir, vertical=claw_vertical)
    ash_patch(canvas, hand, ASH_LIGHT, (-4, -3), (2, -4), (6, 1), (3, 4), (-3, 3), mirror=claw_dir, vertical=claw_vertical)
    ash_patch(canvas, hand, ASH_CLAW, (4, 2), (7, 3), (9, 8), (6, 7), mirror=claw_dir, vertical=claw_vertical)
    ash_patch(canvas, hand, ASH_CLAW, (-1, 4), (3, 4), (2, 9), (0, 8), mirror=claw_dir, vertical=claw_vertical)


def ash_head(canvas, head, direction, fallen):
    facing_x, _ = ASH_FACING[direction]
    if facing_x:
        ash_patch(canvas, head, ASH_OUTLINE, (-15, -3), (-18, -13), (-7, -8), (0, -11),
                  (9, -7), (12, 0), (20, 6), (15, 13), (3, 15), (-9, 9), mirror=facing_x)
        ash_patch(canvas, head, ASH_RIM, (-13, -8), (-6, -5), (0, -8), (8, -4),
                  (12, 2), (4, 0), (-3, 3), (-10, 2), mirror=facing_x)
        ash_patch(canvas, head, ASH_LIGHT, (-12, 3), (-5, 5), (6, 6), (16, 7),
                  (12, 10), (3, 12), (-7, 8), mirror=facing_x)
        eye = ASH_DARK if fallen else ASH_EYE
        ash_patch(canvas, head, eye, (2, 3), (10, 2), (9, 5), (4, 6), mirror=facing_x)
        return

    ash_patch(canvas, head, ASH_OUTLINE, (-17, -12), (-7, -7), (1, -11), (8, -8), (16, -13),
              (15, 1), (18, 6), (10, 13), (0, 17), (-12, 12), (-18, 5))
    ash_patch(canvas, head, ASH_RIM, (-14, -8), (-6, -4), (1, -8), (8, -5), (13, -9),
              (12, 0), (6, 1), (0, -1), (-8, 3), (-14, 1))
    if direction == "up":
        ash_patch(canvas, head, ASH_LIGHT, (-13, 3), (-6, 1), (1, 3), (11, 0), (14, 5),
                  (7, 10), (2, 14), (-7, 9))
        return

    ash_patch(canvas, head, ASH_LIGHT, (-14, 7), (-8, 8), (-2, 5), (3, 5), (9, 8),
              (13, 6), (9, 12), (1, 14), (-7, 12))
    eye = ASH_DARK if fallen else ASH_EYE
    ash_patch(canvas, head, eye, (-12, 4), (-4, 3), (-5, 6), (-10, 7))
    ash_patch(canvas, head, eye, (4, 3), (12, 4), (10, 7), (5, 6))


def ash_torso(canvas, shoulders, hip, width, direction):
    x, y = shoulders
    hx, hy = hip
    canvas.fill_poly([(x - width - 8, y + 4), (x - width - 4, y - 8), (x - 8, y - 5),
                      (x + 5, y - 8), (x + width + 3, y - 9), (x + width + 8, y + 4),
                      (hx + 10, hy - 3), (hx + 9, hy + 7), (hx - 10, hy + 7),
                      (hx - 14, hy - 2)], *ASH_OUTLINE)
    canvas.fill_poly([(x - width - 4, y + 2), (x - width, y - 4), (x + 6, y - 4),
                      (x + width + 2, y - 5), (x + width + 4, y + 3), (hx + 7, hy + 3),
                      (hx - 7, hy + 3), (hx - 10, hy - 3)], *ASH_MID)
    canvas.fill_poly([(x - width, y - 3), (x - 5, y - 4), (x + width, y - 4),
                      (x + width - 4, y + 4), (hx + 8, (y + hy) // 2),
                      (hx - 4, (y + hy) // 2 + 3), (x - 9, y + 5)], *ASH_LIGHT)
    ash_patch(canvas, shoulders, ASH_RIM, (-width - 2, 1), (-width + 2, -3), (-7, -3),
              (-9, 2), (-width, 5))
    ash_patch(canvas, shoulders, ASH_DARK, (width - 5, 1), (width + 3, -4), (width + 5, 3),
              (width, 8), (width - 5, 6))
    if direction == "up":
        ash_patch(canvas, shoulders, ASH_RIM, (4, -1), (12, 0), (10, 4), (5, 7))
        canvas.fill_poly([(x - 4, y), (x + 3, y + 1), (hx + 3, hy - 2),
                          (hx - 1, hy), (x - 2, y + 11)], *ASH_DARK)
    else:
        ash_patch(canvas, shoulders, ASH_RIM, (-2, 2), (4, 0), (9, 2), (4, 5))
        canvas.fill_poly([(x - width, y + 4), (x - 4, y + 7), (x + 3, y + 5),
                          (hx + 3, hy - 5), (hx - 5, hy - 1)], *ASH_DARK)


def draw_ash_stalker_frame(canvas: PixelCanvas, fx: int, fy: int, anim: str, direction: str, frame: int) -> None:
    cx, ground = fx + 64, fy + 124
    dx, dy = ASH_FACING[direction]
    side = dx or (1 if dy > 0 else -1)
    canvas.fill_ellipse(cx, ground - 3, 30, 5, *ASH_SHADOW)
    if anim == "death":
        _draw_ash_stalker_fallen(canvas, cx, ground, direction, frame)
        return

    lean, drop, reach = 0, frame * 2, 0
    back_step, back_lift, near_step, near_lift = 0, 0, 0, 0
    if anim == "walk":
        back_step, back_lift, near_step, near_lift, drop = ASH_WALK[frame]
        lean = 4
    elif anim == "slash":
        lean, drop, reach = ASH_SLASH[frame]
        near_step = max(0, lean)
    elif anim == "hurt":
        lean, drop = ASH_HURT[frame]
        reach = -lean

    sx = cx + dx * lean
    sy = ground - 61 + drop + dy * (lean // 4)
    hip = (cx + dx * (lean // 3), ground - 29 + drop // 2)
    head = (sx + dx * 15 + dy * drop, max(fy + 45, sy - 17 + dy * 4))
    width = 11 if dx else 17
    far_x, near_x = sx - side * width, sx + side * width
    back_foot = (cx - side * 12 + dx * back_step, min(ground, ground - back_lift + dy * (back_step // 5)))
    near_foot = (cx + side * 10 + dx * near_step, min(ground, ground - near_lift + dy * (near_step // 5)))
    far_hand = (far_x - side * 9 + dx * (near_step // 2), sy + 28 + dy * (near_step // 2))
    hand = (near_x + side * 5 - dx * (near_step // 2), sy + 27 - dy * (near_step // 2))
    if anim == "slash":
        hand = (sx + side * 14 + dx * (reach - 24), sy + 12 + dy * (reach - 14))
    elif anim == "hurt":
        hand = (near_x + side * (6 + reach // 2), sy + 15 - reach)

    ash_leg(canvas, (hip[0] - side * 6, hip[1] - 3), back_foot, dx or -side, ASH_DARK)
    ash_arm(canvas, (far_x, sy + 1), (far_x - side * 7, sy + 13), far_hand, -side, ASH_DARK)
    if direction == "up":
        if anim == "slash":
            hand = (near_x - reach // 2, max(fy + 45, hand[1]))
            ash_arm(canvas, (near_x, sy), (near_x - 8, sy + 7), hand, side, ASH_MID, -1)
        else:
            ash_arm(canvas, (near_x, sy), (near_x + side * 6, sy + 10), hand, side, ASH_MID)
    ash_leg(canvas, (hip[0] + side * 6, hip[1]), near_foot, dx or side, ASH_MID)
    ash_torso(canvas, (sx, sy), hip, width, direction)
    ash_head(canvas, head, direction, False)
    if direction != "up":
        elbow = (near_x + side * 7 + dx * (reach // 3), sy + 15)
        ash_arm(canvas, (near_x, sy + 2), elbow, hand, side, ASH_MID)


def _draw_ash_stalker_fallen(canvas: PixelCanvas, cx: int, ground: int, direction: str, frame: int) -> None:
    dx, dy = ASH_FACING[direction]
    side = dx or dy
    pitch, drop = ASH_DEATH[frame]
    sx = cx + side * pitch
    sy = ground - 65 + drop
    hip = (cx - side * (drop // 9), ground - 29 + drop // 3)
    head = (sx + dx * 9, min(ground - 15, sy - max(3, 15 - drop // 3)))
    hand_y = min(ground - 10, sy + 29)
    elbow_y = min(ground - 4, sy + 9)
    ash_leg(canvas, (hip[0] - side * 5, hip[1]), (cx - side * 12, ground - 3), -side, ASH_DARK)
    ash_arm(canvas, (sx - side * 10, sy), (sx - side * 14, elbow_y),
            (sx - side * 19, hand_y - 4), -side, ASH_DARK)
    ash_leg(canvas, (hip[0] + side * 3, hip[1]), (cx - side * (drop // 3), ground), -side, ASH_MID)
    ash_torso(canvas, (sx, sy), hip, 10, direction)
    ash_head(canvas, head, direction, frame >= 3)
    ash_arm(canvas, (sx + side * 10, sy + 2), (sx + side * 15, elbow_y),
            (sx + side * 11, hand_y), side, ASH_MID)


# --- bog slime ------------------------------------------------------------------------

SLIME_SHADOW = (16, 20, 33, 102)
SLIME_OUTLINE = (22, 24, 42, 255)
SLIME_DARK = (39, 45, 72, 255)
SLIME_MID = (48, 69, 104, 255)
SLIME_LIGHT = (57, 99, 136, 255)
SLIME_TOP = (88, 144, 171, 255)
SLIME_RIM = (126, 185, 198, 255)
SLIME_GLINT = (179, 223, 221, 255)
SLIME_SEDIMENT = (87, 69, 100, 255)

SLIME_POSES = {
    "idle": ((33, 47, 0), (31, 50, 1)),
    "walk": ((34, 45, 0), (32, 49, 2), (29, 55, 5), (30, 53, 6),
             (32, 48, 4), (35, 43, 1), (37, 40, -2), (36, 42, -2), (35, 44, -1)),
    "slash": ((36, 41, -2), (38, 38, -4), (31, 54, 2),
              (27, 59, 8), (30, 51, 5), (34, 45, 1)),
    "hurt": ((34, 45, -1), (37, 38, -4), (38, 34, -6),
             (36, 39, -3), (34, 44, -1), (33, 47, 0)),
    "death": ((34, 45, -1), (36, 37, -3), (38, 29, -4),
              (40, 20, -3), (42, 13, -2), (44, 10, -1)),
}
SLIME_FACING = {"up": (0, -1), "left": (-1, 0), "down": (0, 1), "right": (1, 0)}


def draw_bog_slime_frame(canvas: PixelCanvas, fx: int, fy: int, anim: str, direction: str, frame: int) -> None:
    cx, ground = fx + 64, fy + 124
    width, height, pull = SLIME_POSES[anim][frame]
    face_x, face_y = SLIME_FACING[direction]
    lean = face_x * (pull + 3)
    crown = height - round(face_y * pull * 0.5)

    canvas.fill_ellipse(cx, ground, width - 3, 2, *SLIME_SHADOW)

    def cluster(points: tuple, color: tuple) -> None:
        pixels = []
        for x, y in points:
            px = cx + round(x * width / 32 + lean * y / 48)
            py = ground - round(y * crown / 48)
            pixels.append((px, py))
        canvas.fill_poly(pixels, *color)

    cluster(((-32, 4), (-31, 10), (-26, 15), (-24, 26), (-19, 36), (-12, 45),
             (-4, 48), (5, 48), (14, 44), (20, 37), (24, 29), (26, 19),
             (31, 12), (32, 7), (28, 3), (21, 1), (8, 1), (1, 0),
             (-18, 1), (-28, 2)), SLIME_OUTLINE)
    cluster(((-29, 6), (-28, 10), (-23, 15), (-22, 25), (-17, 35), (-10, 43),
             (-3, 45), (6, 45), (13, 41), (18, 35), (22, 27), (24, 18),
             (29, 11), (29, 7), (20, 4), (7, 4), (-1, 3), (-18, 4), (-26, 4)), SLIME_DARK)
    cluster(((-23, 12), (-20, 19), (-20, 26), (-15, 35), (-9, 42), (0, 45),
             (8, 43), (15, 37), (18, 30), (19, 23), (23, 18), (20, 13),
             (9, 10), (1, 12), (-6, 9), (-16, 10)), SLIME_MID)
    cluster(((-18, 25), (-15, 33), (-10, 39), (-4, 43), (4, 43), (10, 40),
             (13, 35), (10, 31), (3, 33), (-3, 30), (-6, 23), (-13, 20)), SLIME_LIGHT)
    cluster(((-16, 31), (-12, 37), (-6, 41), (2, 42), (6, 40), (5, 38),
             (-2, 38), (-7, 35), (-10, 30)), SLIME_TOP)
    cluster(((-11, 36), (-7, 40), (-2, 41), (2, 40), (1, 39), (-6, 38), (-8, 35)), SLIME_RIM)
    cluster(((-27, 8), (-23, 12), (-15, 10), (-9, 10), (-7, 7), (-19, 6)), SLIME_LIGHT)
    cluster(((8, 5), (16, 8), (23, 11), (27, 10), (24, 6), (16, 5)), SLIME_MID)
    if anim == "death" and frame >= 3:
        _draw_bog_slime_puddle(canvas, cx, ground, face_x, face_y, frame)
        return

    _draw_slime_details(canvas, cx, ground, width, crown, lean, face_x, face_y, anim, frame)


def _draw_slime_details(canvas: PixelCanvas, cx: int, ground: int, width: int, height: int,
                       lean: int, face_x: int, face_y: int, anim: str, frame: int) -> None:
    for x, y, radius in ((-17, 19, 3), (10, 35, 4), (16, 16, 3), (-5, 26, 2)):
        bx = cx + round(x * width / 32 + lean * y / 48)
        by = ground - round(y * height / 48)
        canvas.fill_ellipse(bx, by, radius + 1, radius, *SLIME_DARK)
        canvas.fill_ellipse(bx, by, radius - 1, radius - 1, *SLIME_LIGHT)
        canvas.fill_rect(bx - radius + 1, by - radius + 1, 2, 1, *SLIME_RIM)
    for x, y, size in ((-18, 12, 4), (18, 10, 3), (7, 13, 2)):
        bx = cx + round(x * width / 32)
        by = ground - round(y * height / 48)
        canvas.fill_rect(bx, by, size, 2, *SLIME_SEDIMENT)
        canvas.fill_rect(bx - 2, by + 2, 2, 1, *SLIME_SEDIMENT)

    if face_y < 0:
        bx, by = cx + round(lean * 0.5), ground - round(height * 0.53)
        canvas.fill_ellipse(bx, by, 8, 4, *SLIME_DARK)
        canvas.fill_ellipse(bx - 1, by - 1, 5, 2, *SLIME_LIGHT)
        canvas.fill_rect(bx - 4, by - 2, 3, 1, *SLIME_TOP)
        return

    eye_x = cx + face_x * 12 + round(lean * 0.5)
    eye_y = ground - round(height * (0.54 - face_y * 0.06))
    closed = anim == "hurt" and frame in (1, 2, 3)
    for offset in ((-8, 8) if face_y > 0 else (0,)):
        x = eye_x + offset
        canvas.fill_ellipse(x, eye_y, 6, 4 if closed else 6, *SLIME_OUTLINE)
        if closed:
            canvas.draw_line(x - 3, eye_y + 1, x + 3, eye_y - 1, *SLIME_RIM, thickness=2)
        else:
            canvas.fill_ellipse(x - 1, eye_y - 1, 4, 4, *SLIME_RIM)
            canvas.fill_rect(x + face_x - 1, eye_y - 2, 3, 5, *SLIME_DARK)
            canvas.fill_rect(x - 3, eye_y - 3, 2, 2, *SLIME_GLINT)

    strike = anim == "slash" and frame in (2, 3, 4)
    mouth_x = eye_x + face_x * 3
    mouth_y = eye_y + (7 if height < 38 else 9)
    canvas.fill_ellipse(mouth_x, mouth_y, 6 if face_y > 0 else 4, 3 if strike else 1, *SLIME_OUTLINE)
    if strike:
        canvas.fill_rect(mouth_x - 3, mouth_y + 1, 5, 1, *SLIME_TOP)


def _draw_bog_slime_puddle(canvas: PixelCanvas, cx: int, ground: int, face_x: int, face_y: int, frame: int) -> None:
    core_x = cx + face_x * (9 + frame)
    core_y = ground - (8 - frame + 2 * face_y)
    canvas.fill_ellipse(core_x, core_y, 9, 2, *SLIME_DARK)
    canvas.fill_rect(core_x - 5, core_y - 1, 6, 1, *SLIME_TOP)
    canvas.fill_rect(core_x + 3, core_y, 2, 1, *SLIME_RIM)
    canvas.fill_rect(cx - 22, ground - 4, 5, 1, *SLIME_RIM)
    canvas.fill_rect(cx + 18, ground - 3, 5, 1, *SLIME_SEDIMENT)


# --- cinder bat -----------------------------------------------------------------------

BAT_OUTLINE = (38, 21, 29, 255)
BAT_DARK = (95, 37, 42, 255)
BAT_FUR = (170, 61, 40, 255)
BAT_RUFF = (233, 119, 62, 255)
BAT_COAL = (116, 45, 54, 255)
BAT_MEMBRANE = (173, 65, 61, 255)
BAT_RIB = (230, 108, 68, 255)
BAT_GLOW = (255, 201, 109, 255)
BAT_FANG = (251, 223, 176, 255)
BAT_SHADOW = (29, 19, 30, 110)

BAT_FACING = {"up": (0, -1), "left": (-1, 0), "down": (0, 1), "right": (1, 0)}
BAT_POSES = {
    "idle": ((0, 72, 43, -10, 15), (0, 76, 26, -37, 12)),
    "walk": (
        (0, 73, 45, -8, 16), (0, 70, 39, -17, 13), (0, 67, 29, -27, 9),
        (0, 69, 35, -20, 11), (0, 74, 47, -4, 16), (0, 78, 40, 10, 18),
        (0, 79, 27, 20, 12), (0, 77, 25, 8, 10), (0, 75, 35, -4, 14),
    ),
    "slash": (
        (-4, 70, 34, -20, 14), (-7, 67, 27, -29, 13), (7, 75, 39, -15, 12),
        (12, 79, 46, 0, 14), (5, 78, 36, 9, 16), (1, 74, 32, -10, 13),
    ),
    "hurt": (
        (-2, 72, 42, -3, 17), (-6, 77, 34, 4, 16), (-8, 82, 21, -6, 12),
        (-5, 87, 25, 3, 13), (-2, 82, 29, -14, 12), (0, 77, 37, -12, 14),
    ),
    "death": (
        (-2, 76, 39, -10, 14), (-4, 85, 32, 3, 17), (-3, 95, 24, 10, 12),
        (0, 105, 31, 4, 9), (0, 112, 37, 1, 6), (0, 115, 34, -1, 5),
    ),
}


def _bat_patch(canvas, x, y, side, points, color):
    canvas.fill_poly([(x + side * dx, y + dy) for dx, dy in points], *color)


def _draw_bat_wing(canvas, x, y, side, reach, lift, fan, far):
    hand = (reach * 3 // 5, lift * 3 // 4 - fan // 2)
    tip = (reach, lift)
    outer = (reach - fan // 2, lift + fan)
    inner = (reach * 5 // 8, lift // 3 + fan)
    root = (2, fan // 3)
    points = (
        (2, -5), (reach // 4, -8), hand, tip,
        (reach - fan // 2 - 2, lift + fan // 2), outer,
        (reach * 3 // 4 - 3, lift // 2 + fan // 2), inner,
        (reach // 3, fan // 2), root,
    )
    membrane = BAT_COAL if far else BAT_MEMBRANE
    rib = BAT_FUR if far else BAT_RIB
    _bat_patch(canvas, x, y, side, points, membrane)
    stroke_poly(canvas, [(x + side * dx, y + dy) for dx, dy in points], BAT_OUTLINE)
    _bat_patch(canvas, x, y, side, (root, hand, inner, (reach // 3, fan // 2)), BAT_DARK)
    _bat_patch(canvas, x, y, side, ((5, -3), hand, (tip[0] - 3, tip[1]), (hand[0], hand[1] + 3)), rib)
    _bat_patch(canvas, x, y, side, (hand, (hand[0] + 3, hand[1] + 2), (outer[0] - 2, outer[1] - 3)), rib)


def _draw_bat_body(canvas, x, y, facing, striking):
    dx, dy = facing
    side = dx if dx else 1
    for foot in (-1, 1):
        paw_x = x + 4 * foot + dx * (7 if striking else 2)
        paw_y = y + 10 + dy * (5 if striking else 1)
        canvas.draw_line(x + 3 * foot, y + 4, paw_x, paw_y, *BAT_OUTLINE, thickness=3)
        canvas.set_pixel(paw_x, paw_y, *BAT_FANG)
    canvas.fill_ellipse(x, y, 9, 10, *BAT_OUTLINE)
    canvas.fill_ellipse(x, y, 7, 8, *BAT_FUR)
    ruff = BAT_DARK if dy < 0 else BAT_RUFF
    _bat_patch(canvas, x, y, side, ((-7, -3), (5, -5), (7, 1), (4, 6), (2, 3), (-1, 7), (-5, 3)), ruff)
    _draw_bat_head(canvas, x + 6 * dx, y - 10 + 3 * dy, facing, striking)


def _draw_bat_head(canvas, x, y, facing, striking):
    dx, dy = facing
    for side in (-1, 1):
        height = 12 + 2 * side * dx
        _bat_patch(canvas, x, y, side, ((2, -3), (6, -height), (9, -height + 1), (10, -3), (8, 2)), BAT_OUTLINE)
        _bat_patch(canvas, x, y, side, ((4, -4), (7, 2 - height), (8, -4), (7, -2)), BAT_RUFF)
    canvas.fill_ellipse(x, y, 9, 7, *BAT_OUTLINE)
    canvas.fill_ellipse(x, y - 1, 7, 5, *BAT_FUR)
    if dy < 0:
        _bat_patch(canvas, x, y, 1, ((-6, -3), (-2, -5), (4, -4), (6, -2), (1, 2)), BAT_RUFF)
        return
    canvas.fill_ellipse(x + 5 * dx, y + 2, 4, 3, *BAT_DARK)
    eyes = (dx * 5,) if dx else (-4, 4)
    for eye in eyes:
        canvas.fill_rect(x + eye - 1, y - 2, 3, 2, *BAT_GLOW)
        canvas.set_pixel(x + eye, y + 3 + int(striking), *BAT_FANG)
    canvas.set_pixel(x + 6 * dx, y + 1, *BAT_OUTLINE)


def _draw_bat_fallen(canvas, x, y, facing, frame):
    dx, dy = facing
    canvas.fill_ellipse(x, y - 1, 11, 6 + (5 - frame), *BAT_OUTLINE)
    canvas.fill_ellipse(x - 2 * dx, y - 2, 8, 4 + (5 - frame), *BAT_FUR)
    head_x = x + 9 * dx
    head_y = y - 2 + 2 * dy
    canvas.fill_ellipse(head_x, head_y, 7, 4, *BAT_OUTLINE)
    canvas.fill_ellipse(head_x, head_y - 1, 5, 2, *BAT_DARK)
    if dy >= 0:
        canvas.draw_line(head_x + 2 * dx - 1, head_y, head_x + 2 * dx + 1, head_y, *BAT_RUFF)


def draw_cinder_bat_frame(canvas: PixelCanvas, fx: int, fy: int, anim: str, direction: str, frame: int) -> None:
    cx, ground = fx + 64, fy + 120
    travel, height, reach, lift, fan = BAT_POSES[anim][frame]
    facing = BAT_FACING[direction]
    dx, dy = facing
    x, y = cx + dx * travel, fy + height + dy * travel // 2
    canvas.fill_ellipse(cx, ground, 20, 5, *BAT_SHADOW)
    for side in (-1, 1):
        far = side == dx
        wing_reach = reach - 10 if far else reach
        wing_lift = lift - 6 if far else lift
        _draw_bat_wing(canvas, x + side * 3, y - 2, side, wing_reach, wing_lift, fan, far)
    if anim == "death" and frame >= 4:
        _draw_bat_fallen(canvas, x, y, facing, frame)
    else:
        _draw_bat_body(canvas, x, y, facing, anim == "slash" and frame in (2, 3))


# --- sheet generation -----------------------------------------------------------------

DRAWERS = {
    "ash_stalker": draw_ash_stalker_frame,
    "bog_slime": draw_bog_slime_frame,
    "cinder_bat": draw_cinder_bat_frame,
}

## Same sheet shape as the placeholder art: 13 frame columns and 21 rows (up to the hurt
## row). The idle rows (21-24) stay outside the sheet on purpose, so CharacterAppearance
## fills them from walk frame 0 (layout "idle.fallback").
SHEET_COLS = 13
SHEET_ROWS = 21


def generate_sheet(layout: dict, drawer) -> PixelCanvas:
    frame_w = int(layout.get("frame_width", 64))
    frame_h = int(layout.get("frame_height", 64))
    animations = layout.get("animations", {})
    sheet_rows = SHEET_ROWS
    bounded = drawer in (draw_ash_stalker_frame, draw_cinder_bat_frame)
    if bounded or drawer == draw_bog_slime_frame:
        sheet_rows = 1 + max(row for info in animations.values() for row in info["rows"].values())
    sheet_cols = SHEET_COLS
    if bounded:
        sheet_cols = max(info["frame_count"] for info in animations.values())
        canvas = BoundedPoseCanvas(sheet_cols * frame_w, sheet_rows * frame_h, frame_w, frame_h, drawer)
    else:
        canvas = PixelCanvas(sheet_cols * frame_w, sheet_rows * frame_h)

    for anim_name, anim_data in animations.items():
        if anim_data.get("source_anim"):
            continue  # alias (death -> hurt) reuses the source rows
        frame_count = int(anim_data.get("frame_count", 1))
        row_to_dirs = {}
        for direction, row_idx in anim_data.get("rows", {}).items():
            row_to_dirs.setdefault(int(row_idx), []).append(direction)
        for row_idx, dirs in row_to_dirs.items():
            direction = "down" if "down" in dirs else dirs[0]
            fy = row_idx * frame_h
            for frame in range(frame_count):
                fx = frame * frame_w
                if isinstance(canvas, BoundedPoseCanvas):
                    canvas.draw_pose(fx, fy, anim_name, direction, frame)
                else:
                    drawer(canvas, fx, fy, anim_name, direction, frame)
    return canvas


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate the Floor 1 enemy sprite sheets.")
    parser.add_argument(
        "--enemies",
        default="",
        help="Comma-separated enemy ids to regenerate (default: every enemy with a drawer).",
    )
    args = parser.parse_args()
    only = {x.strip() for x in args.enemies.split(",") if x.strip()}

    script_dir = os.path.dirname(os.path.abspath(__file__))
    root_dir = os.path.dirname(script_dir)
    for enemy_id, drawer in DRAWERS.items():
        if only and enemy_id not in only:
            continue
        with open(os.path.join(root_dir, "data", "sprites", f"layout_{enemy_id}.json"), "r", encoding="utf-8") as f:
            enemy_layout = json.load(f)
        canvas = generate_sheet(enemy_layout, drawer)
        out_path = os.path.join(root_dir, "assets", "characters", enemy_id, "body.png")
        write_png(out_path, canvas.width, canvas.height, canvas.data)
        print(f"Generated {out_path} ({canvas.width}x{canvas.height})")


if __name__ == "__main__":
    sys.exit(main())
