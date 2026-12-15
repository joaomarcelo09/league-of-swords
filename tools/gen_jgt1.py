from pathlib import Path
import random
import struct
import zlib


ROOT = Path(__file__).resolve().parents[1]
ACTORS = ROOT / "assets/characters/player_design/jgt1"
TILES = ROOT / "assets/tiles"
FACINGS = ("south", "north", "east", "west")
COUNTS = (("idle", 5), ("walk", 8), ("attack", 6), ("recovery", 3))
INK = "#171c27"
DARK = "#22252d"
CLOTH = "#32363a"
FOLD = "#43484a"
HAIR = "#1d1c25"
HAIR_MID = "#24232f"
HAIR_LIGHT = "#35323c"
SKIN_DARK = "#a76252"
SKIN = "#d69371"
SKIN_LIGHT = "#f2bb8c"
GRASS = "#5d934f"
GRASS_SHADE = "#4e8046"
GRASS_LIGHT = "#79a55a"


class Canvas:
    def __init__(self, width, height):
        self.width = width
        self.height = height
        self.pixels = bytearray(width * height * 4)

    def rect(self, x, y, width, height, color):
        pixel = bytes.fromhex(color[1:])
        if len(pixel) == 3:
            pixel += b"\xff"
        if not 0 <= x <= x + width <= self.width or not 0 <= y <= y + height <= self.height:
            raise ValueError((x, y, width, height))
        for row in range(y, y + height):
            start = (row * self.width + x) * 4
            self.pixels[start:start + width * 4] = pixel * width

    def poly(self, color, *points):
        edges = list(zip(points, points[1:] + points[:1]))
        for y in range(min(y for _, y in points), max(y for _, y in points)):
            scan = y + 0.5
            crossings = sorted(
                x1 + (scan - y1) * (x2 - x1) / (y2 - y1)
                for (x1, y1), (x2, y2) in edges if min(y1, y2) <= scan < max(y1, y2)
            )
            for left, right in zip(crossings[::2], crossings[1::2]):
                start = int(left + 0.5)
                stop = int(right + 0.5)
                self.rect(start, y, stop - start, 1, color)

    def paste(self, source, x, y):
        size = source.width * 4
        for row in range(source.height):
            start = ((y + row) * self.width + x) * 4
            self.pixels[start:start + size] = source.pixels[row * size:(row + 1) * size]

    def write(self, path):
        def chunk(kind, data):
            return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

        pitch = self.width * 4
        rows = b"".join(b"\0" + self.pixels[y:y + pitch] for y in range(0, len(self.pixels), pitch))
        path.write_bytes(
            b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", self.width, self.height, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(rows, 9))
            + chunk(b"IEND", b"")
        )


