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
PROP_PX = 64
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


def _prop_shadow(cv: Canvas, ox: int, oy: int, width: int, y: int = 53) -> None:
    cv.ellipse(ox + 32, oy + y, width, 7, rgba(31, 30, 36, 52))
    cv.ellipse(ox + 32, oy + y, width - 5, 4, rgba(27, 27, 32, 92))


def _basin(cv: Canvas, ox: int, oy: int, size: int, phase: int = 0) -> None:
    center = size // 2
    def oval(y: int, rx: int, ry: int, color: Color) -> None:
        cv.ellipse(ox + center, oy + y * size // 64, rx * size // 64, ry * size // 64, color)

    oval(44, 28, 15, rgba(25, 35, 42, 68))
    oval(40, 29, 17, rgba(36, 48, 55))
    oval(38, 28, 16, rgba(88, 106, 109))
    oval(34, 29, 17, rgba(46, 63, 67))
    oval(33, 28, 16, rgba(159, 175, 169))
    oval(35, 24, 12, rgba(62, 84, 87))
    oval(35, 22, 10, rgba(18, 69, 89))
    oval(34, 20, 8, rgba(30, 111, 129))
    for x, y, length in ((14, 34, 7), (21, 29, 6), (36, 39, 10), (43, 32, 7), (17, 39, 4)):
        cv.rect(ox + (x + (0, -2, 2)[phase % 3]) * size // 64, oy + y * size // 64, length * size // 64, 2, rgba(87, 181, 180))
    for x, y in ((11, 46), (20, 51), (32, 53), (44, 51), (53, 46)):
        px, py = ox + x * size // 64, oy + y * size // 64
        cv.line(px, py, px, py + size // 16, rgba(51, 69, 75), 2)
    oval(34, 8, 4, rgba(16, 78, 93))
    cv.rect(ox + center - size // 16, oy + size * 23 // 64, size // 8, size // 6, rgba(112, 136, 130))
    oval(25, 7, 3, rgba(57, 87, 91))
    oval(23, 7, 3, rgba(168, 202, 187))
    cv.line(ox + center, oy + size * 13 // 64, ox + center, oy + size * 24 // 64, rgba(136, 227, 217), 2)
    for side in (-1, 1):
        cv.line(ox + center, oy + size * 13 // 64, ox + center + side * size // 10,
                oy + size * 19 // 64, rgba(94, 195, 201), 2)
        cv.rect(ox + center + side * size // 9, oy + size * 30 // 64, 2, size // 12, rgba(150, 224, 214))


def draw_decor_fountain(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    _basin(cv, ox, oy, PROP_PX)


def draw_decor_torch(cv: Canvas, ox: int, oy: int, rng: random.Random, phase: int = 0) -> None:
    _prop_shadow(cv, ox, oy, 13)
    cv.ellipse(ox + 32, oy + 20, 22, 19, rgba(250, 119, 54, 28))
    cv.ellipse(ox + 32, oy + 20, 16, 14, rgba(253, 161, 58, 46), blended=True)
    _facet(cv, ox, oy, ((20, 55), (24, 49), (40, 49), (44, 55), (40, 58), (24, 58)), rgba(47, 44, 53))
    cv.rect(ox + 29, oy + 29, 6, 24, rgba(66, 52, 49))
    cv.rect(ox + 30, oy + 33, 2, 18, rgba(143, 105, 67))
    cv.rect(ox + 25, oy + 48, 14, 3, rgba(118, 103, 95))
    _facet(cv, ox, oy, ((20, 25), (44, 25), (39, 34), (25, 34)), rgba(48, 44, 49))
    cv.rect(ox + 22, oy + 26, 20, 3, rgba(149, 102, 67))
    _facet(cv, ox, oy, ((23, 24), (21, 18), (27, 9), (28, 15), (34 + phase * 2, 5 + phase), (35 + phase, 12),
                         (41, 15), (43, 22), (38, 27), (27, 27)), rgba(216, 74, 38))
    _facet(cv, ox, oy, ((26, 24), (25, 20), (32 + phase * 2, 13), (32 + phase, 18), (37, 15),
                         (40, 22), (35, 26), (29, 26)), rgba(252, 150, 49))
    _facet(cv, ox, oy, ((29, 24), (32, 18), (33, 21), (36, 19), (37, 23), (34, 26)), rgba(255, 230, 148))
    cv.rect(ox + 23, oy + 8, 2, 3, rgba(242, 139, 55, 216))
    cv.rect(ox + 42, oy + 11, 2, 2, rgba(255, 176, 62, 196))


def draw_decor_bones(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    bone = rgba(211, 199, 166)
    rim = rgba(142, 131, 113)
    dark = rgba(61, 54, 56)
    _prop_shadow(cv, ox, oy, 24, 48)
    for a, b in (((13, 47), (29, 36)), ((27, 51), (46, 44)), ((44, 38), (51, 29))):
        cv.line(ox + a[0], oy + a[1], ox + b[0], oy + b[1], rim, 5)
        cv.line(ox + a[0], oy + a[1] - 1, ox + b[0], oy + b[1] - 1, bone, 3)
        for x, y in (a, b):
            cv.ellipse(ox + x, oy + y, 3, 2, bone)
    _facet(cv, ox, oy, ((15, 25), (20, 19), (30, 17), (38, 21), (41, 29), (38, 36),
                         (32, 37), (30, 42), (23, 41), (22, 36), (17, 34)), rim)
    _facet(cv, ox, oy, ((16, 25), (22, 20), (31, 19), (37, 23), (38, 29), (34, 34),
                         (28, 35), (27, 39), (24, 39), (23, 34), (18, 32)), bone)
    cv.ellipse(ox + 28, oy + 23, 6, 2, rgba(236, 222, 184))
    cv.ellipse(ox + 22, oy + 30, 3, 2, dark)
    cv.ellipse(ox + 32, oy + 29, 4, 2, dark)
    cv.rect(ox + 26, oy + 33, 3, 2, dark)


def draw_decor_crate(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    _prop_shadow(cv, ox, oy, 26)
    _facet(cv, ox, oy, ((7, 19), (18, 11), (55, 12), (59, 20), (59, 48),
                         (47, 56), (7, 54)), rgba(49, 35, 35))
    _facet(cv, ox, oy, ((8, 20), (19, 13), (53, 14), (48, 21)), rgba(170, 120, 73))
    _facet(cv, ox, oy, ((48, 22), (57, 16), (57, 47), (48, 53)), rgba(96, 61, 45))
    cv.rect(ox + 9, oy + 22, 38, 31, rgba(127, 78, 49))
    for y in (28, 35, 42, 49):
        cv.rect(ox + 10, oy + y, 37, 2, rgba(89, 53, 42))
        cv.rect(ox + rng.randrange(14, 24), oy + y + 3, 12, 1, rgba(160, 104, 61))
    for x in (10, 41):
        cv.rect(ox + x, oy + 22, 6, 31, rgba(156, 102, 58))
        cv.rect(ox + x, oy + 23, 2, 28, rgba(193, 135, 79))
    _facet(cv, ox, oy, ((13, 46), (39, 24), (45, 29), (17, 52)), rgba(70, 45, 38))
    _facet(cv, ox, oy, ((13, 45), (40, 24), (43, 28), (16, 49)), rgba(178, 119, 66))
    for x, y in ((12, 24), (42, 25), (13, 49), (43, 49)):
        cv.rect(ox + x, oy + y, 2, 2, rgba(213, 181, 128))


def draw_decor_barrel(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    _prop_shadow(cv, ox, oy, 24)
    _facet(cv, ox, oy, ((15, 15), (49, 15), (55, 27), (55, 41), (49, 52),
                         (38, 56), (25, 56), (14, 51), (9, 40), (9, 27)), rgba(48, 35, 35))
    _facet(cv, ox, oy, ((17, 16), (47, 16), (53, 28), (53, 40), (47, 51),
                         (34, 55), (18, 52), (11, 40), (11, 28)), rgba(141, 87, 48))
    for x, bend, color in ((17, -4, rgba(182, 124, 67)), (24, -3, rgba(86, 55, 41)),
                           (35, 1, rgba(93, 58, 38)), (44, 5, rgba(106, 63, 39))):
        cv.line(ox + x, oy + 17, ox + x + bend, oy + 34, color, 2)
        cv.line(ox + x + bend, oy + 34, ox + x, oy + 52, color, 2)
    for y in (22, 43):
        _facet(cv, ox, oy, ((12, y), (23, y + 3), (41, y + 3), (52, y),
                             (52, y + 5), (41, y + 9), (23, y + 9), (12, y + 5)), rgba(55, 60, 65))
        cv.rect(ox + 23, oy + y + 4, 16, 2, rgba(116, 126, 122))
        cv.rect(ox + 43, oy + y + 4, 2, 2, rgba(166, 153, 117))
    cv.ellipse(ox + 32, oy + 15, 18, 8, rgba(57, 40, 35))
    cv.ellipse(ox + 32, oy + 14, 16, 6, rgba(181, 128, 71))
    cv.ellipse(ox + 32, oy + 14, 12, 4, rgba(139, 87, 48))
    cv.rect(ox + 23, oy + 13, 18, 2, rgba(109, 67, 43))
    cv.rect(ox + 30, oy + 13, 4, 3, rgba(66, 48, 39))


def draw_decor_rubble(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    _prop_shadow(cv, ox, oy, 26, 50)
    for x, y, w, h in ((9, 28, 13, 17), (33, 21, 15, 19), (16, 22, 21, 27),
                       (42, 37, 15, 14), (6, 41, 14, 11), (25, 39, 24, 16)):
        stone = shade(rgba(109, 113, 119), rng.randrange(-13, 9))
        _facet(cv, ox + x, oy + y, ((0, h // 2), (w // 4, 1), (w * 3 // 4, 0),
                                    (w, h // 2), (w - 3, h - 2), (5, h)), rgba(55, 58, 66))
        _facet(cv, ox + x, oy + y, ((2, h // 2), (w // 4 + 1, 2), (w * 3 // 4, 1),
                                    (w - 2, h // 2), (w // 2, h * 3 // 4)), stone)
        cv.line(ox + x + w // 4 + 1, oy + y + 2, ox + x + w * 3 // 4, oy + y + 1, shade(stone, 39), 2)
    for x, y in ((6, 34), (53, 34), (11, 51), (50, 54), (21, 54)):
        cv.rect(ox + x, oy + y, 3, 2, rgba(125, 121, 119))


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
    art = Canvas(PROP_PX, PROP_PX)
    drawer(art, 0, 0, rng)
    _legacy_cell(cv, ox, oy, art)


def _tower_masonry(cv: Canvas, ox: int, oy: int, width: int, height: int, block: int, rng: random.Random) -> None:
    course = block // 2
    for y in range(0, height, course):
        offset = block // 2 if (y // course) % 2 else 0
        for x in range(-offset, width, block):
            left, right = max(x, 0), min(x + block - 2, width)
            stone = shade(rgba(92, 105, 118), rng.randrange(-10, 10))
            if x >= width * 2 // 3:
                stone = shade(stone, -22)
            cv.rect(ox + left, oy + y, right - left, course - 2, stone)
            cv.rect(ox + left, oy + y, right - left, 2, shade(stone, 16))


def draw_decor_tower(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    _prop_shadow(cv, ox, oy, 25)
    cv.ellipse(ox + 32, oy + 49, 26, 10, rgba(67, 77, 86))
    cv.ellipse(ox + 32, oy + 46, 25, 9, rgba(129, 142, 142))
    cv.rect(ox + 15, oy + 17, 34, 34, rgba(52, 62, 73))
    _tower_masonry(cv, ox + 16, oy + 20, 32, 30, 10, rng)
    cv.ellipse(ox + 32, oy + 18, 19, 8, rgba(44, 60, 76))
    cv.ellipse(ox + 32, oy + 16, 17, 6, rgba(95, 127, 137))
    for x in (14, 23, 36, 45):
        cv.rect(ox + x, oy + 10, 5, 9, rgba(151, 170, 164))
    cv.ellipse(ox + 32, oy + 40, 6, 6, rgba(39, 45, 51))
    cv.rect(ox + 26, oy + 40, 13, 13, rgba(39, 45, 51))
    cv.rect(ox + 28, oy + 42, 9, 10, rgba(88, 69, 57))
    cv.rect(ox + 22, oy + 52, 21, 3, rgba(170, 166, 145))


def _tower_battlement(cv: Canvas, x: int, y: int) -> None:
    cv.rect(x - 8, y, 16, 24, rgba(73, 91, 103))
    cv.rect(x - 8, y, 16, 6, rgba(172, 188, 179))
    cv.rect(x - 8, y + 6, 4, 18, rgba(128, 151, 151))


def draw_joined_tower(cv: Canvas, rng: random.Random) -> None:
    shadow = ((14, 189), (174, 83), (334, 133), (369, 181), (374, 213), (317, 255),
              (247, 320), (218, 358), (166, 358), (137, 320), (66, 255), (10, 214))
    _facet(cv, 0, 0, shadow, rgba(31, 38, 45, 94))
    _facet(cv, 0, 0, ((17, 184), (176, 90), (334, 132), (368, 184), (368, 210),
                      (234, 327), (150, 327), (17, 210)), rgba(55, 67, 77))
    platform = ((17, 184), (176, 90), (334, 132), (368, 184), (230, 308), (154, 308))
    _facet(cv, 0, 0, platform, rgba(137, 153, 150))
    _facet(cv, 0, 0, ((38, 184), (174, 105), (320, 144), (347, 184),
                      (226, 293), (158, 293)), rgba(106, 123, 127))
    for a, b in (((38, 184), (158, 293)), ((347, 184), (226, 293)), ((158, 293), (226, 293))):
        cv.line(*a, *b, rgba(175, 181, 159), 3)
    for x, y in ((41, 185), (72, 214), (104, 243), (132, 267), (342, 186), (310, 216), (278, 244), (251, 268)):
        cv.line(x - 8, y - 3, x + 6, y + 2, rgba(68, 86, 92), 3)
    cv.ellipse(199, 228, 115, 57, rgba(40, 55, 65, 107), blended=True)
    cv.ellipse(192, 232, 111, 55, rgba(54, 68, 77))
    cv.ellipse(192, 224, 110, 52, rgba(155, 166, 151))
    cv.ellipse(192, 223, 101, 44, rgba(83, 99, 108))
    _facet(cv, 0, 0, ((99, 94), (140, 52), (244, 52), (284, 92), (284, 217),
                      (248, 258), (134, 258), (99, 217)), rgba(41, 55, 70))
    _tower_masonry(cv, 133, 79, 117, 172, 24, rng)
    _facet(cv, 0, 0, ((102, 90), (132, 91), (132, 253), (102, 218)), rgba(113, 131, 137))
    _facet(cv, 0, 0, ((250, 87), (282, 84), (282, 218), (250, 253)), rgba(71, 87, 103))
    for y in range(102, 216, 12):
        cv.line(103, y, 133, y + 13, rgba(61, 76, 88), 2)
        cv.line(250, y + 13, 282, y, rgba(43, 56, 71), 2)
    cv.ellipse(192, 74, 64, 20, rgba(79, 100, 113))
    cv.ellipse(192, 73, 61, 17, rgba(121, 143, 145))
    for x, y in ((137, 57), (163, 47), (192, 43), (221, 47), (247, 57)):
        _tower_battlement(cv, x, y)
    cv.ellipse(192, 94, 101, 37, rgba(43, 59, 72))
    cv.ellipse(192, 91, 101, 33, rgba(131, 150, 150))
    cv.ellipse(192, 85, 89, 27, rgba(43, 66, 84))
    cv.ellipse(192, 79, 77, 22, rgba(68, 99, 117))
    cv.ellipse(192, 78, 58, 14, rgba(82, 118, 132))
    for x, y in ((103, 68), (125, 81), (155, 91), (192, 95), (229, 91), (259, 81), (281, 68)):
        _tower_battlement(cv, x, y)
    for x in (151, 192, 233):
        cv.ellipse(x, 143, 7, 8, rgba(43, 56, 68))
        cv.rect(x - 7, 143, 15, 21, rgba(43, 56, 68))
        cv.rect(x - 4, 147, 3, 14, rgba(234, 183, 100))
        cv.rect(x - 10, 163, 21, 4, rgba(143, 159, 158))
    cv.rect(181, 175, 22, 16, rgba(55, 86, 103))
    _facet(cv, 0, 0, ((181, 190), (203, 190), (192, 200)), rgba(55, 86, 103))
    cv.rect(190, 178, 4, 12, rgba(225, 184, 112))
    cv.rect(187, 182, 10, 3, rgba(225, 184, 112))
    cv.ellipse(192, 235, 29, 27, rgba(167, 173, 153))
    cv.rect(163, 234, 59, 32, rgba(167, 173, 153))
    cv.ellipse(192, 234, 23, 21, rgba(34, 47, 57))
    cv.rect(169, 234, 47, 32, rgba(34, 47, 57))
    cv.ellipse(192, 236, 18, 18, rgba(100, 74, 58))
    cv.rect(174, 235, 37, 30, rgba(100, 74, 58))
    for x in (179, 191, 203):
        cv.rect(x, 232, 2, 33, rgba(61, 51, 49))
    cv.rect(177, 249, 31, 4, rgba(147, 115, 67))
    for y, width in ((265, 58), (274, 68), (283, 78), (292, 88), (301, 98), (310, 103), (319, 109), (328, 116)):
        cv.rect(192 - width // 2, y, width, 9, rgba(70, 85, 93))
        cv.rect(192 - width // 2, y, width, 3, rgba(167, 176, 158))


def draw_gate_floor(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    cv.rect(ox, oy, PROP_PX, PROP_PX, rgba(57, 49, 57))
    for y in (1, 17, 33, 49):
        for x in (1, 33):
            slab = shade(rgba(117, 92, 91), rng.randrange(-5, 7))
            cv.rect(ox + x, oy + y, 30, 14, slab)
            cv.rect(ox + x, oy + y, 30, 2, shade(slab, 23))
            cv.rect(ox + x, oy + y + 12, 30, 2, shade(slab, -22))
    for y in (5, 56):
        cv.rect(ox, oy + y, 64, 4, rgba(73, 56, 55))
        cv.rect(ox, oy + y + 1, 64, 1, rgba(177, 132, 93))
    cv.rect(ox, oy + 25, 64, 14, rgba(97, 55, 57))
    cv.rect(ox, oy + 25, 64, 2, rgba(161, 90, 73))
    cv.rect(ox, oy + 37, 64, 2, rgba(69, 42, 49))
    _facet(cv, ox, oy, ((21, 32), (32, 27), (43, 32), (32, 37)), rgba(161, 109, 78))
    _facet(cv, ox, oy, ((27, 32), (32, 29), (37, 32), (32, 35)), rgba(85, 53, 56))


def draw_gate_post(cv: Canvas, ox: int, oy: int, rng: random.Random) -> None:
    cv.rect(ox, oy, PROP_PX, PROP_PX, rgba(45, 42, 52))
    for y in (0, 16, 32, 48):
        cv.rect(ox, oy + y, 64, 14, shade(rgba(70, 65, 76), rng.randrange(-6, 6)))
        cv.rect(ox, oy + y, 64, 2, rgba(100, 93, 104))
    _facet(cv, ox, oy, ((6, 16), (17, 6), (48, 6), (58, 16), (58, 52),
                         (48, 61), (16, 61), (6, 52)), rgba(33, 36, 47))
    cv.rect(ox + 12, oy + 17, 40, 34, rgba(59, 68, 83))
    _tower_masonry(cv, ox + 12, oy + 20, 40, 30, 20, rng)
    _facet(cv, ox, oy, ((8, 16), (18, 8), (46, 8), (56, 16), (49, 24),
                         (15, 24)), rgba(141, 155, 150))
    for y in (22, 48):
        cv.rect(ox + 9, oy + y, 46, 6, rgba(125, 88, 57))
        cv.rect(ox + 9, oy + y, 46, 2, rgba(221, 175, 106))
        cv.rect(ox + 28, oy + y + 2, 8, 2, rgba(170, 118, 74))
    _facet(cv, ox, oy, ((23, 33), (40, 33), (40, 40), (32, 46), (23, 40)), rgba(52, 66, 82))
    cv.rect(ox + 30, oy + 35, 4, 8, rgba(209, 167, 101))


PROP_DRAWERS = {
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
}

TILE_DRAWERS.update({cell: partial(draw_legacy_prop, drawer=drawer) for cell, drawer in PROP_DRAWERS.items()})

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


def _copy_prop_cell(target: Canvas, cell: tuple, art: Canvas, part: tuple) -> None:
    for y in range(PROP_PX):
        start = ((part[1] * PROP_PX + y) * art.width + part[0] * PROP_PX) * 4
        dest = ((cell[1] * PROP_PX + y) * target.width + cell[0] * PROP_PX) * 4
        target.data[dest:dest + PROP_PX * 4] = art.data[start:start + PROP_PX * 4]


def generate_landmark_props(tiles_dir: str, seed: int) -> None:
    atlas = Canvas(ATLAS_COLS * PROP_PX, 10 * PROP_PX)
    for (col, row), drawer in PROP_DRAWERS.items():
        atlas.clip = (col * PROP_PX, row * PROP_PX, (col + 1) * PROP_PX, (row + 1) * PROP_PX)
        drawer(atlas, col * PROP_PX, row * PROP_PX, random.Random(seed + row * ATLAS_COLS + col))
    basin = Canvas(2 * PROP_PX, 2 * PROP_PX)
    _basin(basin, 0, 0, basin.width)
    for y in range(2):
        for x in range(2):
            _copy_prop_cell(atlas, (x + 6, y + 4), basin, (x, y))
    tower = Canvas(6 * PROP_PX, 6 * PROP_PX)
    draw_joined_tower(tower, random.Random(seed))
    for y, inset in enumerate((2, 1, 0, 0, 1, 2)):
        for x in range(inset, 6 - inset):
            _copy_prop_cell(atlas, (x, y + 4), tower, (x, y))
    write_png(os.path.join(tiles_dir, "landmark_props.png"), atlas.width, atlas.height, atlas.data)


def generate_prop_animation(tiles_dir: str, seed: int) -> None:
    atlas = Canvas(6 * PROP_PX, 3 * PROP_PX)
    for phase in range(3):
        basin = Canvas(2 * PROP_PX, 2 * PROP_PX)
        _basin(basin, 0, 0, basin.width, phase)
        for y in range(2):
            for x in range(2):
                _copy_prop_cell(atlas, (phase * 2 + x, y), basin, (x, y))
        torch = Canvas(PROP_PX, PROP_PX)
        draw_decor_torch(torch, 0, 0, random.Random(seed), phase)
        _copy_prop_cell(atlas, (phase, 2), torch, (0, 0))
        small_basin = Canvas(PROP_PX, PROP_PX)
        _basin(small_basin, 0, 0, PROP_PX, phase)
        _copy_prop_cell(atlas, (phase + 3, 2), small_basin, (0, 0))
    write_png(os.path.join(tiles_dir, "prop_animation.png"), atlas.width, atlas.height, atlas.data)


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
    parser.add_argument("--landmark-props-dir", help="Also write the native landmark and prop atlas.")
    parser.add_argument("--floor1-base", help="Preserve the dungeon cells from this Floor 1 PNG.")
    args = parser.parse_args()
    generate(args.out, args.seed, args.floor1_base)
    if args.meadow_dir:
        generate_meadow(args.meadow_dir, args.seed)
    if args.stonework_dir:
        generate_stonework(args.stonework_dir, args.seed)
    if args.architecture_dir:
        generate_architecture(args.architecture_dir, args.seed)
    if args.landmark_props_dir:
        generate_landmark_props(args.landmark_props_dir, args.seed)
        generate_prop_animation(args.landmark_props_dir, args.seed)
    if args.routes_dir:
        generate_routes(args.routes_dir, args.seed)


if __name__ == "__main__":
    main()
