#!/usr/bin/env python3
"""
tools/gen_world_tiles.py

Generates the original city/plains tile atlas used by data/tilesets/floor1.json
(assets/tiles/world_tiles.png, 8x7 cells of 32 px = 256x224).

The atlas layout is part of the data contract: keep the coordinates in floor1.json
in sync when moving cells. Ground tiles are fully opaque, decor cells have a
transparent background so they can be drawn on the ZoneView decor layer. Rows 4-6
hold the multi-tile house parts (JGT-123); the shop parts (JGT-136) use the free
cells in rows 3 and 6. Existing cells never move.

Uses the Python standard library only (struct, zlib, argparse, math, os, random).
Output is deterministic: every tile is drawn with its own seeded random.Random.
"""

from __future__ import annotations

import argparse
import math
import os
import random
import struct
import zlib
from functools import partial

TILE_PX = 32
ATLAS_COLS = 8
ATLAS_ROWS = 7
DEFAULT_SEED = 20261116
DEFAULT_OUT = os.path.join("assets", "tiles", "world_tiles.png")

Color = tuple


def rgba(r: int, g: int, b: int, a: int = 255) -> Color:
    return (r, g, b, a)


def shade(col: Color, delta: int, alpha: int | None = None) -> Color:
    """Brightens (delta > 0) or darkens (delta < 0) an RGBA colour, alpha optional."""
    return (
        max(0, min(255, col[0] + delta)),
        max(0, min(255, col[1] + delta)),
        max(0, min(255, col[2] + delta)),
        col[3] if alpha is None else max(0, min(255, alpha)),
    )