def head(body, direction, center, top):
    def p(color, *points):
        body.poly(color, *((center + x, top + y) for x, y in points))

    p("#14151c", (-18, 8), (-10, 5), (-12, 2), (-5, 3), (-2, 0), (2, 0),
      (5, 3), (12, 0), (11, 5), (20, 3), (16, 9), (21, 10), (17, 14),
      (19, 17), (15, 22), (12, 23), (8, 30), (-8, 30), (-14, 26),
      (-16, 21), (-20, 18), (-16, 13), (-20, 13))
    if direction == "north":
        p(HAIR, (-16, 11), (-7, 6), (-1, 2), (4, 5), (10, 3), (9, 7),
          (17, 6), (14, 11), (17, 15), (13, 22), (8, 24), (6, 27), (0, 24),
          (-6, 27), (-12, 22), (-10, 20), (-16, 20), (-13, 16), (-17, 16))
        p(HAIR_MID, (-14, 11), (-6, 7), (-1, 4), (7, 7), (1, 9), (-4, 14),
          (-3, 10), (-10, 14))
        p(HAIR_MID, (2, 14), (9, 10), (15, 10), (10, 14), (11, 17), (4, 20), (6, 16))
        p(HAIR_LIGHT, (-10, 10), (-3, 6), (2, 6), (-3, 8), (-5, 10))
        p(SKIN_DARK, (-5, 27), (5, 27), (5, 30), (-5, 30))
        return
    if direction == "south":
        p(SKIN_DARK, (-14, 16), (13, 13), (16, 19), (12, 22), (10, 27),
          (5, 29), (-7, 28), (-12, 24))
        p(SKIN, (-11, 17), (-4, 12), (10, 13), (11, 24), (6, 27), (-5, 26), (-10, 22))
        p(SKIN_LIGHT, (-8, 17), (-5, 14), (5, 14), (4, 18), (0, 23), (-7, 22))
        p(INK, (-10, 18), (-4, 17), (-3, 19), (-7, 19), (-7, 21), (-9, 21))
        p(INK, (3, 17), (10, 18), (9, 21), (7, 21), (7, 19), (4, 19))
        p("#854c48", (-2, 24), (5, 23), (4, 25), (-1, 25))
        p(HAIR, (-16, 12), (-8, 7), (-1, 2), (4, 5), (10, 3), (9, 7),
          (17, 6), (14, 11), (18, 11), (13, 17), (10, 13), (3, 17), (5, 11),
          (-3, 17), (-2, 12), (-9, 16), (-14, 20), (-13, 15), (-17, 16))
    else:
        side = 1 if direction == "east" else -1

        def profile(color, *points):
            p(color, *((side * x, y) for x, y in points))

        profile(SKIN_DARK, (-8, 14), (10, 11), (14, 17), (18, 21), (14, 23),
                (13, 27), (6, 29), (-4, 26), (-9, 20))
        profile(SKIN, (-4, 17), (10, 13), (12, 18), (15, 21), (12, 22), (11, 25),
                (6, 27), (0, 24), (-5, 21))
        profile(SKIN_LIGHT, (7, 16), (10, 15), (12, 19), (14, 21), (10, 21))
        profile(INK, (5, 17), (12, 17), (11, 19), (8, 19), (8, 21), (6, 20))
        profile("#854c48", (9, 23), (14, 23), (13, 25), (10, 25))
        profile(HAIR, (-16, 10), (-8, 7), (-2, 3), (4, 4), (11, 3), (10, 7),
                (17, 6), (14, 11), (8, 15), (8, 12), (1, 17), (0, 14), (-4, 20),
                (-7, 17), (-10, 23), (-12, 19), (-16, 20), (-14, 15), (-17, 16))
    p(HAIR_MID, (-14, 11), (-7, 7), (-2, 5), (7, 6), (11, 8), (4, 8),
      (-3, 12), (-2, 9), (-9, 14), (-8, 11))
    p(HAIR_LIGHT, (-11, 10), (-4, 7), (3, 7), (-3, 9), (-6, 10))
    p(HAIR_MID, (4, 11), (9, 9), (15, 9), (11, 12), (7, 13))


def boot(body, x, y, lift, toe, color):
    body.poly(INK, (x - 7, y), (x + 6, y), (x + 7 + toe, 107 - lift),
              (x + 9 + toe, 114 - lift), (x + 7 + toe, 120 - lift),
              (x - 8 + toe, 120 - lift), (x - 10 + toe, 116 - lift),
              (x - 7 + toe, 104 - lift))
    body.poly(color, (x - 5, y + 1), (x + 5, y + 1), (x + 4 + toe, 108 - lift),
              (x - 6 + toe, 109 - lift))
    body.poly(DARK, (x - 6 + toe, 111 - lift), (x + 4 + toe, 110 - lift),
              (x + 7 + toe, 115 - lift), (x + 5 + toe, 117 - lift),
              (x - 7 + toe, 117 - lift))
    body.rect(x - 5 + toe, 113 - lift, 8, 2, FOLD)


def tucked_arm(body, shoulder, hand, side, behind):
    x, y = shoulder
    hx, hy = hand
    body.poly(INK, (x - side * 5, y - 4), (x + side * 7, y - 4), (hx + side * 7, hy - 4),
              (hx - side * 4, hy - 5), (hx - side * 6, hy + 1),
              (x - side * 4, y + 9), (x + side * 3, y + 14),
              (x + side * 10, y + 10), (x + side * 11, y + 3))
    body.poly(DARK if behind else CLOTH, (x - side * 4, y - 2), (x + side * 4, y - 2),
              (x + side * 9, y + 5), (x + side * 7, y + 10),
              (x + side * 2, y + 11), (x - side * 3, y + 7))
    body.poly(SKIN_DARK, (hx - side * 3, hy - 3), (hx + side * 4, hy - 2),
              (x + side * 9, y + 3), (x + side * 7, y + 8), (x + side * 4, y + 9),
              (hx - side * 3, hy + 3))
    body.poly(SKIN, (hx - side * 2, hy - 1), (hx + side * 3, hy - 1),
              (x + side * 7, y + 4), (x + side * 5, y + 6), (hx - side * 1, hy + 3))


