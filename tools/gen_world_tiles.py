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

STONE_PX = 64
ROAD_BASE = rgba(125, 118, 104)
DIRT_BASE = rgba(157, 128, 86)
ROUTE_PX = 64
PATH_VARIANTS = 4
PATH_EDGE_MASKS = 15


def _stone(cv: Canvas, x: int, y: int, w: int, h: int, color: Color, rng: random.Random, relief: int) -> None:
    cv.rect(x + 2, y, w - 4, h, shade(color, -relief))
    cv.rect(x, y + 2, w, h - 4, shade(color, -relief))
    cv.rect(x + 2, y + 2, w - 4, h - 5, color)
    cv.rect(x + 2, y, w - 5, 2, shade(color, relief))
    cv.rect(x, y + 2, 2, h - 6, shade(color, relief // 2))
    cv.rect(x + 3, y + h - 3, w - 6, 1, shade(color, -relief // 2))
    for _ in range(w * h // 55):
        px = x + rng.randrange(3, w - 5)
        py = y + rng.randrange(3, h - 4)
        tint = shade(color, rng.choice((-12, -7, 7, 12)))
        cv.rect(px, py, rng.randrange(2, 5), 2, tint)
        cv.set(px + 1, py + 2, tint)


def draw_wall(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    cv.rect(ox, oy, STONE_PX, STONE_PX, rgba(39, 42, 51))
    for row, (top, height) in enumerate(((0, 21), (21, 22), (43, 21))):
        shift = (0, 16, 7)[row]
        for col in range(-1, 2):
            x = ox + shift + col * 32
            brick = shade(rgba(73, 78, 91), rng.randint(-8, 8))
            _stone(cv, x + 1, oy + top + 1, 30, height - 2, brick, rng, 26)
            cv.rect(x + 3, oy + top + 3, 24, 1, shade(brick, 32))


def _fissure(cv: Canvas, ox: int, oy: int, points: tuple, dark: Color, rim: Color) -> None:
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        cv.line(ox + x0 + 2, oy + y0, ox + x1 + 2, oy + y1, rim)
        cv.line(ox + x0, oy + y0, ox + x1, oy + y1, dark, thickness=2)


def draw_wall_cracked(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    draw_wall(cv, ox, oy, rng)
    dark, rim = rgba(30, 31, 41), rgba(115, 119, 131)
    _fissure(cv, ox, oy, ((41, 5), (37, 14), (41, 23), (35, 33), (40, 43), (33, 57)), dark, rim)
    _fissure(cv, ox, oy, ((35, 33), (26, 37), (21, 42)), dark, rim)
    cv.rect(ox + 37, oy + 21, 5, 4, dark)


def draw_wall_mossy(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    draw_wall(cv, ox, oy, rng)
    for x, y in ((13, 41), (19, 41), (23, 44), (27, 48), (30, 51), (36, 55),
                 (44, 40), (49, 42), (53, 46), (16, 23), (19, 26)):
        cv.ellipse(ox + x, oy + y, rng.randint(3, 6), 3, rgba(43, 62, 50))
        cv.rect(ox + x - 2, oy + y - 2, 5, 3, rgba(71, 94, 62))
        cv.rect(ox + x, oy + y - 3, 3, 2, rgba(98, 117, 70))


def _flagstones(cv: Canvas, ox: int, oy: int, rng: random.Random, base: Color, grout: Color) -> None:
    cv.rect(ox, oy, STONE_PX, STONE_PX, grout)
    for y, height, shift in ((0, 32, 0), (32, 32, 16)):
        for col in range(-1, 2):
            x = ox + shift + col * 32
            slab = shade(base, rng.randint(-7, 7))
            _stone(cv, x + 1, oy + y + 1, 30, height - 2, slab, rng, 13)


def draw_floor(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    _flagstones(cv, ox, oy, rng, rgba(142, 143, 151), rgba(103, 105, 117))


def draw_floor_cracked(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    draw_floor(cv, ox, oy, rng)
    dark, rim = rgba(87, 88, 101), rgba(162, 164, 173)
    _fissure(cv, ox, oy, ((11, 7), (18, 14), (16, 22), (25, 29), (21, 38), (32, 46), (39, 49)), dark, rim)
    _fissure(cv, ox, oy, ((21, 38), (13, 41), (9, 47)), dark, rim)


def draw_floor_stained(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    draw_floor(cv, ox, oy, rng)
    cv.ellipse(ox + 44, oy + 18, 11, 7, rgba(129, 126, 127))
    cv.ellipse(ox + 45, oy + 19, 8, 5, rgba(118, 115, 119))
    cv.ellipse(ox + 44, oy + 20, 5, 3, rgba(109, 109, 116))
    cv.rect(ox + 35, oy + 24, 4, 2, rgba(126, 123, 126))
    cv.rect(ox + 54, oy + 12, 3, 2, rgba(126, 123, 126))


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
    cv.rect(ox, oy, STONE_PX, STONE_PX, rgba(42, 35, 54))
    _stone(cv, ox + 4, oy + 4, 56, 56, rgba(71, 55, 86), rng, 22)
    for x, y, w, h in ((24, 15, 17, 5), (19, 19, 7, 7), (39, 19, 7, 11),
                       (33, 26, 10, 6), (29, 31, 8, 8), (29, 44, 8, 7)):
        cv.rect(ox + x + 1, oy + y + 2, w, h, rgba(44, 31, 53))
        cv.rect(ox + x, oy + y, w, h, rgba(224, 179, 120))


def draw_town_cobble(cv: Canvas, ox: int, oy: int, rng: random.Random, variant: int = 0) -> None:
    cv.rect(ox, oy, STONE_PX, STONE_PX, rgba(118, 105, 94))
    colors = (rgba(165, 148, 130), rgba(168, 153, 136), rgba(160, 147, 135))
    rows = ((0, (16, 19, 13, 16)), (9, (15, 16, 18, 15)),
            (3, (17, 14, 16, 17)), (12, (18, 15, 17, 14)))
    for row, (shift, widths) in enumerate(rows):
        y = oy + row * 16
        x = ox + shift - STONE_PX
        for w in widths * 2:
            if x + w > ox:
                cobble = shade(colors[variant], rng.randint(-9, 9))
                _stone(cv, x + 1, y + 1, w - 2, 14, cobble, rng, 14)
            x += w
    if variant == 1:
        for x, y in ((25, 32), (22, 31), (27, 30), (47, 47)):
            cv.rect(ox + x, oy + y, 3, 2, rgba(106, 119, 75))
    if variant == 2:
        cv.ellipse(ox + 39, oy + 42, 8, 4, rgba(110, 119, 124))
        cv.rect(ox + 36, oy + 40, 7, 2, rgba(142, 151, 152))


def draw_hub_floor(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    _flagstones(cv, ox, oy, rng, rgba(193, 180, 155), rgba(137, 123, 108))
    for y in range(-7, 8):
        half = 7 - abs(y)
        cv.rect(ox + 32 - half, oy + 32 + y, half * 2 + 1, 1, rgba(126, 103, 77))
        if half > 1:
            cv.rect(ox + 34 - half, oy + 32 + y, half * 2 - 3, 1, rgba(181, 143, 91))
    cv.rect(ox + 30, oy + 30, 4, 4, rgba(211, 178, 113))


def draw_court_floor(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    cv.rect(ox, oy, STONE_PX, STONE_PX, rgba(125, 111, 101))
    for row in range(4):
        for col in range(4):
            color = rgba(173, 151, 133)
            if (row + col) % 2 == 1:
                color = rgba(153, 132, 118)
            _stone(cv, ox + col * 16 + 1, oy + row * 16 + 1, 14, 14,
                   shade(color, rng.randint(-5, 5)), rng, 12)


def draw_legacy_stone(cv: Canvas, ox: int, oy: int, rng: random.Random, drawer) -> None:
    art = Canvas(STONE_PX, STONE_PX)
    drawer(art, 0, 0, rng)
    _legacy_cell(cv, ox, oy, art)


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


ARCHITECTURE_PX = 64

HOUSE_PALETTES = {
    "a": {
        "roof_dark": rgba(76, 38, 43),
        "roof_mid": rgba(156, 73, 61),
        "roof_light": rgba(205, 115, 81),
        "ridge": rgba(233, 151, 103),
        "wall": rgba(222, 198, 158),
        "wall_shadow": rgba(181, 151, 116),
        "timber": rgba(117, 75, 52),
        "timber_dark": rgba(64, 44, 40),
        "glass": rgba(203, 145, 75),
    },
    "b": {
        "roof_dark": rgba(44, 49, 67),
        "roof_mid": rgba(82, 101, 124),
        "roof_light": rgba(119, 143, 155),
        "ridge": rgba(164, 180, 175),
        "wall": rgba(173, 182, 149),
        "wall_shadow": rgba(130, 146, 126),
        "timber": rgba(86, 99, 86),
        "timber_dark": rgba(48, 58, 57),
        "glass": rgba(147, 180, 166),
    },
}

SHOP_PALETTES = {
    "m": {
        "parapet": rgba(142, 110, 83),
        "parapet_light": rgba(199, 163, 116),
        "wall": rgba(190, 148, 102),
        "wall_shadow": rgba(142, 103, 75),
        "timber": rgba(86, 66, 55),
        "timber_dark": rgba(52, 42, 39),
        "awning_a": rgba(46, 122, 114),
        "awning_b": rgba(223, 187, 121),
        "sign_board": rgba(81, 61, 49),
        "sign_ink": rgba(231, 190, 117),
    },
}

HOUSE_GLASS_LIGHT = rgba(255, 224, 154)
HOUSE_GLOW = rgba(199, 131, 70)
ARCHITECTURE_CLEAR = rgba(0, 0, 0, 0)


def _house_clear_corners(cv: Canvas, ox: int, oy: int) -> None:
    for x in (0, TILE_PX - 1):
        for y in (0, TILE_PX - 1):
            cv.set(ox + x, oy + y, ARCHITECTURE_CLEAR)


def draw_decor_house(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    pal = HOUSE_PALETTES["a"]
    cv.ellipse(ox + 32, oy + 57, 28, 5, rgba(46, 39, 39, 115))
    cv.rect(ox + 43, oy + 5, 10, 21, pal["timber"])
    cv.rect(ox + 41, oy + 4, 14, 4, pal["timber_dark"])
    cv.rect(ox + 43, oy + 8, 4, 12, pal["roof_light"])
    cv.rect(ox + 10, oy + 31, 44, 27, pal["timber_dark"])
    cv.rect(ox + 14, oy + 34, 36, 20, pal["wall"])
    cv.rect(ox + 14, oy + 36, 36, 4, pal["wall_shadow"])
    for y in range(11, 36):
        inset = max(4, 20 - (y - 11))
        cv.rect(ox + inset, oy + y, 64 - inset * 2, 1, pal["roof_dark"])
        if y < 32:
            cv.rect(ox + inset + 2, oy + y, 60 - inset * 2, 1, pal["roof_mid"])
            if y % 6 == 0:
                cv.rect(ox + inset + 2, oy + y, 60 - inset * 2, 1, pal["roof_light"])
                for x in range(8 + (y // 6 % 2) * 5, 60, 10):
                    if inset + 3 < x < 61 - inset:
                        cv.rect(ox + x, oy + y - 2, 2, 3, pal["roof_dark"])
    cv.rect(ox + 5, oy + 33, 54, 2, pal["ridge"])
    cv.rect(ox + 17, oy + 42, 12, 10, pal["timber_dark"])
    cv.rect(ox + 19, oy + 44, 8, 5, HOUSE_GLASS_LIGHT)
    cv.rect(ox + 22, oy + 44, 2, 5, pal["timber"])
    cv.rect(ox + 34, oy + 39, 13, 19, pal["timber_dark"])
    cv.rect(ox + 37, oy + 42, 8, 16, pal["timber"])
    cv.rect(ox + 42, oy + 49, 2, 2, HOUSE_GLASS_LIGHT)
    cv.rect(ox + 32, oy + 57, 17, 3, pal["wall_shadow"])


def _architecture_end(cv: Canvas, ox: int, oy: int, pal: dict, edge: str, top: int, height: int) -> None:
    if edge == "l":
        cv.rect(ox, oy + top, 4, height, pal["timber_dark"])
        cv.rect(ox + 4, oy + top, 4, height, pal["timber"])
    elif edge == "r":
        cv.rect(ox + 57, oy + top, 3, height, pal["timber"])
        cv.rect(ox + 60, oy + top, 4, height, pal["timber_dark"])


def _roof_courses(cv: Canvas, ox: int, oy: int, pal: dict, rng: random.Random, courses: tuple) -> None:
    for row, y in enumerate(courses):
        cv.rect(ox, oy + y, 64, 8, pal["roof_mid"])
        cv.rect(ox, oy + y, 64, 2, shade(pal["roof_mid"], -19))
        cv.rect(ox, oy + y + 6, 64, 2, pal["roof_light"])
        for x in range(7 + row % 2 * 8, 61, 16):
            cv.rect(ox + x, oy + y + 2, 2, 6, pal["roof_dark"])
            width = min(rng.randrange(5, 11), 60 - x)
            cv.rect(ox + x + 2, oy + y + 4, width, 2, shade(pal["roof_mid"], 10))


def draw_house_ridge(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict, edge: str) -> None:
    pal = palette
    cv.rect(ox, oy + 14, 64, 50, pal["roof_mid"])
    _roof_courses(cv, ox, oy, pal, rng, (24, 32, 40, 48, 56))
    cv.rect(ox, oy + 13, 64, 3, pal["roof_dark"])
    cv.rect(ox, oy + 16, 64, 5, pal["ridge"])
    cv.rect(ox, oy + 21, 64, 3, pal["roof_light"])
    for x in (13, 29, 45):
        cv.rect(ox + x, oy + 18, 2, 5, pal["roof_mid"])
    _architecture_end(cv, ox, oy, pal, edge, 16, 48)
    if edge != "m":
        x = ox if edge == "l" else ox + 60
        cv.rect(x, oy + 13, 4, 3, ARCHITECTURE_CLEAR)


def draw_house_roof(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict, edge: str) -> None:
    pal = palette
    _roof_courses(cv, ox, oy, pal, rng, (0, 8, 16, 24, 32, 40))
    cv.rect(ox, oy + 48, 64, 4, pal["ridge"])
    cv.rect(ox, oy + 52, 64, 5, pal["timber"])
    cv.rect(ox, oy + 57, 64, 7, pal["timber_dark"])
    _architecture_end(cv, ox, oy, pal, edge, 0, 48)


def _house_wall_base(cv: Canvas, ox: int, oy: int, pal: dict, rng: random.Random) -> None:
    cv.rect(ox, oy, 64, 64, pal["wall"])
    cv.rect(ox, oy + 4, 64, 5, pal["wall_shadow"])
    for i in range(7):
        x = rng.randrange(9, 49)
        y = rng.randrange(11, 54)
        cv.rect(ox + x, oy + y, rng.randrange(3, 8), 2, shade(pal["wall"], -9))
    cv.rect(ox, oy, 64, 4, pal["timber_dark"])
    cv.rect(ox + 1, oy + 4, 5, 53, pal["timber"])
    cv.rect(ox + 58, oy + 4, 5, 53, pal["timber_dark"])
    cv.rect(ox, oy + 4, 2, 52, pal["timber_dark"])
    cv.rect(ox + 62, oy + 4, 2, 52, pal["timber_dark"])
    cv.rect(ox, oy + 56, 64, 8, pal["wall_shadow"])
    cv.rect(ox, oy + 62, 64, 2, pal["timber_dark"])


def draw_house_wall(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict) -> None:
    _house_wall_base(cv, ox, oy, palette, rng)
    cv.line(ox + 5, oy + 48, ox + 27, oy + 26, palette["wall_shadow"])
    cv.line(ox + 6, oy + 49, ox + 28, oy + 27, palette["wall_shadow"])


def draw_house_window(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict) -> None:
    pal = palette
    _house_wall_base(cv, ox, oy, pal, rng)
    cv.rect(ox + 13, oy + 12, 38, 34, pal["timber_dark"])
    for x in (16, 34):
        cv.rect(ox + x, oy + 16, 14, 25, pal["glass"])
        cv.rect(ox + x + 2, oy + 17, 10, 5, shade(pal["glass"], 35))
    cv.rect(ox + 16, oy + 28, 32, 3, pal["timber_dark"])
    cv.rect(ox + 10, oy + 42, 44, 4, pal["timber"])
    cv.rect(ox + 12, oy + 46, 40, 5, pal["timber_dark"])
    for x in (17, 24, 36, 44):
        cv.rect(ox + x, oy + 43, 4, 3, rgba(84, 115, 78))
        cv.rect(ox + x + 1, oy + 41, 3, 3, pal["ridge"])


def _door_leaf(cv: Canvas, ox: int, oy: int, w: int, h: int, pal: dict) -> None:
    cv.rect(ox, oy, w, h, pal["timber"])
    cv.rect(ox + 2, oy + 1, 2, h - 1, shade(pal["timber"], 20))
    cv.rect(ox + w - 3, oy, 3, h, pal["timber_dark"])
    cv.rect(ox, oy + h - 11, w, 3, pal["timber_dark"])
    cv.rect(ox + w - 7, oy + h // 2, 4, 3, HOUSE_GLASS_LIGHT)


def draw_house_door(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict) -> None:
    pal = palette
    _house_wall_base(cv, ox, oy, pal, rng)
    cv.rect(ox + 12, oy + 6, 40, 55, pal["timber_dark"])
    cv.rect(ox + 15, oy + 10, 35, 48, shade(HOUSE_GLOW, -49))
    cv.rect(ox + 19, oy + 12, 28, 40, HOUSE_GLOW)
    cv.rect(ox + 28, oy + 13, 15, 7, HOUSE_GLASS_LIGHT)
    cv.rect(ox + 16, oy + 50, 32, 8, shade(HOUSE_GLOW, -22))
    _door_leaf(cv, ox + 15, oy + 10, 14, 48, pal)
    cv.rect(ox + 14, oy + 58, 36, 6, rgba(128, 124, 116))
    cv.rect(ox + 14, oy + 58, 36, 2, rgba(180, 174, 160))


def _shop_wall_base(cv: Canvas, ox: int, oy: int, pal: dict, rng: random.Random) -> None:
    cv.rect(ox, oy, 64, 64, pal["wall"])
    for row, y in enumerate(range(8, 56, 12)):
        cv.rect(ox, oy + y, 64, 2, pal["wall_shadow"])
        cv.rect(ox, oy + y + 2, 64, 2, shade(pal["wall"], 12))
        for x in range(10 + row % 2 * 10, 56, 20):
            cv.rect(ox + x, oy + y + 3, 2, 9, pal["wall_shadow"])
            cv.rect(ox + x + 3, oy + y + 6, rng.randrange(3, 8), 2, shade(pal["wall"], -8))
    cv.rect(ox, oy, 64, 6, pal["timber_dark"])
    cv.rect(ox + 1, oy + 6, 5, 50, pal["timber"])
    cv.rect(ox + 58, oy + 6, 5, 50, pal["timber_dark"])
    cv.rect(ox, oy + 6, 2, 50, pal["timber_dark"])
    cv.rect(ox + 62, oy + 6, 2, 50, pal["timber_dark"])
    cv.rect(ox, oy + 56, 64, 8, pal["timber"])
    cv.rect(ox, oy + 62, 64, 2, pal["timber_dark"])


def draw_shop_parapet(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict, edge: str) -> None:
    pal = palette
    cv.rect(ox, oy + 8, 64, 56, pal["parapet"])
    cv.rect(ox, oy + 8, 64, 5, pal["parapet_light"])
    cv.rect(ox, oy + 13, 64, 3, pal["timber"])
    cv.rect(ox, oy + 19, 64, 4, shade(pal["parapet_light"], -13))
    cv.rect(ox, oy + 25, 64, 24, pal["sign_board"])
    cv.rect(ox, oy + 25, 64, 2, pal["parapet_light"])
    cv.rect(ox, oy + 47, 64, 2, pal["timber_dark"])
    cv.rect(ox, oy + 54, 64, 3, shade(pal["parapet"], -16))
    cv.rect(ox, oy + 60, 64, 4, pal["timber_dark"])
    for x in (8, 53):
        cv.rect(ox + x, oy + 31, 3, 3, pal["parapet_light"])
        cv.rect(ox + x, oy + 40, 3, 3, shade(pal["parapet_light"], -37))
    if edge == "m":
        cv.rect(ox + 16, oy + 29, 32, 17, pal["timber_dark"])
        cv.rect(ox + 18, oy + 31, 28, 13, pal["sign_ink"])
        cv.rect(ox + 22, oy + 35, 20, 5, pal["sign_board"])
        cv.rect(ox + 29, oy + 33, 6, 9, pal["sign_board"])
    _architecture_end(cv, ox, oy, pal, edge, 12, 48)


def draw_shop_awning(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict, edge: str) -> None:
    pal = palette
    backing = shade(pal["wall_shadow"], -37)
    outer_shadow = rgba(44, 38, 41, 130)
    for x in range(64):
        fold = (x + 8) % 16
        depth = 51 - abs(8 - fold) // 2
        stripe = pal["awning_a"] if ((x + 8) // 16) % 2 == 0 else pal["awning_b"]
        cv.rect(ox + x, oy, 1, depth, stripe)
        cv.rect(ox + x, oy + 8, 1, 5, shade(stripe, 21))
        cv.rect(ox + x, oy + 34, 1, depth - 34, shade(stripe, -19))
        cv.rect(ox + x, oy + depth - 3, 1, 3, shade(stripe, -39))
        outside = (edge == "l" and x < 2) or (edge == "r" and x >= 62)
        cv.rect(ox + x, oy + depth, 1, 64 - depth, outer_shadow if outside else backing)
    cv.rect(ox, oy, 64, 5, pal["timber_dark"])
    cv.rect(ox, oy + 5, 64, 2, pal["timber"])
    _architecture_end(cv, ox, oy, pal, edge, 0, 47)


def draw_shop_wall(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict) -> None:
    _shop_wall_base(cv, ox, oy, palette, rng)
    cv.rect(ox + 12, oy + 16, 40, 6, palette["wall_shadow"])
    cv.rect(ox + 13, oy + 16, 38, 2, palette["parapet_light"])


def draw_shop_window(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict) -> None:
    pal = palette
    _shop_wall_base(cv, ox, oy, pal, rng)
    cv.rect(ox + 6, oy + 10, 52, 37, pal["timber_dark"])
    cv.rect(ox + 9, oy + 14, 46, 28, rgba(146, 115, 83))
    cv.rect(ox + 9, oy + 14, 46, 6, rgba(217, 174, 109))
    cv.rect(ox + 30, oy + 14, 4, 30, pal["timber"])
    for x, color in ((15, pal["sign_ink"]), (25, rgba(163, 105, 72)), (41, rgba(106, 154, 118)), (49, pal["sign_ink"])):
        cv.rect(ox + x - 3, oy + 33, 7, 10, color)
        cv.rect(ox + x - 2, oy + 30, 5, 4, shade(color, 26))
    cv.rect(ox + 4, oy + 43, 56, 4, pal["parapet_light"])
    cv.rect(ox + 6, oy + 47, 52, 5, pal["timber_dark"])


def draw_shop_door(cv: Canvas, ox: int, oy: int, rng: random.Random, palette: dict) -> None:
    pal = palette
    _shop_wall_base(cv, ox, oy, pal, rng)
    cv.rect(ox + 12, oy + 7, 40, 54, pal["timber_dark"])
    cv.rect(ox + 16, oy + 10, 32, 9, pal["sign_ink"])
    cv.rect(ox + 23, oy + 10, 2, 9, pal["timber"])
    cv.rect(ox + 39, oy + 10, 2, 9, pal["timber"])
    cv.rect(ox + 16, oy + 22, 32, 37, shade(HOUSE_GLOW, -46))
    cv.rect(ox + 26, oy + 25, 19, 27, HOUSE_GLOW)
    cv.rect(ox + 29, oy + 26, 14, 4, pal["sign_ink"])
    _door_leaf(cv, ox + 16, oy + 22, 13, 37, pal)
    cv.rect(ox + 12, oy + 58, 40, 6, pal["wall_shadow"])
    cv.rect(ox + 12, oy + 58, 40, 2, pal["parapet_light"])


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


STONE_DRAWERS = {
    (0, 0): draw_wall,
    (1, 0): draw_floor,
    (3, 0): draw_fallback,
    (4, 0): draw_wall_cracked,
    (5, 0): draw_wall_mossy,
    (6, 0): draw_floor_cracked,
    (7, 0): draw_floor_stained,
    (2, 1): draw_town_cobble,
    (3, 1): partial(draw_town_cobble, variant=1),
    (4, 1): partial(draw_town_cobble, variant=2),
    (2, 3): draw_hub_floor,
}

COURT_CELL = (5, 1)


# (col, row) -> drawer. The layout is mirrored in data/tilesets/floor1.json.
TILE_DRAWERS = {
    (2, 0): partial(draw_legacy_grass, variant=0),
    (0, 1): partial(draw_legacy_grass, variant=2),
    (1, 1): partial(draw_legacy_grass, variant=3),
    (6, 1): partial(draw_legacy_prop, drawer=draw_decor_tree),
    (7, 1): partial(draw_legacy_prop, drawer=draw_decor_rock),
    (0, 2): partial(draw_legacy_prop, drawer=draw_decor_grass_tuft),
    (2, 2): draw_decor_fountain,
    (3, 2): draw_decor_torch,
    (4, 2): draw_decor_bones,
    (5, 2): draw_decor_crate,
    (6, 2): draw_decor_barrel,
    (7, 2): draw_decor_rubble,
    (0, 3): draw_gate_floor,
    (1, 3): draw_gate_post,
    (4, 3): draw_decor_tower,
}

TILE_DRAWERS.update({(col, row): partial(draw_legacy_route, drawer=drawer) for col, row, drawer in ROUTE_DRAWERS})

TILE_DRAWERS.update({cell: partial(draw_legacy_stone, drawer=drawer) for cell, drawer in STONE_DRAWERS.items()})


ARCHITECTURE_DRAWERS = {
    (1, 2): draw_decor_house,
    (5, 3): partial(draw_shop_parapet, palette=SHOP_PALETTES["m"], edge="l"),
    (6, 3): partial(draw_shop_parapet, palette=SHOP_PALETTES["m"], edge="m"),
    (7, 3): partial(draw_shop_parapet, palette=SHOP_PALETTES["m"], edge="r"),
    (2, 6): partial(draw_shop_awning, palette=SHOP_PALETTES["m"], edge="l"),
    (3, 6): partial(draw_shop_awning, palette=SHOP_PALETTES["m"], edge="m"),
    (4, 6): partial(draw_shop_awning, palette=SHOP_PALETTES["m"], edge="r"),
    (5, 6): partial(draw_shop_wall, palette=SHOP_PALETTES["m"]),
    (6, 6): partial(draw_shop_window, palette=SHOP_PALETTES["m"]),
    (7, 6): partial(draw_shop_door, palette=SHOP_PALETTES["m"]),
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


def _architecture_cell(col: int, row: int, seed: int) -> Canvas:
    art = Canvas(ARCHITECTURE_PX, ARCHITECTURE_PX)
    rng = random.Random(seed + row * ATLAS_COLS + col)
    ARCHITECTURE_DRAWERS[col, row](art, 0, 0, rng)
    return art


def generate_architecture(tiles_dir: str, seed: int) -> None:
    size = ARCHITECTURE_PX
    atlas = Canvas(ATLAS_COLS * size, ATLAS_ROWS * size)
    for col, row in ARCHITECTURE_DRAWERS:
        art = _architecture_cell(col, row, seed)
        for y in range(size):
            start = ((row * size + y) * atlas.width + col * size) * 4
            atlas.data[start:start + size * 4] = art.data[y * size * 4:(y + 1) * size * 4]
    write_png(os.path.join(tiles_dir, "architecture.png"), atlas.width, atlas.height, atlas.data)


def generate_stonework(tiles_dir: str, seed: int) -> None:
    canvas = Canvas(ATLAS_COLS * STONE_PX, 4 * STONE_PX)
    for (col, row), drawer in {**STONE_DRAWERS, COURT_CELL: draw_court_floor}.items():
        ox, oy = col * STONE_PX, row * STONE_PX
        canvas.clip = (ox, oy, ox + STONE_PX, oy + STONE_PX)
        drawer(canvas, ox, oy, random.Random(seed + row * ATLAS_COLS + col))
    write_png(os.path.join(tiles_dir, "stonework.png"), canvas.width, canvas.height, canvas.data)


def generate(out_path: str, seed: int = DEFAULT_SEED, floor1_base: str | None = None) -> None:
    canvas = Canvas(ATLAS_COLS * TILE_PX, ATLAS_ROWS * TILE_PX)
    for (col, row), drawer in TILE_DRAWERS.items():
        ox, oy = col * TILE_PX, row * TILE_PX
        canvas.clip = (ox, oy, ox + TILE_PX, oy + TILE_PX)
        rng = random.Random(seed + row * ATLAS_COLS + col)
        drawer(canvas, ox, oy, rng)
    for col, row in ARCHITECTURE_DRAWERS:
        ox, oy = col * TILE_PX, row * TILE_PX
        canvas.clip = (ox, oy, ox + TILE_PX, oy + TILE_PX)
        _legacy_cell(canvas, ox, oy, _architecture_cell(col, row, seed))
        _house_clear_corners(canvas, ox, oy)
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
    parser.add_argument("--stonework-dir", help="Also write the native stonework atlas.")
    parser.add_argument("--architecture-dir", help="Also write the native architecture atlas.")
    parser.add_argument("--floor1-base", help="Preserve the dungeon cells from this Floor 1 PNG.")
    args = parser.parse_args()
    generate(args.out, args.seed, args.floor1_base)
    if args.meadow_dir:
        generate_meadow(args.meadow_dir, args.seed)
    if args.stonework_dir:
        generate_stonework(args.stonework_dir, args.seed)
    if args.architecture_dir:
        generate_architecture(args.architecture_dir, args.seed)
    if args.routes_dir:
        generate_routes(args.routes_dir, args.seed)


if __name__ == "__main__":
    main()
