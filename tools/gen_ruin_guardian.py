#!/usr/bin/env python3
import json
import math
import os
import random
import sys

sys.dont_write_bytecode = True
from gen_enemy_sprites import PixelCanvas
from gen_placeholder_sprites import write_png

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZE = 192
DARK = (29, 37, 40, 255)
DEEP = (44, 55, 56, 255)
STONE = (77, 91, 89, 255)
MID = (97, 111, 104, 255)
LIGHT = (127, 137, 123, 255)
RIM = (153, 158, 137, 255)
CRACK = (48, 63, 61, 255)
RUNE = (36, 179, 184, 255)
RUNE_DARK = (31, 89, 91, 255)


class Frame(PixelCanvas):
    def set_pixel(self, x, y, r, g, b, a=255):
        if not (1 <= x < SIZE - 1 and 1 <= y < SIZE - 1):
            raise ValueError('frame edge touched: %s, %s' % (x, y))
        super().set_pixel(x, y, r, g, b, a)


def transform(points, dx, dy, angle):
    cosine, sine = math.cos(angle), math.sin(angle)
    return [(round(96 + (x + dx - 96) * cosine - (y + dy - 150) * sine),
             round(150 + (x + dx - 96) * sine + (y + dy - 150) * cosine)) for x, y in points]


def polygon(canvas, points, color, dx=0, dy=0, angle=0):
    canvas.fill_poly(transform(points, dx, dy, angle), *color)


def line(canvas, points, color, dx=0, dy=0, angle=0, width=1):
    pts = transform(points, dx, dy, angle)
    for start, end in zip(pts, pts[1:]):
        canvas.draw_line(*start, *end, *color, thickness=width)