def arm(body, shoulder, hand, side, behind, free_hand):
    x, y = shoulder
    hx, hy = hand
    dx, dy = hx - x, hy - y
    length = (dx * dx + dy * dy) ** 0.5
    if length < 12:
        tucked_arm(body, shoulder, hand, side, behind)
        return
    ux, uy = dx / length, dy / length
    cuff = min(11, round(length * 0.54))

    def p(color, *points):
        body.poly(color, *((round(x + along * ux - across * uy), round(y + along * uy + across * ux))
                           for along, across in points))

    p(INK, (-4, -3), (-1, -7), (cuff, -7), (cuff + 4, -5), (length - 4, -4),
      (length, -5), (length + 5, -3), (length + 5, 2), (length + 2, 5),
      (length - 2, 5), (length - 5, 3), (cuff + 2, 5), (cuff, 6), (-2, 6))
    p(SKIN_DARK, (cuff - 1, -5), (cuff + 4, -4), (length - 3, -3), (length, -4),
      (length + 3, -2), (length + 3, 2), (length + 1, 3), (length - 5, 2),
      (cuff + 2, 4), (cuff - 1, 4))
    p(SKIN, (cuff + 1, -4), (cuff + 4, -3), (length - 2, -2), (length - 3, 1),
      (cuff + 2, 1))
    if free_hand:
        p(SKIN, (length - 2, -3), (length + 2, -2), (length + 3, 0),
          (length + 1, 2), (length - 2, 1))
        p(SKIN_LIGHT, (length - 1, -3), (length + 2, -2), (length + 1, -1), (length - 1, -1))
    p(DARK if behind else CLOTH, (-3, -3), (0, -6), (cuff - 1, -5),
      (cuff, 4), (cuff - 3, 5), (-2, 4))
    if not behind:
        p(FOLD, (0, -5), (cuff - 3, -5), (cuff - 3, -3), (1, -2))


def blade(layer, hand, tip):
    x, y = hand
    tx, ty = tip
    dx, dy = tx - x, ty - y
    length = (dx * dx + dy * dy) ** 0.5
    ux, uy = dx / length, dy / length

    def p(color, *points):
        layer.poly(color, *((round(x + along * ux - across * uy), round(y + along * uy + across * ux))
                            for along, across in points))

    p(INK, (-11, -3), (-6, -4), (1, -3), (2, -9), (6, -9), (8, -6),
      (length - 6, -6), (length, -2), (length, 2), (length - 5, 6),
      (8, 6), (6, 9), (2, 9), (1, 3), (-8, 3), (-11, 2))
    p("#5c6574", (8, -4), (length - 6, -4), (length - 2, -1), (8, 0))
    p("#353c4d", (8, 0), (length - 2, -1), (length - 6, 4), (8, 4))
    p("#8d96a3", (14, -5), (length - 7, -5), (length - 5, -4), (18, -4))
    p("#a08865", (3, -7), (5, -7), (5, 7), (3, 7))
    p("#725c50", (-8, -2), (0, -2), (0, 2), (-8, 2))


def tee(body, x, y, direction):
    profile = direction in ("east", "west")
    width = 10 if profile else 12
    body.poly(INK, (x - 8, y), (x + 8, y), (x + width + 2, y + 5),
              (x + width, y + 19), (x + width + 1, y + 29), (x + width - 1, y + 33),
              (x + 5, y + 34), (x - width + 1, y + 33), (x - width - 1, y + 30),
              (x - width, y + 16), (x - width - 2, y + 5))
    body.poly(CLOTH, (x - 8, y + 2), (x + 7, y + 2), (x + width, y + 6),
              (x + width - 2, y + 19), (x + width - 1, y + 31), (x + 5, y + 32),
              (x - width + 1, y + 31), (x - width + 2, y + 18), (x - width, y + 6))
    body.poly(DARK, (x + width - 4, y + 9), (x + width, y + 7), (x + width - 2, y + 20),
              (x + width - 1, y + 30), (x + width - 5, y + 31),
              (x + width - 6, y + 27), (x + width - 5, y + 20))
    body.poly(FOLD, (x - width + 1, y + 8), (x - 5, y + 7), (x - 4, y + 10),
              (x - 8, y + 11), (x - width + 1, y + 13))
    body.poly(FOLD, (x - width + 2, y + 24), (x - 6, y + 26), (x - 2, y + 27),
              (x - 4, y + 29), (x - width + 2, y + 27))
    body.poly(DARK, (x - width + 1, y + 30), (x - 4, y + 31), (x + 3, y + 30),
              (x + width - 2, y + 30), (x + width - 1, y + 31), (x + 5, y + 32),
              (x - width + 1, y + 31))
    neck = x + {"south": 0, "north": 0, "east": 3, "west": -3}[direction]
    body.poly(INK, (neck - 7, y + 1), (neck + 7, y + 1), (neck + 6, y + 5),
              (neck + 3, y + 7), (neck - 3, y + 7), (neck - 6, y + 5))
    body.poly(SKIN_DARK, (neck - 5, y), (neck + 5, y), (neck + 4, y + 4),
              (neck + 2, y + 5), (neck - 2, y + 5), (neck - 4, y + 4))