def write_png(filename: str, width: int, height: int, rgba_bytes: bytearray) -> None:
    """Writes an RGBA PNG using only struct and zlib."""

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
        scanlines.append(0)  # filter type 0 (None)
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
        # Per-tile clip rect, so a drawer can never paint into a neighbouring cell.
        self.clip = (0, 0, width, height)

    def _inside(self, x: int, y: int) -> bool:
        left, top, right, bottom = self.clip
        return left <= x < right and top <= y < bottom

    def set(self, x: int, y: int, col: Color) -> None:
        if self._inside(x, y):
            idx = (y * self.width + x) * 4
            self.data[idx : idx + 4] = bytes(col)

    def blend(self, x: int, y: int, col: Color) -> None:
        """Source-over alpha blend (used for soft glow/shadow pixels)."""
        if not self._inside(x, y):
            return
        sa = col[3] / 255.0
        if sa <= 0.0:
            return
        idx = (y * self.width + x) * 4
        da = self.data[idx + 3] / 255.0
        oa = sa + da * (1.0 - sa)
        if oa <= 0.0:
            self.data[idx : idx + 4] = b"\x00\x00\x00\x00"
            return
        for channel in range(3):
            dst = self.data[idx + channel]
            self.data[idx + channel] = int(
                round((col[channel] * sa + dst * da * (1.0 - sa)) / oa)
            )
        self.data[idx + 3] = int(round(oa * 255.0))

    def rect(self, x: int, y: int, w: int, h: int, col: Color) -> None:
        for py in range(max(0, y), min(self.height, y + h)):
            for px in range(max(0, x), min(self.width, x + w)):
                self.set(px, py, col)

    def circle(self, cx: int, cy: int, radius: int, col: Color, blended: bool = False) -> None:
        r2 = radius * radius
        for py in range(cy - radius, cy + radius + 1):
            for px in range(cx - radius, cx + radius + 1):
                if (px - cx) ** 2 + (py - cy) ** 2 <= r2:
                    if blended:
                        self.blend(px, py, col)
                    else:
                        self.set(px, py, col)

    def ellipse(
        self, cx: int, cy: int, rx: int, ry: int, col: Color, blended: bool = False
    ) -> None:
        rx = max(1, rx)
        ry = max(1, ry)
        rx2, ry2 = rx * rx, ry * ry
        for py in range(cy - ry, cy + ry + 1):
            for px in range(cx - rx, cx + rx + 1):
                if (px - cx) ** 2 * ry2 + (py - cy) ** 2 * rx2 <= rx2 * ry2:
                    if blended:
                        self.blend(px, py, col)
                    else:
                        self.set(px, py, col)

    def line(
        self, x0: int, y0: int, x1: int, y1: int, col: Color, thickness: int = 1
    ) -> None:
        dx = abs(x1 - x0)
        dy = abs(y1 - y0)
        sx = 1 if x0 < x1 else -1
        sy = 1 if y0 < y1 else -1
        err = dx - dy
        x, y = x0, y0
        while True:
            if thickness <= 1:
                self.set(x, y, col)
            else:
                self.circle(x, y, thickness // 2, col)
            if x == x1 and y == y1:
                break
            e2 = 2 * err
            if e2 > -dy:
                err -= dy
                x += sx
            if e2 < dx:
                err += dx
                y += sy


# ---------------------------------------------------------------------------
# Ground tiles (opaque)
# ---------------------------------------------------------------------------

WALL_MORTAR = rgba(40, 40, 48)
WALL_BRICK = rgba(96, 96, 108)
FLOOR_GROUT = rgba(84, 84, 92)
FLOOR_SLAB = rgba(126, 126, 134)
COBBLE_GROUT = rgba(104, 94, 80)
ROAD_BASE = rgba(125, 118, 104)
DIRT_BASE = rgba(157, 128, 86)
ROUTE_PX = 64
PATH_VARIANTS = 4
PATH_EDGE_MASKS = 15


def draw_wall(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    """Staggered stone bricks with lit top edges and shaded bottom edges."""
    cv.rect(ox, oy, TILE_PX, TILE_PX, WALL_MORTAR)
    for row in range(4):
        y = oy + row * 8
        shift = 0 if row % 2 == 0 else 8
        for col in range(-1, 3):
            x = ox + col * 16 + shift
            x0 = max(ox, x + 1)
            x1 = min(ox + TILE_PX, x + 16)
            if x1 - x0 < 3:
                continue
            brick = shade(WALL_BRICK, rng.randint(-9, 9))
            cv.rect(x0, y + 1, x1 - x0, 6, brick)
            cv.rect(x0, y + 1, x1 - x0, 1, shade(brick, 24))
            cv.rect(x0, y + 6, x1 - x0, 1, shade(brick, -26))
            for _ in range(4):
                cv.set(
                    rng.randrange(x0, x1),
                    y + 2 + rng.randrange(4),
                    shade(brick, rng.choice([-20, -14, 14, 20])),
                )


def draw_wall_cracked(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    draw_wall(cv, ox, oy, rng)
    crack = rgba(18, 18, 22)
    points = [(21, 1), (18, 7), (22, 12), (19, 18), (23, 24), (20, 31)]
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        cv.line(ox + x0, oy + y0, ox + x1, oy + y1, crack)
        cv.line(ox + x0 + 1, oy + y0, ox + x1 + 1, oy + y1, rgba(148, 148, 160))
    cv.line(ox + 22, oy + 12, ox + 13, oy + 19, crack)
    cv.line(ox + 23, oy + 24, ox + 29, oy + 21, crack)
    # Chipped hole at the main junction
    cv.circle(ox + 22, oy + 12, 2, crack)
    cv.set(ox + 21, oy + 11, rgba(166, 166, 178))


def draw_wall_mossy(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    draw_wall(cv, ox, oy, rng)
    moss_dark = rgba(48, 92, 46)
    moss_light = rgba(78, 128, 58)
    for _ in range(11):
        cx = ox + rng.randrange(2, 30)
        cy = oy + rng.randrange(16, 31)
        radius = rng.randint(1, 3)
        cv.circle(cx, cy, radius, moss_dark)
        cv.circle(cx - 1, cy - 1, max(1, radius - 1), moss_light)
    # Drips running up the mortar lines
    for x, top in ((9, 11), (24, 14), (17, 18)):
        for y in range(top, 30):
            if rng.random() < 0.65:
                cv.set(ox + x, oy + y, moss_dark if y % 2 == 0 else moss_light)
    for _ in range(6):
        cv.set(
            ox + rng.randrange(1, 31),
            oy + rng.randrange(1, 31),
            shade(moss_light, rng.randint(-16, 16)),
        )


def draw_floor(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    """Dungeon flagstones: 2x2 slabs, lit top edges and a hairline crack."""
    cv.rect(ox, oy, TILE_PX, TILE_PX, FLOOR_GROUT)
    for sy in (0, 16):
        for sx in (0, 16):
            slab = shade(FLOOR_SLAB, rng.randint(-6, 6))
            cv.rect(ox + sx + 1, oy + sy + 1, 14, 14, slab)
            cv.rect(ox + sx + 1, oy + sy + 1, 14, 1, shade(slab, 14))
            cv.rect(ox + sx + 1, oy + sy + 14, 14, 1, shade(slab, -20))
            cv.rect(ox + sx + 14, oy + sy + 1, 1, 14, shade(slab, -10))
            for _ in range(11):
                cv.set(
                    ox + sx + 2 + rng.randrange(12),
                    oy + sy + 2 + rng.randrange(12),
                    shade(slab, rng.choice([-18, -10, 10, 16])),
                )
    cv.line(ox + 10, oy + 3, ox + 13, oy + 9, rgba(104, 104, 112))
    cv.line(ox + 13, oy + 9, ox + 12, oy + 13, rgba(104, 104, 112))


def draw_floor_cracked(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    draw_floor(cv, ox, oy, rng)
    dark = rgba(62, 62, 70)
    light = rgba(158, 158, 166)
    path = [(6, 2), (11, 7), (9, 13), (16, 17), (14, 24), (21, 28), (27, 30)]
    for (x0, y0), (x1, y1) in zip(path, path[1:]):
        cv.line(ox + x0, oy + y0, ox + x1, oy + y1, dark)
        cv.line(ox + x0 + 1, oy + y0, ox + x1 + 1, oy + y1, light)
    cv.line(ox + 16, oy + 17, ox + 24, oy + 14, dark)
    cv.line(ox + 14, oy + 24, ox + 6, oy + 22, dark)
    # Broken-out corner
    cv.circle(ox + 9, oy + 13, 2, dark)
    cv.set(ox + 8, oy + 12, light)


def draw_floor_stained(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    draw_floor(cv, ox, oy, rng)
    cv.ellipse(ox + 21, oy + 12, 7, 5, rgba(98, 104, 92))
    cv.ellipse(ox + 20, oy + 13, 5, 3, rgba(84, 92, 82))
    cv.ellipse(ox + 18, oy + 11, 2, 1, rgba(146, 150, 142))
    cv.set(ox + 25, oy + 8, rgba(70, 78, 70))
    cv.set(ox + 27, oy + 15, rgba(70, 78, 70))


MEADOW_PX = 64
MEADOW_BASE = rgba(112, 159, 77)
MEADOW_SHADE = rgba(104, 151, 74)
MEADOW_LIGHT = rgba(121, 166, 81)
MEADOW_TIPS = rgba(130, 173, 85)
MEADOW_FLOWERS = (
    (rgba(191, 135, 71), rgba(247, 206, 106), rgba(255, 232, 151)),
    (rgba(176, 109, 111), rgba(231, 155, 158), rgba(250, 194, 183)),
)


def _grass_field(
    cv: Canvas, ox: int, oy: int, rng: random.Random, variant: int,
) -> None:
    cv.rect(ox, oy, MEADOW_PX, MEADOW_PX, MEADOW_BASE)
    for _ in range(150):
        x, y = rng.randrange(MEADOW_PX), rng.randrange(MEADOW_PX)
        cv.set(ox + x, oy + y, shade(MEADOW_BASE, rng.choice((-4, -3, 3, 4))))
    for _ in range(14 + variant % 3 * 3):
        x, y = ox + rng.randrange(5, 59), oy + rng.randrange(8, 61)
        lean = rng.choice((-1, 1))
        length = rng.randrange(3, 7)
        cv.line(x - 3, y, x + 3, y, MEADOW_SHADE)
        cv.line(x, y, x + lean * 2, y - length, MEADOW_LIGHT, 2)
        cv.line(x - lean, y - 1, x - lean * 3, y - length + 2, MEADOW_LIGHT)
        cv.set(x + lean * 2, y - length, MEADOW_TIPS)
    if variant < 3:
        return
    x, y = rng.randrange(17, 42), rng.randrange(24, 47)
    for dx, dy, stem in ((-7, 2, 5), (-2, -5, 7), (4, -2, 4), (7, 4, 5)):
        _meadow_flower(cv, ox + x + dx, oy + y + dy, stem, variant - 3)


def _meadow_flower(cv: Canvas, x: int, y: int, stem: int, palette: int) -> None:
    shade_petal, petal, light = MEADOW_FLOWERS[palette]
    cv.line(x + 1, y + stem, x, y, rgba(72, 122, 65))
    cv.line(x + 1, y + stem - 1, x + 4, y + stem - 3, MEADOW_TIPS)
    cv.rect(x - 2, y - 1, 4, 3, shade_petal)
    cv.rect(x - 1, y - 2, 3, 3, petal)
    cv.rect(x - 1, y + 1, 2, 2, petal)
    cv.set(x, y, light)
    cv.set(x - 2, y - 1, light)


def _legacy_cell(cv: Canvas, ox: int, oy: int, art: Canvas) -> None:
    for y in range(TILE_PX):
        for x in range(TILE_PX):
            index = ((y * 2 + 1) * art.width + x * 2 + 1) * 4
            cv.set(ox + x, oy + y, tuple(art.data[index:index + 4]))


def draw_legacy_grass(cv: Canvas, ox: int, oy: int, rng: random.Random, variant: int) -> None:
    art = Canvas(MEADOW_PX, MEADOW_PX)
    _grass_field(art, 0, 0, rng, variant)
    _legacy_cell(cv, ox, oy, art)


def draw_fallback(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    for y in range(4):
        for x in range(4):
            col = rgba(255, 0, 255) if (x + y) % 2 == 0 else rgba(20, 20, 20)
            cv.rect(ox + x * 8, oy + y * 8, 8, 8, col)


def _cobble(cv: Canvas, x: int, y: int, w: int, h: int, col: Color, rng: random.Random) -> None:
    """One packed cobblestone with a lit top-left and a shaded bottom-right."""
    cv.rect(x + 1, y, w - 2, h, col)
    cv.rect(x, y + 1, w, h - 2, col)
    cv.rect(x + 1, y, w - 2, 1, shade(col, 22))
    cv.rect(x, y + 1, 1, h - 2, shade(col, 16))
    cv.rect(x + 1, y + h - 1, w - 2, 1, shade(col, -28))
    cv.rect(x + w - 1, y + 1, 1, h - 2, shade(col, -20))
    for _ in range(2):
        cv.set(
            x + 2 + rng.randrange(max(1, w - 4)),
            y + 2 + rng.randrange(max(1, h - 4)),
            shade(col, rng.choice([-16, 12])),
        )


def _cobble_field(
    cv: Canvas, ox: int, oy: int, rng: random.Random, base: Color, weed: bool, puddle: bool
) -> None:
    cv.rect(ox, oy, TILE_PX, TILE_PX, COBBLE_GROUT)
    row_height = 8
    for row in range(4):
        y = oy + row * row_height
        x = ox
        while x < ox + TILE_PX - 3:
            remaining = ox + TILE_PX - x
            width = rng.choice([6, 7, 8, 9, 10, 11])
            if remaining - width <= 1:
                width = remaining - 1
                if width < 4:
                    break
                _cobble(cv, x, y, width, row_height - 1, shade(base, rng.randint(-10, 10)), rng)
                break
            _cobble(cv, x, y, width, row_height - 1, shade(base, rng.randint(-10, 10)), rng)
            x += width + 1
    if weed:
        wx, wy = ox + rng.randrange(4, 28), oy + rng.randrange(4, 28)
        for dx, dy in ((0, 0), (-1, -2), (1, -3), (2, -1), (-2, -1), (0, -4)):
            cv.set(wx + dx, wy + dy, rgba(70, 132, 58))
        cv.set(wx, wy - 4, rgba(104, 168, 76))
    if puddle:
        px, py = ox + 19, oy + 21
        cv.ellipse(px, py, 5, 3, rgba(76, 104, 128))
        cv.ellipse(px - 1, py - 1, 3, 1, rgba(128, 166, 194))
        cv.set(px - 2, py - 1, rgba(176, 204, 224))


def draw_town_cobble(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    _cobble_field(cv, ox, oy, rng, rgba(176, 160, 134), weed=False, puddle=False)


def draw_town_cobble_b(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    _cobble_field(cv, ox, oy, rng, rgba(164, 160, 150), weed=True, puddle=False)


def draw_town_cobble_c(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    _cobble_field(cv, ox, oy, rng, rgba(184, 166, 138), weed=False, puddle=True)


def draw_hub_floor(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    """Central plaza: pale dressed flagstones with a small inlaid bronze diamond."""
    cv.rect(ox, oy, TILE_PX, TILE_PX, rgba(112, 104, 92))
    for sy in (0, 16):
        for sx in (0, 16):
            slab = shade(rgba(208, 196, 168), rng.randint(-6, 6))
            cv.rect(ox + sx + 1, oy + sy + 1, 15, 15, slab)
            cv.rect(ox + sx + 1, oy + sy + 1, 15, 1, shade(slab, 16))
            cv.rect(ox + sx + 1, oy + sy + 15, 15, 1, shade(slab, -20))
    for _ in range(16):
        cv.set(
            ox + rng.randrange(TILE_PX),
            oy + rng.randrange(TILE_PX),
            shade(rgba(208, 196, 168), rng.randint(-14, 8)),
        )
    # Inlaid diamond over the slab seam, centred on the tile.
    for row, half in enumerate([1, 2, 3, 4, 3, 2, 1]):
        cv.rect(ox + 16 - half, oy + 12 + row, half * 2 + 1, 1, rgba(158, 126, 76))
    for row, half in enumerate([1, 2, 3, 2, 1]):
        cv.rect(ox + 16 - half, oy + 13 + row, half * 2 + 1, 1, rgba(210, 176, 112))


def draw_road(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    cv.rect(ox, oy, ROUTE_PX, ROUTE_PX, ROAD_BASE)
    rows = (
        (12, 0, (16, 14, 18, 16)),
        (10, -8, (18, 12, 16, 18)),
        (12, -3, (14, 17, 15, 18)),
        (9, -11, (19, 15, 14, 16)),
        (11, -5, (13, 18, 17, 16)),
        (10, -12, (16, 17, 13, 18)),
    )
    y = oy
    for height, start, widths in rows:
        x = ox + start
        for width in widths:
            stone = shade(rgba(154, 151, 139), rng.randrange(-8, 10))
            wear = rng.randrange(3, width - 4)
            for wrap in (0, ROUTE_PX):
                left = x + wrap
                cv.rect(left + 1, y + 1, width - 1, height - 2, stone)
                cv.rect(left + 2, y, width - 3, 2, shade(stone, 15))
                cv.rect(left + 3, y + height - 2, width - 4, 1, shade(stone, -11))
                cv.rect(left + wear, y + 3, 4, 2, shade(stone, 8))
                cv.rect(left + wear + 1, y + 5, 2, 1, shade(stone, 5))
                cv.rect(left + width - 2, y + 2, 1, height - 5, shade(stone, -8))
            x += width
        y += height


def draw_dirt_path(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    cv.rect(ox, oy, ROUTE_PX, ROUTE_PX, DIRT_BASE)
    for _ in range(22):
        x = ox + rng.randrange(3, 53)
        y = oy + rng.randrange(4, 59)
        width = rng.randrange(4, 11)
        soil = shade(DIRT_BASE, rng.choice((-10, -7, 6, 10)))
        cv.rect(x, y, width, 2, soil)
        cv.rect(x + 1, y - 1, width - 2, 4, soil)
        cv.rect(x + 2, y - 1, width - 3, 1, shade(soil, 6))
    for _ in range(8):
        x = ox + rng.randrange(3, 54)
        y = oy + rng.randrange(3, 58)
        for dx, dy, width in ((0, 0, 3), (4, -1, 2), (2, 3, 2)):
            stone = shade(rgba(175, 154, 116), rng.randrange(-11, 9))
            cv.rect(x + dx, y + dy + 1, width, 1, shade(DIRT_BASE, -12))
            cv.rect(x + dx, y + dy, width, 1, stone)
            cv.set(x + dx, y + dy - 1, shade(stone, 8))


def draw_path_shoulder(cv: Canvas, ox: int, oy: int, side: int, rng: random.Random) -> None:
    palette = (
        MEADOW_BASE, rgba(132, 149, 82), rgba(143, 141, 86),
        rgba(153, 138, 93), rgba(162, 138, 98, 160),
    )
    profile = [3, 3, 3, 2]
    while len(profile) < ROUTE_PX - 4:
        depth = rng.randrange(2, 8)
        profile.extend((max(2, depth - 2), *([depth] * rng.randrange(2, 7)), max(2, depth - 1)))
    profile = profile[:ROUTE_PX - 4] + [2, 3, 3, 3]
    last = ROUTE_PX - 1
    for along, depth in enumerate(profile):
        for inward in range(depth):
            color = palette[inward * (len(palette) - 1) // (depth - 1)]
            if along in range(4, ROUTE_PX - 4) and inward < depth - 1:
                color = shade(color, rng.choice((-3, 0, 0, 4)))
            x, y = ((along, inward), (last - inward, along),
                    (last - along, last - inward), (inward, last - along))[side]
            cv.set(ox + x, oy + y, color)


ROUTE_DRAWERS = ((3, 3, draw_road), (5, 1, draw_dirt_path))


def draw_legacy_route(cv: Canvas, ox: int, oy: int, rng: random.Random, drawer) -> None:
    art = Canvas(ROUTE_PX, ROUTE_PX)
    drawer(art, 0, 0, rng)
    _legacy_cell(cv, ox, oy, art)


def generate_routes(tiles_dir: str, seed: int) -> None:
    art = Canvas(ROUTE_PX * PATH_EDGE_MASKS, ROUTE_PX * (1 + PATH_VARIANTS))
    for index, (col, row, drawer) in enumerate(ROUTE_DRAWERS):
        ox = index * ROUTE_PX
        art.clip = (ox, 0, ox + ROUTE_PX, ROUTE_PX)
        drawer(art, ox, 0, random.Random(seed + row * ATLAS_COLS + col))
    for variant in range(PATH_VARIANTS):
        variant_seed = seed + ATLAS_COLS + 5 + variant * 1009
        if variant > 0:
            ox = (variant + 1) * ROUTE_PX
            art.clip = (ox, 0, ox + ROUTE_PX, ROUTE_PX)
            draw_dirt_path(art, ox, 0, random.Random(variant_seed))
        oy = (variant + 1) * ROUTE_PX
        for mask in range(1, PATH_EDGE_MASKS + 1):
            ox = (mask - 1) * ROUTE_PX
            art.clip = (ox, oy, ox + ROUTE_PX, oy + ROUTE_PX)
            for side in range(4):
                if mask & (1 << side):
                    draw_path_shoulder(art, ox, oy, side, random.Random(variant_seed + side * 37))
    write_png(os.path.join(tiles_dir, "routes.png"), art.width, art.height, art.data)


# ---------------------------------------------------------------------------
# Decor (transparent background; drawn on the ZoneView decor layer)
# ---------------------------------------------------------------------------


def draw_decor_house(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    """A complete little house: roof, chimney, plaster wall, door and lit window."""
    roof_dark = rgba(104, 44, 36)
    roof_mid = rgba(150, 66, 52)
    roof_light = rgba(186, 92, 70)
    plaster = rgba(226, 208, 170)
    plaster_shadow = rgba(198, 178, 142)
    timber = rgba(100, 66, 38)
    timber_dark = rgba(72, 46, 26)

    # Chimney (drawn first so the roof covers its base)
    cv.rect(ox + 21, oy + 2, 5, 7, rgba(150, 84, 64))
    cv.rect(ox + 21, oy + 2, 1, 7, rgba(178, 108, 82))
    cv.rect(ox + 20, oy + 1, 7, 2, rgba(90, 88, 90))
    cv.set(ox + 22, oy + 4, rgba(110, 60, 44))
    cv.set(ox + 24, oy + 6, rgba(110, 60, 44))

    # Roof: widening trapezoid with shingle rows
    roof_rows = [
        (5, 11, 20),
        (6, 10, 21),
        (7, 9, 22),
        (8, 8, 23),
        (9, 7, 24),
        (10, 6, 25),
        (11, 5, 26),
        (12, 4, 27),
        (13, 3, 28),
        (14, 2, 29),
    ]
    for i, (y, x0, x1) in enumerate(roof_rows):
        col = roof_mid if i % 2 == 0 else shade(roof_mid, -6)
        cv.rect(ox + x0, oy + y, x1 - x0 + 1, 1, col)
        cv.set(ox + x0, oy + y, roof_light)
        cv.set(ox + x1, oy + y, roof_dark)
        if i in (3, 6, 9):
            for x in range(x0 + 1, x1, 4):
                cv.set(ox + x, oy + y, roof_dark)
    cv.rect(ox + 11, oy + 5, 10, 1, roof_light)
    cv.rect(ox + 2, oy + 14, 28, 1, roof_dark)
    cv.rect(ox + 3, oy + 15, 26, 1, rgba(72, 38, 28))

    # Wall with timber frame
    cv.rect(ox + 5, oy + 16, 23, 15, plaster)
    cv.rect(ox + 5, oy + 28, 23, 3, plaster_shadow)
    cv.rect(ox + 5, oy + 16, 2, 15, timber)
    cv.rect(ox + 26, oy + 16, 2, 15, timber)
    cv.rect(ox + 5, oy + 16, 23, 2, timber)
    cv.rect(ox + 5, oy + 29, 23, 2, timber_dark)
    cv.set(ox + 7, oy + 20, shade(plaster, -10))
    cv.set(ox + 25, oy + 22, shade(plaster, -10))
    cv.set(ox + 9, oy + 27, shade(plaster, -10))

    # Window with warm light and cross frame
    cv.rect(ox + 7, oy + 18, 7, 7, timber_dark)
    cv.rect(ox + 8, oy + 19, 5, 5, rgba(250, 214, 120))
    cv.set(ox + 9, oy + 20, rgba(255, 244, 190))
    cv.rect(ox + 10, oy + 19, 1, 5, timber_dark)
    cv.rect(ox + 8, oy + 21, 5, 1, timber_dark)
    cv.rect(ox + 7, oy + 25, 7, 1, timber)

    # Door with frame, planks, knob and a stone step
    cv.rect(ox + 13, oy + 20, 8, 11, timber_dark)
    cv.rect(ox + 14, oy + 21, 6, 10, rgba(112, 70, 38))
    cv.rect(ox + 16, oy + 22, 1, 8, rgba(88, 54, 30))
    cv.rect(ox + 18, oy + 22, 1, 8, rgba(88, 54, 30))
    cv.set(ox + 19, oy + 25, rgba(226, 186, 80))
    cv.rect(ox + 12, oy + 30, 11, 1, rgba(146, 140, 128))


# ---------------------------------------------------------------------------
# House parts (JGT-123): 32 px cells assembled into 8x6 / 7x5 houses.
# Two palettes: "a" warm red roof with cream plaster, "b" slate roof with sage
# plaster. Every cell keeps its four corner pixels transparent (atlas contract).
# ---------------------------------------------------------------------------

HOUSE_PALETTES = {
    "a": {
        "roof_dark": rgba(92, 38, 32),
        "roof_mid": rgba(142, 62, 48),
        "roof_light": rgba(184, 92, 70),
        "ridge": rgba(206, 120, 84),
        "wall": rgba(228, 210, 172),
        "wall_shadow": rgba(198, 178, 142),
        "timber": rgba(106, 70, 40),
        "timber_dark": rgba(72, 46, 26),
    },
    "b": {
        "roof_dark": rgba(38, 50, 72),
        "roof_mid": rgba(62, 82, 112),
        "roof_light": rgba(98, 124, 158),
        "ridge": rgba(128, 150, 182),
        "wall": rgba(212, 212, 196),
        "wall_shadow": rgba(180, 180, 164),
        "timber": rgba(94, 76, 54),
        "timber_dark": rgba(62, 48, 34),
    },
}

HOUSE_GLASS = rgba(250, 216, 128)
HOUSE_GLASS_LIGHT = rgba(255, 240, 186)
HOUSE_GLOW = rgba(238, 180, 94)


def _house_clear_corners(cv: Canvas, ox: int, oy: int) -> None:
    """Decor cells must keep their four corner pixels transparent."""
    for cx, cy in ((0, 0), (TILE_PX - 1, 0), (0, TILE_PX - 1), (TILE_PX - 1, TILE_PX - 1)):
        cv.set(ox + cx, oy + cy, rgba(0, 0, 0, 0))


def _house_bargeboard(cv: Canvas, ox: int, oy: int, pal: dict, edge: str, top: int, height: int) -> None:
    """Timber board along the left/right end of a roof row."""
    if edge == "l":
        cv.rect(ox, oy + top, 3, height, pal["timber"])
        cv.rect(ox, oy + top, 1, height, shade(pal["timber"], 26))
        cv.rect(ox + 3, oy + top, 1, height, pal["timber_dark"])
    elif edge == "r":
        cv.rect(ox + 29, oy + top, 3, height, pal["timber"])
        cv.rect(ox + 29, oy + top, 1, height, shade(pal["timber"], 18))
        cv.rect(ox + 31, oy + top, 1, height, pal["timber_dark"])


def _house_wall_base(cv: Canvas, ox: int, oy: int, pal: dict, rng: random.Random) -> None:
    """Plaster wall with a timber frame; used by the wall, window and door cells."""
    wall = pal["wall"]
    cv.rect(ox, oy, TILE_PX, TILE_PX, wall)
    cv.rect(ox, oy + 28, TILE_PX, 4, pal["wall_shadow"])
    for _ in range(6):
        cv.set(
            ox + 3 + rng.randrange(26),
            oy + 6 + rng.randrange(19),
            shade(wall, rng.choice([-10, -6, 8, 12])),
        )
    cv.rect(ox, oy, 2, TILE_PX, pal["timber"])
    cv.rect(ox, oy, 1, TILE_PX, shade(pal["timber"], 22))
    cv.rect(ox + 30, oy, 2, TILE_PX, pal["timber_dark"])
    cv.rect(ox, oy, TILE_PX, 2, pal["timber"])
    cv.rect(ox, oy + 2, TILE_PX, 1, pal["timber_dark"])
    cv.rect(ox, oy + 29, TILE_PX, 3, pal["timber_dark"])
    cv.rect(ox, oy + 29, TILE_PX, 1, shade(pal["timber"], -8))


def draw_house_ridge(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict, edge: str) -> None:
    """Top roof row: ridge cap, staggered shingles and a bargeboard at the ends."""
    pal = palette
    roof = pal["roof_mid"]
    cv.rect(ox, oy + 8, TILE_PX, 24, roof)
    cv.rect(ox, oy + 8, TILE_PX, 3, pal["ridge"])
    cv.rect(ox, oy + 8, TILE_PX, 1, shade(pal["ridge"], 30))
    cv.rect(ox, oy + 11, TILE_PX, 1, shade(pal["ridge"], -28))
    for row in range(4):
        y = oy + 13 + row * 4
        col = roof if row % 2 == 0 else shade(roof, -8)
        cv.rect(ox, y, TILE_PX, 4, col)
        cv.rect(ox, y, TILE_PX, 1, shade(col, 10))
        offset = 4 if row % 2 else 0
        for x in range(offset, TILE_PX, 8):
            cv.rect(ox + x, y + 1, 1, 3, pal["roof_dark"])
    cv.rect(ox, oy + 29, TILE_PX, 1, pal["roof_dark"])
    _house_bargeboard(cv, ox, oy, pal, edge, 8, 24)
    _house_clear_corners(cv, ox, oy)


def draw_house_roof(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict, edge: str) -> None:
    """Lower roof row: shingles running into the eave board and its wall shadow."""
    pal = palette
    roof = pal["roof_mid"]
    cv.rect(ox, oy, TILE_PX, 22, roof)
    for row in range(6):
        y = oy + row * 4
        col = roof if row % 2 == 0 else shade(roof, -8)
        cv.rect(ox, y, TILE_PX, 4, col)
        cv.rect(ox, y, TILE_PX, 1, shade(col, 10))
        offset = 4 if row % 2 else 0
        for x in range(offset, TILE_PX, 8):
            cv.rect(ox + x, y + 1, 1, 3, pal["roof_dark"])
    cv.rect(ox, oy + 20, TILE_PX, 3, pal["roof_light"])
    cv.rect(ox, oy + 20, TILE_PX, 1, shade(pal["roof_light"], 26))
    cv.rect(ox, oy + 23, TILE_PX, 2, pal["roof_dark"])
    cv.rect(ox, oy + 25, TILE_PX, 7, rgba(52, 38, 30, 120))
    _house_bargeboard(cv, ox, oy, pal, edge, 0, 25)
    _house_clear_corners(cv, ox, oy)


def draw_house_wall(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict) -> None:
    _house_wall_base(cv, ox, oy, palette, rng)
    _house_clear_corners(cv, ox, oy)


def draw_house_window(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict) -> None:
    """Lit window with a cross frame and a flower box under the sill."""
    pal = palette
    _house_wall_base(cv, ox, oy, pal, rng)
    frame = pal["timber_dark"]
    cv.rect(ox + 8, oy + 7, 17, 17, frame)
    cv.rect(ox + 9, oy + 8, 15, 15, HOUSE_GLASS)
    cv.rect(ox + 9, oy + 8, 15, 5, HOUSE_GLASS_LIGHT)
    cv.rect(ox + 15, oy + 8, 2, 15, frame)
    cv.rect(ox + 9, oy + 15, 15, 2, frame)
    cv.rect(ox + 7, oy + 23, 19, 2, pal["timber"])
    cv.rect(ox + 7, oy + 25, 19, 1, pal["timber_dark"])
    cv.rect(ox + 8, oy + 25, 17, 2, rgba(112, 70, 40))
    for i in range(5):
        fx = ox + 10 + i * 3
        cv.set(fx, oy + 24, rgba(84, 144, 66))
        cv.set(fx, oy + 23, rng.choice([rgba(230, 92, 92), rgba(244, 204, 88), rgba(232, 150, 196)]))
    _house_clear_corners(cv, ox, oy)


def draw_house_door(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict) -> None:
    """Open doorway with a warm-lit interior and a stone threshold (walkable)."""
    pal = palette
    _house_wall_base(cv, ox, oy, pal, rng)
    frame = pal["timber_dark"]
    cv.rect(ox + 6, oy + 3, 20, 28, frame)
    cv.rect(ox + 7, oy + 4, 18, 27, HOUSE_GLOW)
    cv.rect(ox + 7, oy + 4, 18, 5, HOUSE_GLASS_LIGHT)
    # Door leaf swung to the left, planks and knob.
    cv.rect(ox + 7, oy + 4, 4, 27, rgba(120, 76, 40))
    cv.rect(ox + 10, oy + 4, 1, 27, rgba(88, 54, 30))
    cv.rect(ox + 14, oy + 4, 1, 27, rgba(88, 54, 30))
    cv.set(ox + 19, oy + 18, rgba(232, 190, 82))
    cv.rect(ox + 7, oy + 29, 19, 3, rgba(148, 142, 130))
    cv.rect(ox + 7, oy + 29, 19, 1, rgba(180, 174, 160))
    _house_clear_corners(cv, ox, oy)


# ---------------------------------------------------------------------------
# Shop parts (JGT-136): 32 px cells assembled into 8x5 / 7x5 shops. The style
# is a flat parapet with a hanging sign band, a striped market awning, a wide
# display window with a counter and a warm honey-timber wall, deliberately
# unlike the red/cream and slate/sage houses. Every cell keeps its four corner
# pixels transparent (atlas contract).
# ---------------------------------------------------------------------------

SHOP_PALETTES = {
    "m": {
        "parapet": rgba(148, 100, 58),
        "parapet_light": rgba(190, 142, 86),
        "wall": rgba(206, 164, 104),
        "wall_shadow": rgba(172, 130, 78),
        "timber": rgba(106, 66, 36),
        "timber_dark": rgba(68, 42, 22),
        "awning_a": rgba(208, 118, 46),
        "awning_b": rgba(234, 208, 150),
        "sign_board": rgba(76, 46, 28),
        "sign_ink": rgba(244, 220, 150),
    },
}


def _shop_clear_corners(cv: Canvas, ox: int, oy: int) -> None:
    """Decor cells must keep their four corner pixels transparent."""
    _house_clear_corners(cv, ox, oy)


def _shop_wall_base(cv: Canvas, ox: int, oy: int, pal: dict, rng: random.Random) -> None:
    """Warm timber-and-daub wall with plank bands; used by wall, window and door."""
    wall = pal["wall"]
    cv.rect(ox, oy, TILE_PX, TILE_PX, wall)
    for row in range(0, 28, 7):
        cv.rect(ox, oy + row, TILE_PX, 1, shade(wall, -20))
        cv.rect(ox, oy + row + 1, TILE_PX, 1, shade(wall, 12))
    for _ in range(7):
        cv.set(
            ox + 4 + rng.randrange(24),
            oy + 5 + rng.randrange(21),
            shade(wall, rng.choice([-12, -6, 8, 14])),
        )
    cv.rect(ox, oy, 3, TILE_PX, pal["timber"])
    cv.rect(ox, oy, 1, TILE_PX, shade(pal["timber"], 24))
    cv.rect(ox + 29, oy, 3, TILE_PX, pal["timber_dark"])
    cv.rect(ox, oy, TILE_PX, 3, pal["timber"])
    cv.rect(ox, oy + 2, TILE_PX, 1, pal["timber_dark"])
    cv.rect(ox, oy + 27, TILE_PX, 2, pal["wall_shadow"])
    cv.rect(ox, oy + 29, TILE_PX, 3, pal["timber_dark"])
    cv.rect(ox, oy + 29, TILE_PX, 1, shade(pal["timber"], -6))


def draw_shop_parapet(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict, edge: str) -> None:
    """Flat parapet row with a continuous hanging sign band across the shop top."""
    pal = palette
    body = pal["parapet"]
    cv.rect(ox, oy + 6, TILE_PX, 26, body)
    for x in range(0, TILE_PX, 8):
        cv.rect(ox + x, oy + 9, 1, 23, shade(body, -16))
        cv.rect(ox + x + 1, oy + 9, 1, 23, shade(body, 8))
    # Flat cap along the top of the shop.
    cv.rect(ox, oy + 6, TILE_PX, 5, pal["parapet_light"])
    cv.rect(ox, oy + 6, TILE_PX, 1, shade(pal["parapet_light"], 26))
    cv.rect(ox, oy + 10, TILE_PX, 2, pal["timber_dark"])
    # Hanging sign board with a lit middle plaque on the centre cell.
    cv.rect(ox, oy + 13, TILE_PX, 12, pal["sign_board"])
    cv.rect(ox, oy + 13, TILE_PX, 1, shade(pal["sign_board"], 28))
    cv.rect(ox, oy + 24, TILE_PX, 1, shade(pal["sign_board"], -20))
    if edge == "m":
        cv.rect(ox + 11, oy + 15, 10, 8, pal["sign_ink"])
        cv.rect(ox + 13, oy + 17, 2, 4, pal["sign_board"])
        cv.rect(ox + 17, oy + 17, 2, 4, pal["sign_board"])
        cv.set(ox + 12, oy + 14, pal["timber_dark"])
        cv.set(ox + 19, oy + 14, pal["timber_dark"])
    elif edge == "l":
        cv.rect(ox, oy + 13, 3, 12, pal["timber"])
        cv.rect(ox, oy + 13, 1, 12, shade(pal["timber"], 20))
        cv.set(ox + 5, oy + 15, shade(pal["sign_ink"], -20))
    else:
        cv.rect(ox + 29, oy + 13, 3, 12, pal["timber_dark"])
        cv.rect(ox + 29, oy + 13, 1, 12, shade(pal["timber"], 8))
        cv.set(ox + 26, oy + 15, shade(pal["sign_ink"], -20))
    cv.rect(ox, oy + 27, TILE_PX, 5, rgba(44, 30, 20, 130))
    _shop_clear_corners(cv, ox, oy)


def draw_shop_awning(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict, edge: str) -> None:
    """Striped market awning with a scalloped hem and timber end poles."""
    pal = palette
    for x in range(TILE_PX):
        depth = 24 - abs(4 - (x % 8))  # scalloped hem, alternating 21..25 px
        stripe = pal["awning_a"] if (x // 4) % 2 == 0 else pal["awning_b"]
        cv.rect(ox + x, oy, 1, depth, stripe)
        cv.set(ox + x, oy + depth - 1, shade(stripe, -30))
        cv.rect(ox + x, oy + depth, 1, TILE_PX - depth, rgba(42, 28, 18, 120))
    cv.rect(ox, oy, TILE_PX, 3, pal["timber_dark"])
    cv.rect(ox, oy + 1, TILE_PX, 1, pal["timber"])
    if edge == "l":
        cv.rect(ox, oy, 3, TILE_PX, pal["timber"])
        cv.rect(ox, oy, 1, TILE_PX, shade(pal["timber"], 22))
    elif edge == "r":
        cv.rect(ox + 29, oy, 3, TILE_PX, pal["timber_dark"])
        cv.rect(ox + 29, oy, 1, TILE_PX, shade(pal["timber"], 10))
    _shop_clear_corners(cv, ox, oy)


def draw_shop_wall(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict) -> None:
    _shop_wall_base(cv, ox, oy, palette, rng)
    _shop_clear_corners(cv, ox, oy)


def draw_shop_window(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict) -> None:
    """Wide display window over a timber counter with market goods."""
    pal = palette
    _shop_wall_base(cv, ox, oy, pal, rng)
    frame = pal["timber_dark"]
    cv.rect(ox + 4, oy + 5, 24, 18, frame)
    cv.rect(ox + 5, oy + 6, 22, 16, HOUSE_GLASS)
    cv.rect(ox + 5, oy + 6, 22, 5, HOUSE_GLASS_LIGHT)
    cv.rect(ox + 12, oy + 6, 2, 16, frame)
    cv.rect(ox + 20, oy + 6, 2, 16, frame)
    cv.line(ox + 7, oy + 18, ox + 10, oy + 8, rgba(255, 250, 222, 150))
    # Counter slab in front of the glass.
    cv.rect(ox + 2, oy + 23, 28, 4, pal["timber"])
    cv.rect(ox + 2, oy + 23, 28, 1, shade(pal["timber"], 26))
    cv.rect(ox + 2, oy + 26, 28, 1, pal["timber_dark"])
    goods = [rgba(224, 122, 48), rgba(126, 160, 68), rgba(206, 70, 64)]
    for i, col in enumerate(goods):
        cv.circle(ox + 8 + i * 7, oy + 21, 2, col)
        cv.set(ox + 7 + i * 7, oy + 20, shade(col, 30))
    _shop_clear_corners(cv, ox, oy)


def draw_shop_door(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict) -> None:
    """Open shop doorway with a lit transom and a stone threshold (walkable)."""
    pal = palette
    _shop_wall_base(cv, ox, oy, pal, rng)
    frame = pal["timber_dark"]
    # Transom window above the door.
    cv.rect(ox + 10, oy + 3, 14, 4, frame)
    cv.rect(ox + 11, oy + 4, 12, 2, HOUSE_GLASS_LIGHT)
    # Doorway with the leaf swung to the left.
    cv.rect(ox + 10, oy + 7, 14, 23, frame)
    cv.rect(ox + 11, oy + 8, 12, 22, HOUSE_GLOW)
    cv.rect(ox + 11, oy + 8, 12, 4, HOUSE_GLASS_LIGHT)
    cv.rect(ox + 11, oy + 8, 4, 22, rgba(126, 82, 44))
    cv.rect(ox + 14, oy + 8, 1, 22, rgba(92, 56, 30))
    cv.rect(ox + 17, oy + 8, 1, 22, rgba(92, 56, 30))
    cv.set(ox + 20, oy + 19, rgba(236, 198, 92))
    cv.rect(ox + 8, oy + 29, 18, 3, rgba(150, 144, 132))
    cv.rect(ox + 8, oy + 29, 18, 1, rgba(182, 176, 162))
    _shop_clear_corners(cv, ox, oy)


def draw_decor_fountain(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    cx, cy = ox + 16, oy + 16
    cv.ellipse(cx + 1, cy + 2, 14, 13, rgba(60, 60, 68, 90), blended=True)
    cv.circle(cx, cy, 13, rgba(96, 96, 104))
    cv.circle(cx, cy, 12, rgba(150, 150, 158))
    cv.circle(cx - 1, cy - 1, 11, rgba(178, 178, 186))
    cv.circle(cx, cy, 10, rgba(48, 96, 168))
    cv.circle(cx, cy, 7, rgba(62, 118, 192))
    cv.circle(cx, cy, 6, rgba(48, 96, 168))
    cv.circle(cx, cy, 4, rgba(72, 130, 202))
    cv.circle(cx, cy, 3, rgba(166, 166, 174))
    cv.circle(cx - 1, cy - 1, 2, rgba(206, 206, 212))
    cv.circle(cx, cy, 1, rgba(210, 236, 255))
    for ang in range(0, 360, 45):
        rad = math.radians(ang)
        px = cx + int(round(math.cos(rad) * 6))
        py = cy + int(round(math.sin(rad) * 6))
        cv.set(px, py, rgba(180, 220, 250))
    for _ in range(6):
        cv.set(
            cx + rng.randint(-8, 8),
            cy + rng.randint(-8, 8),
            rgba(120, 176, 226),
        )
    cv.set(cx - 5, cy + 3, rgba(34, 74, 136))
    cv.set(cx + 4, cy - 4, rgba(34, 74, 136))


def draw_decor_torch(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    # Warm halo
    cv.circle(ox + 16, oy + 10, 8, rgba(255, 172, 72, 52), blended=True)
    # Iron bracket and rivets
    cv.rect(ox + 11, oy + 24, 11, 4, rgba(52, 50, 52))
    cv.rect(ox + 11, oy + 24, 11, 1, rgba(92, 90, 92))
    cv.set(ox + 12, oy + 25, rgba(160, 158, 152))
    cv.set(ox + 20, oy + 25, rgba(160, 158, 152))
    # Wooden handle with iron bands
    cv.rect(ox + 15, oy + 13, 3, 15, rgba(112, 74, 40))
    cv.rect(ox + 15, oy + 13, 1, 15, rgba(148, 102, 56))
    cv.rect(ox + 17, oy + 13, 1, 15, rgba(84, 54, 30))
    cv.rect(ox + 14, oy + 17, 5, 2, rgba(58, 54, 52))
    cv.rect(ox + 14, oy + 23, 5, 2, rgba(58, 54, 52))
    # Flame: outer, middle, core and a flickering tip
    cv.circle(ox + 16, oy + 10, 5, rgba(216, 84, 32, 235))
    cv.circle(ox + 16, oy + 10, 4, rgba(240, 132, 42))
    cv.circle(ox + 16, oy + 11, 3, rgba(252, 200, 84))
    cv.circle(ox + 16, oy + 12, 1, rgba(255, 244, 190))
    cv.set(ox + 16, oy + 5, rgba(232, 112, 36))
    cv.set(ox + 16, oy + 4, rgba(240, 150, 50, 210))
    cv.set(ox + 13, oy + 9, rgba(232, 112, 36))
    cv.set(ox + 19, oy + 8, rgba(232, 112, 36))
    for px, py in ((12, 6), (20, 7), (17, 2)):
        cv.set(ox + px, oy + py, rgba(250, 190, 90, 200))


def draw_decor_bones(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    bone = rgba(230, 224, 202)
    bone_shadow = rgba(158, 152, 136)
    dark = rgba(58, 52, 46)
    cv.ellipse(ox + 16, oy + 25, 12, 4, rgba(52, 48, 42, 70), blended=True)

    for x0, y0, x1, y1 in ((7, 24, 23, 14), (8, 14, 22, 25)):
        cv.line(ox + x0, oy + y0, ox + x1, oy + y1, bone_shadow, thickness=4)
        cv.line(ox + x0, oy + y0, ox + x1, oy + y1, bone, thickness=2)
        for px, py in ((x0, y0), (x1, y1)):
            cv.circle(ox + px, oy + py, 2, bone_shadow, blended=False)
            cv.circle(ox + px, oy + py, 1, bone)

    # Skull
    cv.circle(ox + 23, oy + 8, 5, bone_shadow)
    cv.circle(ox + 23, oy + 8, 4, bone)
    cv.rect(ox + 21, oy + 11, 5, 3, bone_shadow)
    cv.rect(ox + 21, oy + 11, 5, 2, bone)
    cv.circle(ox + 21, oy + 7, 1, dark)
    cv.circle(ox + 25, oy + 7, 1, dark)
    cv.set(ox + 23, oy + 9, dark)
    for x in (21, 23, 25):
        cv.set(ox + x, oy + 12, bone_shadow)
    cv.set(ox + 20, oy + 4, rgba(255, 250, 236))


def draw_decor_crate(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    wood = rgba(146, 100, 54)
    wood_light = rgba(178, 128, 72)
    frame = rgba(94, 60, 30)
    nail = rgba(196, 192, 180)
    cv.ellipse(ox + 16, oy + 27, 12, 4, rgba(52, 48, 42, 70), blended=True)

    # Top face (seen slightly from above)
    for i, y in enumerate(range(4, 9)):
        half = 7 + i
        cv.rect(ox + 16 - half, oy + y, half * 2 + 1, 1, shade(wood_light, 6 - i * 3))
    for x in (12, 17, 22):
        cv.set(ox + x, oy + 5, frame)
        cv.set(ox + x, oy + 6, frame)

    # Front face
    cv.rect(ox + 6, oy + 8, 21, 21, wood)
    for x in range(8, 27, 6):
        cv.rect(ox + x, oy + 9, 1, 19, shade(wood, -14))
    cv.rect(ox + 6, oy + 8, 21, 2, frame)
    cv.rect(ox + 6, oy + 27, 21, 2, frame)
    cv.rect(ox + 6, oy + 8, 2, 21, frame)
    cv.rect(ox + 25, oy + 8, 2, 21, frame)
    cv.line(ox + 8, oy + 26, ox + 24, oy + 10, shade(wood, -18), thickness=3)
    cv.line(ox + 8, oy + 26, ox + 24, oy + 10, shade(wood_light, 12))
    for px, py in ((8, 10), (24, 10), (8, 26), (24, 26)):
        cv.set(ox + px, oy + py, nail)
    for _ in range(7):
        cv.set(
            ox + 9 + rng.randrange(15),
            oy + 11 + rng.randrange(15),
            shade(wood, rng.choice([-10, 8])),
        )


def draw_decor_barrel(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    body = rgba(140, 94, 52)
    body_light = rgba(172, 122, 72)
    body_dark = rgba(100, 64, 36)
    iron = rgba(58, 54, 52)
    iron_light = rgba(96, 92, 88)
    cv.ellipse(ox + 17, oy + 28, 10, 3, rgba(52, 48, 42, 80), blended=True)

    for y in range(8, 29):
        t = (y - 18) / 10.0
        half = max(7, int(round(10 * math.sqrt(max(0.0, 1.0 - t * t)))))
        cv.rect(ox + 16 - half, oy + y, half * 2 + 1, 1, body)
        cv.rect(ox + 16 - half, oy + y, max(1, half // 2), 1, body_light)
        cv.rect(ox + 14 + half // 2, oy + y, half - half // 2 + 1, 1, body_dark)
    for x in (12, 16, 20):
        cv.line(ox + x, oy + 9, ox + x, oy + 27, shade(body_dark, -4))
    for y in (13, 23):
        half = max(7, int(round(10 * math.sqrt(max(0.0, 1.0 - ((y - 18) / 10.0) ** 2)))))
        cv.rect(ox + 16 - half, oy + y, half * 2 + 1, 2, iron)
        cv.rect(ox + 16 - half, oy + y, half * 2 + 1, 1, iron_light)
    # Lid
    cv.ellipse(ox + 16, oy + 8, 8, 3, rgba(66, 44, 24))
    cv.ellipse(ox + 16, oy + 8, 7, 2, rgba(164, 116, 66))
    cv.ellipse(ox + 16, oy + 8, 4, 1, rgba(140, 96, 52))
    cv.set(ox + 16, oy + 8, rgba(80, 50, 28))
    cv.set(ox + 13, oy + 7, rgba(196, 148, 92))


def draw_decor_rubble(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    cv.ellipse(ox + 16, oy + 26, 12, 4, rgba(52, 48, 42, 70), blended=True)
    chunks = [
        (10, 24, 4, rgba(110, 106, 100)),
        (16, 26, 5, rgba(124, 120, 112)),
        (23, 24, 3, rgba(96, 92, 88)),
        (13, 19, 3, rgba(132, 128, 120)),
        (20, 18, 4, rgba(116, 112, 104)),
        (7, 20, 2, rgba(90, 86, 82)),
        (25, 20, 2, rgba(136, 132, 124)),
        (17, 14, 3, rgba(120, 116, 108)),
    ]
    for cx, cy, radius, col in chunks:
        cv.circle(ox + cx, oy + cy, radius + 1, rgba(56, 54, 52))
        cv.circle(ox + cx, oy + cy, radius, shade(col, rng.randint(-6, 6)))
        cv.circle(ox + cx - 1, oy + cy - 1, max(1, radius - 2), shade(col, 22))
        cv.set(ox + cx + radius - 1, oy + cy + radius - 1, shade(col, -26))
    cv.line(ox + 15, oy + 24, ox + 18, oy + 21, rgba(66, 62, 60))
    cv.set(ox + 21, oy + 16, rgba(88, 84, 80))
    for px, py in ((5, 27), (28, 27), (14, 10), (26, 15)):
        cv.set(ox + px, oy + py, rgba(138, 132, 122, 180))


def _facet(cv: Canvas, ox: int, oy: int, points: tuple, color: Color) -> None:
    edges = tuple(zip(points, points[1:] + points[:1]))
    for y in range(min(p[1] for p in points), max(p[1] for p in points)):
        crossings = sorted(
            x1 + (y - y1) * (x2 - x1) // (y2 - y1)
            for ((x1, y1), (x2, y2)) in edges
            if min(y1, y2) <= y < max(y1, y2)
        )
        for left, right in zip(crossings[::2], crossings[1::2]):
            cv.rect(ox + left, oy + y, right - left + 1, 1, color)


def draw_decor_tree(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    outline = rgba(42, 80, 49)
    deep = rgba(55, 102, 55)
    leaf = rgba(70, 126, 62)
    light = rgba(94, 149, 69)
    tips = rgba(126, 169, 78)
    cv.ellipse(ox + 35, oy + 55, 22, 5, rgba(39, 65, 44, 84))
    _facet(cv, ox, oy, ((25, 36), (39, 35), (38, 51), (44, 56), (35, 59),
                         (31, 56), (22, 58), (20, 55), (26, 49)), rgba(76, 56, 43))
    _facet(cv, ox, oy, ((29, 38), (35, 39), (32, 52), (27, 56), (24, 56), (28, 50)),
           rgba(143, 101, 62))
    _facet(cv, ox, oy, ((10, 17), (16, 9), (24, 8), (30, 4), (40, 5), (45, 10),
                         (52, 11), (56, 19), (55, 24), (59, 31), (57, 38),
                         (51, 43), (44, 43), (39, 48), (31, 46), (24, 48),
                         (19, 43), (12, 42), (6, 36), (5, 28), (9, 24)), outline)
    for x, y, rx, ry in ((19, 29, 12, 11), (26, 17, 13, 10), (39, 16, 12, 9),
                         (46, 27, 10, 12), (33, 33, 13, 11)):
        cv.ellipse(ox + x, oy + y, rx, ry, deep)
        cv.ellipse(ox + x - 2, oy + y - 3, rx - 2, ry - 2, leaf)
    for x, y in ((14, 25), (18, 17), (25, 12), (33, 10), (39, 14), (28, 22),
                 (22, 29), (36, 26), (46, 22), (41, 33), (28, 36), (13, 34)):
        _facet(cv, ox + x, oy + y, ((-4, 0), (-1, -3), (3, -3), (6, 0),
                                     (2, 1), (-1, 3), (-5, 2)), light)
        if rng.randrange(4) != 0:
            cv.rect(ox + x - 1, oy + y - 2, rng.randrange(2, 5), 2, tips)


def draw_decor_grass_tuft(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    cv.ellipse(ox + 32, oy + 51, 21, 5, rgba(53, 95, 49, 96))
    for root, y, tip, top in ((22, 51, 10, 38), (23, 51, 17, 29), (27, 52, 25, 27),
                              (33, 53, 36, 22), (37, 52, 46, 30), (40, 52, 55, 38),
                              (33, 54, 27, 36), (36, 53, 44, 37), (28, 54, 14, 44)):
        _facet(cv, ox, oy, ((root - 3, y), (root - 5, y - 6), (tip, top),
                            (tip + 4, top + 3), (root + 3, y - 5), (root + 2, y + 1)),
               rgba(64, 114, 58))
        cv.line(ox + tip, oy + top, ox + root, oy + y - 5,
                rng.choice((MEADOW_LIGHT, MEADOW_TIPS, rgba(147, 181, 83))), 2)


def draw_decor_rock(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    cv.ellipse(ox + 34, oy + 52, 24, 6, rgba(45, 61, 52, 92))
    _facet(cv, ox, oy, ((7, 38), (12, 22), (24, 13), (38, 12), (50, 21), (54, 34),
                         (51, 48), (40, 55), (22, 54), (10, 49)), rgba(70, 82, 76))
    _facet(cv, ox, oy, ((9, 38), (19, 35), (33, 37), (47, 33), (50, 43), (38, 51),
                         (20, 49), (12, 46)), rgba(112, 120, 104))
    _facet(cv, ox, oy, ((12, 26), (24, 15), (36, 14), (48, 22), (46, 31), (33, 37),
                         (18, 34), (10, 37)), rgba(165, 166, 139))
    _facet(cv, ox, oy, ((15, 26), (25, 17), (36, 16), (40, 19), (31, 20), (24, 25),
                         (20, 30), (13, 32)), rgba(192, 188, 154))
    _facet(cv, ox, oy, ((44, 45), (48, 40), (55, 41), (59, 47), (58, 52), (51, 55),
                         (46, 53)), rgba(95, 107, 95))
    _facet(cv, ox, oy, ((45, 46), (49, 41), (54, 42), (56, 45), (50, 49)),
           rgba(162, 164, 136))
    for x, y in ((15, 35), (19, 36), (35, 17), (40, 20), (43, 22)):
        cv.rect(ox + x, oy + y, rng.randrange(3, 6), 2, rgba(107, 136, 77))
        cv.rect(ox + x, oy + y - 1, 3, 1, rgba(137, 158, 89))
    cv.line(ox + 31, oy + 37, ox + 34, oy + 43, rgba(86, 96, 85))
    cv.line(ox + 34, oy + 43, ox + 39, oy + 45, rgba(86, 96, 85))


def draw_legacy_prop(cv: Canvas, ox: int, oy: int, rng: random.Random, drawer) -> None:
    art = Canvas(MEADOW_PX, MEADOW_PX)
    drawer(art, 0, 0, rng)
    _legacy_cell(cv, ox, oy, art)


def draw_decor_tower(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    """Diamond tower block: dark ashlar masonry with a bronze footing band."""
    cv.rect(ox + 2, oy + 2, 28, 28, rgba(64, 62, 70))
    cv.rect(ox + 2, oy + 2, 28, 2, rgba(98, 96, 106))
    cv.rect(ox + 2, oy + 2, 2, 28, rgba(88, 86, 96))
    cv.rect(ox + 28, oy + 2, 2, 28, rgba(44, 42, 50))
    cv.rect(ox + 2, oy + 28, 28, 2, rgba(38, 36, 44))
    for row in range(4):
        y = oy + 6 + row * 6
        cv.rect(ox + 3, y, 26, 1, rgba(46, 44, 52))
        offset = 3 if row % 2 else 0
        for x in range(offset, 26, 7):
            cv.rect(ox + 3 + x, oy + y - 6, 1, 6, rgba(48, 46, 54))
    for _ in range(10):
        cv.set(
            ox + 4 + rng.randrange(24),
            oy + 4 + rng.randrange(22),
            shade(rgba(70, 68, 76), rng.randint(-14, 14)),
        )
    cv.rect(ox + 4, oy + 24, 24, 3, rgba(150, 110, 52))
    cv.rect(ox + 4, oy + 24, 24, 1, rgba(206, 164, 86))
    _house_clear_corners(cv, ox, oy)


def draw_gate_floor(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    """Boss gate threshold: dark flagstones with a worn rust-red runner."""
    cv.rect(ox, oy, TILE_PX, TILE_PX, rgba(44, 38, 40))
    for sy in (0, 16):
        for sx in (0, 16):
            slab = shade(rgba(78, 66, 66), rng.randint(-5, 5))
            cv.rect(ox + sx + 1, oy + sy + 1, 14, 14, slab)
            cv.rect(ox + sx + 1, oy + sy + 1, 14, 1, shade(slab, 12))
            cv.rect(ox + sx + 1, oy + sy + 14, 14, 1, shade(slab, -16))
    # Worn runner stripe down the middle of the passage.
    cv.rect(ox + 10, oy, 12, TILE_PX, rgba(112, 40, 38))
    cv.rect(ox + 10, oy, 1, TILE_PX, rgba(150, 62, 52))
    cv.rect(ox + 21, oy, 1, TILE_PX, rgba(74, 24, 26))
    for _ in range(14):
        cv.set(ox + 11 + rng.randrange(10), oy + rng.randrange(TILE_PX), rgba(90, 30, 30))


def draw_gate_post(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    """Gate frame pillar: massive dark stone with bronze bands."""
    cv.rect(ox, oy, TILE_PX, TILE_PX, rgba(30, 28, 34))
    cv.rect(ox + 3, oy, 26, TILE_PX, rgba(70, 68, 80))
    cv.rect(ox + 3, oy, 3, TILE_PX, rgba(96, 94, 108))
    cv.rect(ox + 26, oy, 3, TILE_PX, rgba(46, 44, 54))
    for by in range(0, TILE_PX, 8):
        cv.rect(ox + 3, oy + by + 7, 26, 1, rgba(40, 38, 46))
        for _ in range(6):
            cv.set(ox + 7 + rng.randrange(18), oy + by + rng.randrange(7), shade(rgba(70, 68, 80), rng.randint(-14, 10)))
    for by in (4, 24):
        cv.rect(ox + 1, oy + by, 30, 4, rgba(150, 110, 52))
        cv.rect(ox + 1, oy + by, 30, 1, rgba(206, 164, 86))
        cv.rect(ox + 1, oy + by + 3, 30, 1, rgba(96, 66, 30))


# (col, row) -> drawer. The layout is mirrored in data/tilesets/floor1.json.
TILE_DRAWERS = {
    (0, 0): draw_wall,
    (1, 0): draw_floor,
    (2, 0): partial(draw_legacy_grass, variant=0),
    (3, 0): draw_fallback,
    (4, 0): draw_wall_cracked,
    (5, 0): draw_wall_mossy,
    (6, 0): draw_floor_cracked,
    (7, 0): draw_floor_stained,
    (0, 1): partial(draw_legacy_grass, variant=2),
    (1, 1): partial(draw_legacy_grass, variant=3),
    (2, 1): draw_town_cobble,
    (3, 1): draw_town_cobble_b,
    (4, 1): draw_town_cobble_c,
    (6, 1): partial(draw_legacy_prop, drawer=draw_decor_tree),
    (7, 1): partial(draw_legacy_prop, drawer=draw_decor_rock),
    (0, 2): partial(draw_legacy_prop, drawer=draw_decor_grass_tuft),
    (1, 2): draw_decor_house,
    (2, 2): draw_decor_fountain,
    (3, 2): draw_decor_torch,
    (4, 2): draw_decor_bones,
    (5, 2): draw_decor_crate,
    (6, 2): draw_decor_barrel,
    (7, 2): draw_decor_rubble,
    (0, 3): draw_gate_floor,
    (1, 3): draw_gate_post,
    (2, 3): draw_hub_floor,
    (4, 3): draw_decor_tower,
    # Shop parts (JGT-136), layout mirrored in data/tilesets/floor1.json.
    (5, 3): partial(draw_shop_parapet, palette=SHOP_PALETTES["m"], edge="l"),
    (6, 3): partial(draw_shop_parapet, palette=SHOP_PALETTES["m"], edge="m"),
    (7, 3): partial(draw_shop_parapet, palette=SHOP_PALETTES["m"], edge="r"),
    (2, 6): partial(draw_shop_awning, palette=SHOP_PALETTES["m"], edge="l"),
    (3, 6): partial(draw_shop_awning, palette=SHOP_PALETTES["m"], edge="m"),
    (4, 6): partial(draw_shop_awning, palette=SHOP_PALETTES["m"], edge="r"),
    (5, 6): partial(draw_shop_wall, palette=SHOP_PALETTES["m"]),
    (6, 6): partial(draw_shop_window, palette=SHOP_PALETTES["m"]),
    (7, 6): partial(draw_shop_door, palette=SHOP_PALETTES["m"]),
    # House parts (JGT-123), layout mirrored in data/tilesets/floor1.json.
    (0, 4): partial(draw_house_ridge, palette=HOUSE_PALETTES["a"], edge="l"),
    (1, 4): partial(draw_house_ridge, palette=HOUSE_PALETTES["a"], edge="m"),
    (2, 4): partial(draw_house_ridge, palette=HOUSE_PALETTES["a"], edge="r"),
    (3, 4): partial(draw_house_roof, palette=HOUSE_PALETTES["a"], edge="l"),
    (4, 4): partial(draw_house_roof, palette=HOUSE_PALETTES["a"], edge="m"),
    (5, 4): partial(draw_house_roof, palette=HOUSE_PALETTES["a"], edge="r"),
    (6, 4): partial(draw_house_wall, palette=HOUSE_PALETTES["a"]),
    (7, 4): partial(draw_house_window, palette=HOUSE_PALETTES["a"]),
    (0, 5): partial(draw_house_door, palette=HOUSE_PALETTES["a"]),
    (1, 5): partial(draw_house_ridge, palette=HOUSE_PALETTES["b"], edge="l"),
    (2, 5): partial(draw_house_ridge, palette=HOUSE_PALETTES["b"], edge="m"),
    (3, 5): partial(draw_house_ridge, palette=HOUSE_PALETTES["b"], edge="r"),
    (4, 5): partial(draw_house_roof, palette=HOUSE_PALETTES["b"], edge="l"),
    (5, 5): partial(draw_house_roof, palette=HOUSE_PALETTES["b"], edge="m"),
    (6, 5): partial(draw_house_roof, palette=HOUSE_PALETTES["b"], edge="r"),
    (7, 5): partial(draw_house_wall, palette=HOUSE_PALETTES["b"]),
    (0, 6): partial(draw_house_window, palette=HOUSE_PALETTES["b"]),
    (1, 6): partial(draw_house_door, palette=HOUSE_PALETTES["b"]),
}

TILE_DRAWERS.update({(col, row): partial(draw_legacy_route, drawer=drawer) for col, row, drawer in ROUTE_DRAWERS})


def generate(out_path: str, seed: int = DEFAULT_SEED, floor1_base: str | None = None) -> None:
    canvas = Canvas(ATLAS_COLS * TILE_PX, ATLAS_ROWS * TILE_PX)
    for (col, row), drawer in TILE_DRAWERS.items():
        ox, oy = col * TILE_PX, row * TILE_PX
        canvas.clip = (ox, oy, ox + TILE_PX, oy + TILE_PX)
        rng = random.Random(seed + row * ATLAS_COLS + col)
        drawer(canvas, ox, oy, rng)
    if floor1_base:
        preserve_floor1_dungeon(canvas, floor1_base)
    canvas.clip = (0, 0, canvas.width, canvas.height)
    write_png(out_path, canvas.width, canvas.height, canvas.data)
    print(f"Generated {os.path.abspath(out_path)} ({canvas.width}x{canvas.height})")


def preserve_floor1_dungeon(canvas: Canvas, path: str) -> None:
    with open(path, "rb") as source:
        png = source.read()
    header = struct.pack(">IIBBBBB", canvas.width, canvas.height, 8, 6, 0, 0, 0)
    if png[:29] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR" + header:
        raise ValueError("Expected the original 256x224 RGBA Floor 1 atlas")
    compressed = bytearray()
    offset = 8
    while offset < len(png):
        size, kind = struct.unpack_from(">I4s", png, offset)
        if kind == b"IDAT":
            compressed.extend(png[offset + 8:offset + 8 + size])
        offset += size + 12
    pixels = zlib.decompress(compressed)
    stride = canvas.width * 4 + 1
    if len(pixels) != stride * canvas.height or any(pixels[::stride]):
        raise ValueError("Expected unfiltered scanlines in the Floor 1 atlas")
    for y in range(TILE_PX):
        for col in (0, 1, 4, 5, 6, 7):
            start = col * TILE_PX * 4
            target = y * (stride - 1) + start
            source = y * stride + 1 + start
            canvas.data[target:target + TILE_PX * 4] = pixels[source:source + TILE_PX * 4]


def generate_meadow(tiles_dir: str, seed: int) -> None:
    ground = Canvas(MEADOW_PX * 5, MEADOW_PX)
    for variant, salt in enumerate((2, 1, 8, 9, 4)):
        _grass_field(ground, variant * MEADOW_PX, 0, random.Random(seed + salt), variant)
    write_png(os.path.join(tiles_dir, "meadow.png"), ground.width, ground.height, ground.data)

    props = Canvas(MEADOW_PX * 3, MEADOW_PX)
    for index, (cell, drawer) in enumerate(NATURAL_PROPS.items()):
        col, row = cell
        drawer(props, index * MEADOW_PX, 0, random.Random(seed + row * ATLAS_COLS + col))
    write_png(os.path.join(tiles_dir, "foliage.png"), props.width, props.height, props.data)


NATURAL_PROPS = {(6, 1): draw_decor_tree, (0, 2): draw_decor_grass_tuft, (7, 1): draw_decor_rock}


def main() -> None:
    script_dir = os.path.dirname(os.path.abspath(__file__))
    repo_root = os.path.dirname(script_dir)
    parser = argparse.ArgumentParser(description="Generate the original world tile atlas.")
    parser.add_argument(
        "--out",
        default=os.path.join(repo_root, DEFAULT_OUT),
        help=f"Output PNG path (default: <repo>/{DEFAULT_OUT}).",
    )
    parser.add_argument(
        "--seed",
        type=int,
        default=DEFAULT_SEED,
        help=f"Seed for the deterministic tile noise (default: {DEFAULT_SEED}).",
    )
    parser.add_argument("--meadow-dir", help="Also write the native meadow and foliage atlases.")
    parser.add_argument("--routes-dir", help="Also write the native road and path atlas.")
    parser.add_argument("--floor1-base", help="Preserve the dungeon cells from this Floor 1 PNG.")
    args = parser.parse_args()
    generate(args.out, args.seed, args.floor1_base)
    if args.meadow_dir:
        generate_meadow(args.meadow_dir, args.seed)
    if args.routes_dir:
        generate_routes(args.routes_dir, args.seed)


if __name__ == "__main__":
    main()
