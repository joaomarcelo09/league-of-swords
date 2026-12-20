#!/usr/bin/env python3
"""
tools/gen_skill_icons.py

Procedurally draws the original 32x32 HUD skill icons for every `icon` id used by
data/skills.json (assets/ui/icons/<icon_id>.png).

The art is neutral (light greys plus a dark outline) because HUD draws it tinted by
the colour of the icon's data/icons.json entry. Shapes are original and use a shared shaded palette.
Python standard library only; output is deterministic (no random values).
"""

import argparse
import json
import math
import os
import sys

# Keep the tools/ folder free of __pycache__ when importing the PNG writer.
sys.dont_write_bytecode = True

from gen_placeholder_sprites import Canvas, write_png

ICON_PX = 32

OUTLINE = (26, 28, 38, 255)
SHADOW = (92, 105, 126, 255)
MID = (170, 184, 206, 255)
LIGHT = (226, 234, 248, 255)
WHITE = (255, 255, 255, 255)


class IconCanvas(Canvas):
    """Canvas with antialias-free ellipse, polygon and erase helpers for pixel art."""

    def fill_ellipse(self, cx: float, cy: float, rx: float, ry: float, color: tuple) -> None:
        if rx <= 0 or ry <= 0:
            return
        for py in range(int(round(cy - ry)), int(round(cy + ry)) + 1):
            rel = (py - cy) / ry
            span = rx * math.sqrt(max(0.0, 1.0 - rel * rel))
            for px in range(int(round(cx - span)), int(round(cx + span)) + 1):
                self.set_pixel(px, py, *color)

    def erase_ellipse(self, cx: float, cy: float, rx: float, ry: float) -> None:
        self.fill_ellipse(cx, cy, rx, ry, (0, 0, 0, 0))

    def fill_poly(self, points: list, color: tuple) -> None:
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
                    self.set_pixel(px, py, *color)


def arc_points(cx: float, cy: float, rx: float, ry: float, start_deg: float, end_deg: float, steps: int = 24) -> list:
    points = []
    for i in range(steps + 1):
        angle = math.radians(start_deg + (end_deg - start_deg) * float(i) / float(steps))
        points.append((cx + math.cos(angle) * rx, cy + math.sin(angle) * ry))
    return points


def stroke_poly(canvas: IconCanvas, points: list, color: tuple, thickness: int = 1) -> None:
    count = len(points)
    for i in range(count):
        x1, y1 = points[i]
        x2, y2 = points[(i + 1) % count]
        canvas.draw_line(int(round(x1)), int(round(y1)), int(round(x2)), int(round(y2)), *color, thickness=thickness)


def stroke_arc(canvas: IconCanvas, cx: float, cy: float, rx: float, ry: float, start_deg: float, end_deg: float, color: tuple, thickness: int = 1, steps: int = 24) -> None:
    stroke_poly(canvas, arc_points(cx, cy, rx, ry, start_deg, end_deg, steps), color, thickness)


def shape(canvas: IconCanvas, points: list, color: tuple) -> None:
    canvas.fill_poly(points, color)
    stroke_poly(canvas, points, OUTLINE)


def blade(canvas: IconCanvas) -> None:
    shape(canvas, [(6, 25), (9, 27), (15, 21), (12, 18)], SHADOW)
    shape(canvas, [(10, 17), (15, 22), (17, 20), (12, 15)], MID)
    shape(canvas, [(13, 16), (17, 20), (25, 8), (26, 5), (22, 6)], LIGHT)
    canvas.draw_line(16, 17, 23, 8, *WHITE)


def draw_crescent_sweep(canvas: IconCanvas) -> None:
    shape(canvas, [(7, 5), (5, 10), (4, 16), (6, 22), (11, 26), (18, 27), (24, 24), (27, 20), (22, 22), (16, 22), (11, 19), (9, 14), (9, 9)], MID)
    shape(canvas, [(6, 10), (5, 16), (7, 21), (11, 24), (17, 25), (22, 23), (16, 23), (11, 20), (8, 15), (8, 10)], LIGHT)
    canvas.draw_line(11, 24, 17, 25, *WHITE, thickness=2)


def draw_ember_lance(canvas: IconCanvas) -> None:
    shape(canvas, [(5, 25), (7, 27), (21, 13), (19, 11)], MID)
    shape(canvas, [(16, 13), (19, 8), (21, 4), (23, 8), (27, 5), (26, 11), (23, 16), (19, 18)], MID)
    shape(canvas, [(19, 14), (21, 9), (22, 12), (25, 9), (23, 15), (21, 16)], WHITE)
    canvas.draw_line(5, 19, 9, 15, *LIGHT, thickness=2)
    canvas.draw_line(11, 26, 15, 22, *LIGHT, thickness=2)


def draw_mending_gale(canvas: IconCanvas) -> None:
    shape(canvas, [(12, 5), (20, 5), (20, 11), (26, 11), (26, 19), (20, 19), (20, 25), (12, 25), (12, 19), (6, 19), (6, 11), (12, 11)], MID)
    shape(canvas, [(14, 7), (18, 7), (18, 13), (24, 13), (24, 17), (18, 17), (18, 23), (14, 23), (14, 17), (8, 17), (8, 13), (14, 13)], LIGHT)
    canvas.draw_line(15, 9, 15, 20, *WHITE, thickness=2)
    canvas.draw_line(5, 26, 10, 27, *MID, thickness=2)
    canvas.draw_line(22, 4, 27, 5, *MID, thickness=2)