def pants(body, x, y):
    body.poly(INK, (x - 12, y), (x + 12, y), (x + 13, y + 8),
              (x + 8, y + 14), (x + 3, y + 12), (x, y + 9), (x - 4, y + 13), (x - 10, y + 12), (x - 13, y + 8))
    body.poly(DARK, (x - 10, y + 1), (x + 10, y + 1), (x + 11, y + 8),
              (x + 7, y + 11), (x + 2, y + 9), (x, y + 7), (x - 5, y + 10), (x - 10, y + 9))


def gripping_hand(grip, hand, far_hand):
    hand_x, hand_y = hand
    grip.poly(INK, (hand_x - 5, hand_y - 4), (hand_x + 4, hand_y - 4),
              (hand_x + 6, hand_y), (hand_x + 3, hand_y + 5), (hand_x - 4, hand_y + 4))
    grip.rect(hand_x - 3, hand_y - 2, 7, 5, SKIN_DARK)
    grip.rect(hand_x - 3, hand_y - 2, 5, 2, SKIN if far_hand else SKIN_LIGHT)


def hero_shadow():
    shadow = Canvas(128, 128)
    shadow.poly("#18232955", (35, 119), (44, 114), (83, 114), (94, 119),
                (87, 125), (44, 125))
    shadow.poly("#18232943", (44, 119), (52, 116), (77, 116), (85, 119),
                (76, 123), (52, 123))
    return shadow