def slab(canvas, x, y, w, h, dx, dy, angle, seed):
    outer = [(x+5,y), (x+w-7,y-2), (x+w,y+6), (x+w-2,y+h-7),
             (x+w-9,y+h), (x+4,y+h-2), (x-2,y+h-9), (x,y+8)]
    face = [(x+6,y+4), (x+w-8,y+3), (x+w-4,y+8), (x+w-6,y+h-8),
            (x+w-11,y+h-5), (x+5,y+h-6), (x+2,y+h-10), (x+3,y+9)]
    polygon(canvas, outer, DARK, dx, dy, angle)
    polygon(canvas, face, STONE, dx, dy, angle)
    polygon(canvas, [(x+6,y+4), (x+w-8,y+3), (x+w-5,y+7), (x+8,y+9),
                     (x+4,y+h-11), (x+2,y+h-10), (x+3,y+9)], LIGHT, dx, dy, angle)
    polygon(canvas, [(x+w-4,y+8), (x+w-6,y+h-8), (x+w-11,y+h-5),
                     (x+6,y+h-6), (x+8,y+h-10), (x+w-11,y+h-13)], DEEP, dx, dy, angle)
    if h >= 28:
        line(canvas, [(x+8,y+10), (x+14,y+15), (x+12,y+19), (x+17,y+23)], CRACK, dx, dy, angle)
        line(canvas, [(x+w-10,y+11), (x+w-15,y+14), (x+w-13,y+18)], CRACK, dx, dy, angle)
    rng = random.Random(seed)
    for _ in range(max(6, w*h//90)):
        px = rng.randint(x+7, x+w-8)
        py = rng.randint(y+min(10, h//3), y+h-min(10, h//3))
        p = transform([(px, py)], dx, dy, angle)[0]
        if 1 <= p[0] < 191 and 1 <= p[1] < 191:
            i = (p[1] * SIZE + p[0]) * 4
            if tuple(canvas.data[i:i+4]) == STONE:
                canvas.set_pixel(*p, *(MID if rng.randrange(2) else DEEP))


def rune(canvas, x, y, dx, dy, angle, side=False):
    polygon(canvas, [(x,y-14), (x+12,y-9), (x+15,y), (x+10,y+12),
                     (x,y+16), (x-10,y+12), (x-15,y), (x-12,y-9)], DARK, dx, dy, angle)
    line(canvas, [(x,y-11),(x+10,y-6),(x+11,y+2),(x+7,y+10),(x,y+13),
                  (x-7,y+10),(x-11,y+2),(x-10,y-6),(x,y-11)], RUNE_DARK, dx, dy, angle, 2)
    polygon(canvas, [(x,y-8),(x+6,y-2),(x+5,y+5),(x,y+10),(x-5,y+5),(x-6,y-2)], RUNE, dx, dy, angle)
    line(canvas, [(x,y-6),(x,y+7)], (104,222,211,255), dx, dy, angle)
    for sx in (-1, 1):
        line(canvas, [(x+sx*18,y-9),(x+sx*21,y-5),(x+sx*18,y-1)], RUNE, dx, dy, angle, 2)
        line(canvas, [(x+sx*17,y+5),(x+sx*20,y+9)], RUNE, dx, dy, angle, 2)


def back_runes(canvas, dx, dy):
    polygon(canvas, [(73,91),(96,84),(119,91),(115,130),(96,139),(77,130)], DEEP, dx, dy)
    polygon(canvas, [(78,96),(96,91),(114,96),(110,124),(96,130),(82,124)], STONE, dx, dy)
    line(canvas, [(80,98),(96,94),(112,98)], LIGHT, dx, dy, width=2)
    for y in (102, 111, 120):
        line(canvas, [(84,y),(89,y-3),(94,y),(99,y-3),(105,y),(109,y-3)], RUNE, dx, dy, width=2)
    line(canvas, [(80,128),(96,134),(112,128)], RIM, dx, dy)


def draw_collapse(canvas, direction, frame):
    spread = frame - 3
    slab(canvas, 44-spread*3, 148, 37, 26, 0, 0, 0, 112)
    slab(canvas, 111+spread*2, 150, 34, 24, 0, 0, 0, 113)
    slab(canvas, 52-spread*2, 163, 32, 13, 0, 0, 0, 114)
    slab(canvas, 113+spread*2, 163, 29, 13, 0, 0, 0, 115)
    slab(canvas, 68, 105+spread*14, 57, 55-spread*10, 0, 0, 0, 116)
    slab(canvas, 120+spread*2, 120+spread*6, 26, 27, 0, 0, 0, 117)
    if direction == 'up':
        slab(canvas, 74, 99+spread*14, 42, 18, 0, 0, 0, 118)
        for y in (123, 130, 137):
            line(canvas, [(79,y),(84,y-3),(89,y),(94,y-3),(99,y),(104,y-3)], RUNE, 0, spread*10, width=2)
    else:
        rune(canvas, 96, 131+spread*9, 0, 0, 0)
        if direction in ('left', 'right'):
            slab(canvas, 137+spread*2, 139+spread*4, 25, 19, 0, 0, 0, 119)
    line(canvas, [(52,157),(59,154),(65,157)], RUNE, 0, 0, width=2)
    line(canvas, [(124,159),(130,155),(136,158)], RUNE, 0, 0, width=2)


def mirror_frame(canvas):
    for y in range(SIZE):
        start = y * SIZE * 4
        row = canvas.data[start:start + SIZE * 4]
        for x in range(SIZE):
            src = (SIZE - x - 1) * 4
            canvas.data[start + x * 4:start + x * 4 + 4] = row[src:src + 4]


def draw_leg(canvas, x, shift, lift, seed):
    slab(canvas, x, 137, 26, 34, shift, lift, 0, seed)
    slab(canvas, x-3, 160, 31, 16, shift, lift, 0, seed+10)


def draw_arm(canvas, x, dx, dy, seed):
    slab(canvas, x, 68, 31, 36, dx, dy, 0, seed)
    slab(canvas, x+2, 101, 29, 34, dx, dy, 0, seed+10)
    slab(canvas, x-2, 127, 34, 28, dx, dy, 0, seed+20)
    line(canvas, [(x+6,81),(x+12,75),(x+21,77)], RIM, dx, dy)
    line(canvas, [(x+7,116),(x+13,120),(x+21,115)], RUNE, dx, dy, width=2)


def draw_frame(anim, direction, frame):
    c = Frame(SIZE, SIZE)
    c.fill_ellipse(96, 176, 49, 7, 24, 30, 29, 92)
    if anim == 'death' and frame >= 3:
        draw_collapse(c, direction, frame)
        if direction == 'left':
            mirror_frame(c)
        return c
    profile = direction in ('left', 'right')
    stride = 0
    bob = 0
    lean = 0
    if anim == 'walk':
        stride = [0, 8, 15, 10, 0, -8, -15, -10, -4][frame]
        bob = [0, -1, -3, -2, 0, -1, -3, -2, 0][frame]
    elif anim == 'idle':
        bob = -frame
    elif anim == 'slash':
        lean = [0, -2, -4, 5, 9, 2][frame]
    elif anim == 'hurt':
        lean = [0, -3, -6, -4, -2, 0][frame]
    elif anim == 'death':
        bob = [0, 4, 12][frame]
        lean = [0, -3, 4][frame]
    if profile:
        draw_leg(c, 70, lean - stride, -max(0, -stride)//2, 19)
        draw_arm(c, 47, lean - stride//3, bob, 69)
        draw_leg(c, 93, lean + stride, -max(0, stride)//2, 21)
        slab(c, 70, 79, 57, 70, lean, bob, 0, 50)
        polygon(c, [(75,90),(105,85),(123,94),(119,125),(97,139),(77,129)], DEEP, lean, bob)
        polygon(c, [(78,96),(100,91),(115,97),(112,121),(97,130),(81,122)], MID, lean, bob)
        line(c, [(77,94),(100,89),(116,95)], RIM, lean, bob, width=2)
        slab(c, 77, 43, 39, 43, lean, bob, 0, 60)
        polygon(c, [(98,56),(116,58),(121,63),(115,70),(99,68)], DARK, lean, bob)
        line(c, [(106,62),(116,63)], (100,195,187,255), lean, bob, width=2)
        rune(c, 87, 106, lean, bob, 0)
        near_x = 106
    else:
        draw_leg(c, 59, lean - stride, -max(0, -stride)//2, 19)
        draw_leg(c, 108, lean + stride, -max(0, stride)//2, 21)
        slab(c, 48, 71, 26, 60, lean-2, bob, 0, 40)
        slab(c, 119, 71, 26, 60, lean+2, bob, 0, 41)
        slab(c, 65, 82, 62, 68, lean, bob, 0, 50)
        if direction == 'up':
            back_runes(c, lean, bob)
        else:
            polygon(c, [(70,91),(96,83),(122,91),(118,125),(96,139),(74,125)], DEEP, lean, bob)
            polygon(c, [(74,94),(96,88),(118,94),(113,120),(96,130),(79,120)], MID, lean, bob)
            line(c, [(74,93),(96,87),(118,93)], RIM, lean, bob, width=2)
            rune(c, 96, 106, lean, bob, 0)
        if direction == 'up':
            polygon(c, [(65,65),(68,52),(75,47),(80,52),(80,69)], DARK, lean, bob)
            polygon(c, [(112,52),(117,47),(124,52),(127,65),(112,69)], DARK, lean, bob)
            line(c, [(68,61),(71,53),(76,50)], LIGHT, lean, bob, width=2)
            line(c, [(116,50),(121,53),(124,61)], LIGHT, lean, bob, width=2)
        slab(c, 75, 43, 42, 43, lean, bob, 0, 60)
        if direction == 'up':
            line(c, [(83,54),(96,49),(109,54),(108,69),(96,74),(84,69),(83,54)], DEEP, lean, bob, width=2)
            line(c, [(96,51),(96,70)], CRACK, lean, bob, width=2)
        else:
            polygon(c, [(82,57),(109,57),(107,66),(84,66)], DARK, lean, bob)
            line(c, [(86,61),(92,62)], (100,195,187,255), lean, bob, width=2)
            line(c, [(100,62),(106,61)], (100,195,187,255), lean, bob, width=2)
        draw_arm(c, 35, lean - stride//3, bob, 69)
        near_x = 127
    lift = [0, -9, -19, 2, 5, 0][frame] if anim == 'slash' else 0
    swing = [0, -3, -5, 15, 9, 0][frame] if anim == 'slash' else stride//3
    draw_arm(c, near_x, lean + swing, bob + lift, 71)
    if direction == 'left':
        mirror_frame(c)
    return c


def main():
    with open(os.path.join(ROOT, 'data/sprites/layout_ruin_guardian.json'), encoding='utf-8') as f:
        layout = json.load(f)
    sheet = PixelCanvas(9 * SIZE, 20 * SIZE)
    for anim in ('idle', 'walk', 'slash', 'hurt', 'death'):
        spec = layout['animations'][anim]
        for direction, row in spec['rows'].items():
            for index in range(spec['frame_count']):
                frame = draw_frame(anim, direction, index)
                for y in range(SIZE):
                    src = y * SIZE * 4
                    dst = ((row * SIZE + y) * sheet.width + index * SIZE) * 4
                    sheet.data[dst:dst+SIZE*4] = frame.data[src:src+SIZE*4]
    path = os.path.join(ROOT, 'assets/characters/ruin_guardian/body.png')
    write_png(path, sheet.width, sheet.height, sheet.data)
    mask = bytearray(len(sheet.data))
    for i in range(0, len(sheet.data), 4):
        if tuple(sheet.data[i:i+4]) == RUNE:
            mask[i:i+4] = b'\xff\xff\xff\xff'
    mask_path = os.path.join(ROOT, 'assets/characters/ruin_guardian/rune_mask.png')
    write_png(mask_path, sheet.width, sheet.height, mask)
    print('Generated', path, mask_path, sheet.width, sheet.height)


if __name__ == '__main__':
    main()