def draw_shadow_step(canvas: IconCanvas) -> None:
    shape(canvas, [(12, 10), (17, 8), (21, 10), (22, 14), (26, 16), (25, 21), (20, 22), (18, 26), (12, 26), (13, 21), (9, 19)], MID)
    shape(canvas, [(13, 11), (17, 10), (20, 11), (20, 14), (23, 16), (20, 18), (17, 16), (15, 20), (11, 19)], LIGHT)
    canvas.draw_line(4, 13, 9, 13, *LIGHT, thickness=2)
    canvas.draw_line(3, 18, 7, 18, *MID, thickness=2)
    canvas.draw_line(6, 23, 10, 23, *LIGHT, thickness=2)
    canvas.draw_line(23, 7, 27, 7, *WHITE, thickness=2)


def draw_piercing_point(canvas: IconCanvas) -> None:
    shape(canvas, [(4, 24), (6, 27), (19, 15), (17, 12)], MID)
    shape(canvas, [(14, 14), (19, 18), (22, 14), (27, 5), (18, 10)], LIGHT)
    canvas.draw_line(17, 15, 25, 7, *WHITE, thickness=2)
    canvas.draw_line(21, 21, 26, 21, *MID, thickness=2)
    canvas.draw_line(24, 18, 24, 24, *MID, thickness=2)


def draw_guarding_cut(canvas: IconCanvas) -> None:
    shape(canvas, [(7, 7), (16, 4), (25, 7), (25, 16), (22, 22), (16, 27), (10, 22), (7, 16)], MID)
    shape(canvas, [(10, 9), (16, 7), (22, 9), (22, 16), (19, 21), (16, 23), (13, 21), (10, 16)], SHADOW)
    shape(canvas, [(10, 18), (12, 21), (22, 11), (21, 8)], LIGHT)
    canvas.draw_line(12, 19, 20, 11, *WHITE, thickness=2)


def draw_measured_thrust(canvas: IconCanvas) -> None:
    shape(canvas, [(6, 23), (9, 26), (22, 13), (19, 10)], MID)
    shape(canvas, [(17, 11), (21, 15), (26, 6), (25, 5)], LIGHT)
    canvas.draw_line(20, 12, 24, 7, *WHITE, thickness=2)
    shape(canvas, [(7, 17), (14, 24), (12, 26), (5, 19)], SHADOW)
    canvas.draw_line(5, 10, 12, 10, *MID, thickness=2)
    canvas.draw_line(5, 13, 9, 13, *LIGHT, thickness=2)


def draw_close_arc(canvas: IconCanvas) -> None:
    blade(canvas)
    shape(canvas, [(5, 8), (9, 5), (15, 4), (20, 5), (23, 8), (19, 7), (14, 7), (10, 9), (7, 13), (6, 17), (4, 16), (4, 12)], MID)
    canvas.draw_line(7, 9, 12, 6, *WHITE, thickness=2)


def draw_turning_blade(canvas: IconCanvas) -> None:
    blade(canvas)
    shape(canvas, [(4, 13), (5, 8), (9, 5), (15, 4), (18, 5), (16, 8), (11, 8), (8, 10), (7, 13)], MID)
    shape(canvas, [(28, 18), (27, 23), (23, 26), (17, 27), (14, 26), (16, 23), (21, 23), (24, 21), (25, 18)], MID)
    canvas.draw_line(7, 9, 11, 6, *WHITE, thickness=2)
    canvas.draw_line(24, 23, 20, 25, *WHITE, thickness=2)


DRAWERS = {
    "icon_crescent_sweep": draw_crescent_sweep,
    "icon_ember_lance": draw_ember_lance,
    "icon_mending_gale": draw_mending_gale,
    "icon_shadow_step": draw_shadow_step,
    "icon_piercing_point": draw_piercing_point,
    "icon_guarding_cut": draw_guarding_cut,
    "icon_measured_thrust": draw_measured_thrust,
    "icon_close_arc": draw_close_arc,
    "icon_turning_blade": draw_turning_blade,
}


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate the HUD skill icons.")
    parser.add_argument(
        "--icons",
        default="",
        help="Comma-separated icon ids to regenerate (default: every id used by data/skills.json).",
    )
    args = parser.parse_args()
    only = {x.strip() for x in args.icons.split(",") if x.strip()}

    script_dir = os.path.dirname(os.path.abspath(__file__))
    root_dir = os.path.dirname(script_dir)
    with open(os.path.join(root_dir, "data", "skills.json"), "r", encoding="utf-8") as f:
        skills = json.load(f)

    icon_ids = sorted({str(skill.get("icon", "")).strip() for skill in skills.values()})
    icon_ids = [icon_id for icon_id in icon_ids if icon_id]
    if not icon_ids:
        print("No skill icon ids found in data/skills.json", file=sys.stderr)
        return 1

    missing = [icon_id for icon_id in icon_ids if icon_id not in DRAWERS]
    if missing:
        print("No drawer for skill icon(s): %s" % ", ".join(missing), file=sys.stderr)
        return 1

    for icon_id in icon_ids:
        if only and icon_id not in only:
            continue
        canvas = IconCanvas(ICON_PX, ICON_PX)
        DRAWERS[icon_id](canvas)
        out_path = os.path.join(root_dir, "assets", "ui", "icons", icon_id + ".png")
        write_png(out_path, canvas.width, canvas.height, canvas.data)
        print(f"Generated {out_path} ({canvas.width}x{canvas.height})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