def hero(direction, action, frame):
    far, body, near, grip = [Canvas(128, 128) for _ in range(4)]
    side = -1 if direction == "west" else 1
    profile = direction in ("east", "west")
    right = -1 if direction in ("south", "west") else 1
    stride = (0, 4, 8, 4, 0, -4, -8, -4)[frame] if action == "walk" else 0
    breathe = 1 if action == "idle" and frame in (2, 3) else 0
    thrust = {
        "attack": (-3, -5, 6, 5, 3, 1),
        "recovery": (1, 0, 0),
    }.get(action, (0,) * 8)[frame]
    cx = 64 + (thrust * side if profile else 0)
    top = 32 + (1 if abs(stride) == 8 else 0)
    toe = side * 4 if profile else 0
    foot_spacing = 7 if profile else 9
    boot(body, 64 - foot_spacing + stride, 92, max(0, stride // 2), toe, DARK)
    boot(body, 64 + foot_spacing - stride, 92, max(0, -stride // 2), toe, "#2c3039")
    pants(body, cx, 88)
    hand_x = cx + right * (15 if profile else 19)
    hand_y = 87 + stride // 2 + breathe
    tilt = right * 8
    if action == "attack":
        hand_x += right * (-5, -7, 10, 13, 8, 2)[frame]
        hand_y += (-17, -24, -7, 0, 4, 1)[frame]
        tilt = right * (-18, -29, 17, 25, 22, 13)[frame]
    elif action == "recovery":
        hand_x += right * (5, 2, 0)[frame]
        hand_y += (6, 3, 0)[frame]
        tilt = right * (16, 12, 8)[frame]
    hand = (hand_x, hand_y)
    tip_x = max(7, min(120, hand_x + tilt))
    tip_y = hand_y - 59
    if action == "attack" and frame in (2, 3, 4):
        tip_y = hand_y + {"north": -40, "south": 20, "east": -19, "west": -19}[direction]
    far_hand = direction in ("north", "west")
    free_x = cx - right * (17 if profile else 19)
    free_y = 87 - stride // 2 + breathe
    if action == "attack":
        free_y -= (3, 5, 2, 0, 0, 0)[frame]
    free_shoulder = (cx - right * (9 if profile else 11), 66 + breathe)
    sword_shoulder = (cx + right * (9 if profile else 11), 65 + breathe)
    if far_hand:
        arm(body, sword_shoulder, hand, right, True, False)
        blade(far, hand, (tip_x, tip_y))
    else:
        arm(body, free_shoulder, (free_x, free_y), -right, True, True)
    foreground = Canvas(128, 128) if far_hand else body
    tee(foreground, cx, 61 + breathe, direction)
    if far_hand:
        arm(foreground, free_shoulder, (free_x, free_y), -right, False, True)
    else:
        arm(body, sword_shoulder, hand, right, False, False)
        blade(near, hand, (tip_x, tip_y))
    gripping_hand(grip, hand, far_hand)
    head(foreground, direction, cx + (side * 2 if profile else 0), top)
    if far_hand:
        for start in range(0, len(foreground.pixels), 4):
            if foreground.pixels[start + 3]:
                body.pixels[start:start + 4] = foreground.pixels[start:start + 4]
                grip.pixels[start:start + 4] = b"\0" * 4
    return far, body, near, grip


def stalker(direction):
    frame = Canvas(128, 128)
    side = -1 if direction == "west" else 1
    profile = direction in ("east", "west")
    x = 64 + (5 * side if profile else 0)
    frame.poly("#231d2a", (35, 87), (29, 77), (35, 60), (44, 53), (48, 43),
               (47, 32), (57, 39), (66, 33), (77, 39), (86, 33), (83, 50),
               (91, 59), (103, 76), (99, 91), (93, 88), (90, 94), (84, 88),
               (83, 107), (94, 115), (91, 120), (71, 120), (64, 99),
               (56, 118), (38, 120), (33, 116), (44, 104), (46, 87),
               (38, 92), (37, 85))
    frame.poly("#5b535d", (39, 63), (51, 51), (76, 49), (87, 58), (97, 75),
               (94, 85), (85, 78), (78, 105), (85, 115), (74, 115), (67, 94),
               (60, 90), (53, 114), (42, 115), (48, 103), (51, 76), (38, 83), (34, 76))
    frame.poly("#968487", (37, 69), (44, 61), (51, 58), (50, 65), (40, 72), (37, 80))
    frame.poly("#7d6c74", (53, 58), (65, 51), (79, 54), (84, 62),
               (78, 66), (74, 77), (61, 83), (56, 78), (62, 71))
    frame.poly("#3c323e", (51, 75), (60, 79), (69, 75), (65, 81), (60, 84), (55, 99))
    frame.poly("#3c323e", (71, 85), (80, 74), (77, 92), (75, 103))
    frame.poly("#302735", (x - 15, 47), (x - 10, 40), (x + 5, 39), (x + 13, 46),
               (x + 15, 54), (x + 7, 64), (x - 4, 65), (x - 11, 58))
    frame.poly("#9b898d", (x - 11, 47), (x - 4, 41), (x + 6, 43), (x + 11, 49),
               (x + 3, 47), (x - 4, 52))
    if direction != "north":
        eye = x - 7 if direction == "south" else x + side * 6 - 2
        frame.rect(eye, 51, 5, 2, "#f9a35f")
        if direction == "south":
            frame.rect(x + 4, 51, 5, 2, "#f9a35f")
        frame.poly("#69525c", (x - 6, 57), (x + 9, 55), (x + 7, 60), (x, 62))
    else:
        frame.poly("#6a5b67", (x - 10, 51), (x + 7, 46), (x + 10, 51),
                   (x + 3, 60), (x - 3, 61))
    frame.rect(37, 82, 3, 5, "#b19a92")
    frame.rect(93, 81, 3, 5, "#b19a92")
    return frame


def meadow(variant):
    rng = random.Random(224 + variant)
    cell = Canvas(64, 64)
    cell.rect(0, 0, 64, 64, GRASS)
    for _ in range(15):
        x, y = rng.randrange(1, 51), rng.randrange(1, 57)
        width, height = rng.randrange(4, 13), rng.randrange(3, 8)
        color = rng.choice(("#639951", "#679950", "#568a49"))
        cell.poly(color, (x, y + height // 2), (x + width // 3, y + 1),
                  (x + width - 3, y), (x + width, y + 2), (x + width - 3, y + height - 1),
                  (x + 2, y + height))
    for _ in range(rng.randrange(6, 11)):
        x, y = rng.randrange(6, 58), rng.randrange(10, 62)
        lean = rng.choice((-1, 1))
        tall = rng.randrange(3, 8)
        cell.poly(GRASS_SHADE, (x - 5, y - 1), (x - 2, y - 3), (x + 2, y - 3),
                  (x + 5, y - 1), (x + 3, y + 1), (x - 2, y + 2))
        cell.poly(GRASS_LIGHT, (x + lean * 4, y - tall), (x + lean * 3, y - tall + 3),
                  (x, y), (x - lean * 2, y), (x - lean, y - 3), (x + lean, y - tall + 2))
        cell.poly("#6b9a51", (x - lean * 4, y - 4), (x - lean * 2, y - 4),
                  (x, y - 1), (x - lean * 2, y), (x - lean * 3, y - 2))
        if tall >= 6:
            cell.rect(x + lean * 2, y - tall + 1, 2, 2, "#91b363")
    if variant in (3, 4):
        placements = ((12, 41), (18, 34), (48, 15), (52, 20))
        if variant == 4:
            placements = ((14, 14), (35, 40), (42, 43))
        for index, (x, y) in enumerate(placements):
            petals, center = ("#f4d36b", "#d39444")
            if (variant + index) % 3 == 1:
                petals, center = ("#efa8b5", "#b86d83")
            cell.rect(x, y + 1, 2, 5 + index % 2, GRASS_SHADE)
            cell.poly(petals, (x - 3, y), (x - 1, y - 1), (x, y - 3), (x + 2, y - 2),
                      (x + 3, y), (x + 2, y + 2), (x - 1, y + 3), (x - 3, y + 2))
            cell.rect(x, y, 2, 2, center)
    return cell


def path_edge(cell, edge, run, depth, thickness, color):
    if edge == 0:
        cell.rect(run, depth, 2, thickness, color)
    elif edge == 1:
        cell.rect(64 - depth - thickness, run, thickness, 2, color)
    elif edge == 2:
        cell.rect(run, 64 - depth - thickness, 2, thickness, color)
    else:
        cell.rect(depth, run, thickness, 2, color)


def path(variant, mask):
    rng = random.Random(438 + variant)
    cell = Canvas(64, 64)
    cell.rect(0, 0, 64, 64, "#ae8d6b")
    for _ in range(35):
        x, y = rng.randrange(1, 59), rng.randrange(1, 61)
        cell.rect(x, y, rng.randrange(2, 6), 2, rng.choice(("#b69673", "#a18163", "#bea081", "#9b7c62")))
    edge_shape = (4, 4, 5, 7, 7, 6, 5, 4, 3, 3, 4, 5, 5, 4, 4, 3)
    for edge in range(4):
        if not mask & (1 << edge):
            continue
        for index in range(32):
            run = index * 2
            inset = edge_shape[(index + edge * 5 + variant * 7) % len(edge_shape)]
            path_edge(cell, edge, run, 0, inset - 1, GRASS)
            fringe = GRASS_SHADE if index % 4 == 0 else "#668951"
            path_edge(cell, edge, run, inset - 1, 2, fringe)
            if index % 3:
                path_edge(cell, edge, run, inset + 1, 2, "#988258")
    return cell


def main():
    columns = sum(count for _, count in COUNTS)
    sheets = [Canvas(columns * 128, 4 * 128) for _ in range(4)]
    enemies = Canvas(4 * 128, 128)
    for row, direction in enumerate(FACINGS):
        enemies.paste(stalker(direction), row * 128, 0)
        column = 0
        for action, count in COUNTS:
            for frame in range(count):
                for sheet, layer in zip(sheets, hero(direction, action, frame)):
                    sheet.paste(layer, column * 128, row * 128)
                column += 1
    for name, sheet in zip(("far_sword", "body", "near_sword", "grip"), sheets):
        sheet.write(ACTORS / (name + ".png"))
    enemies.write(ACTORS / "ash_stalker.png")
    shadow = hero_shadow()
    shadow.write(ACTORS / "shadow.png")
    terrain = Canvas(16 * 64, 3 * 64)
    for variant in range(5):
        terrain.paste(meadow(variant), variant * 64, 0)
    for variant in range(2):
        for mask in range(16):
            terrain.paste(path(variant, mask), mask * 64, (variant + 1) * 64)
    terrain.write(TILES / "jgt1_meadow.png")


if __name__ == "__main__":
    main()
