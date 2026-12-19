#!/usr/bin/env python3
import argparse
import json
import math
import os
import sys

sys.dont_write_bytecode = True
from gen_enemy_sprites import PixelCanvas, stroke_poly
from gen_placeholder_sprites import write_png

INK = (34, 24, 25, 255)
DARK = (103, 48, 30, 255)
SKIN = (166, 78, 40, 255)
LIGHT = (212, 121, 63, 255)
HEAD = (73, 66, 70, 255)
HEAD_LIGHT = (116, 103, 102, 255)
BONE = (230, 208, 165, 255)
OLIVE = (91, 100, 48, 255)
CLOTH = (119, 29, 39, 255)
CLOTH_LIGHT = (167, 48, 48, 255)
TEAL = (44, 92, 88, 255)
GOLD = (222, 168, 63, 255)
WOOD = (111, 70, 39, 255)
METAL = (133, 128, 119, 255)
METAL_LIGHT = (196, 184, 156, 255)
FIRE = (235, 119, 40, 255)


def poly(c, points, color, outline=True):
    c.fill_poly(points, *color)
    if outline:
        stroke_poly(c, points, INK, 2)


def limb(c, points, color, width):
    for a, b in zip(points, points[1:]):
        c.draw_line(*a, *b, *INK, thickness=width + 4)
        c.draw_line(*a, *b, *color, thickness=width)


def pose(anim, frame, direction):
    bob = [0, -1, -2, -1, 0, -1, -2, -1, 0][frame] if anim == 'walk' else 0
    if anim == 'idle':
        bob = -frame
    if anim == 'scream':
        bob = [0, -1, -2, -1, -2, -1][frame]
    lean = 0
    if anim == 'slash':
        lean = [-5, -8, 4, 9, 5, 0][frame]
        bob = [-2, -4, 1, 2, 1, 0][frame]
    if anim == 'hurt':
        lean = [-4, -8, -7, -4, -2, 0][frame]
        bob = [0, 3, 4, 2, 1, 0][frame]
    fall = [0, 4, 8, 12, 0, 0][frame] if anim == 'death' else 0
    side = -1 if direction in ('left', 'up') else 1
    if anim == 'walk':
        weight = [-3, -4, -1, 2, 4, 3, 0, -2, -3][frame]
        lean = weight if direction in ('up', 'down') else weight * side
    shift = [(-8, -2), (-10, -14), (-20, -7), (-27, 2), (-23, 4), (0, 0)][frame] if anim == 'slash' else (0, 0)
    hand = (96 + side * (29 + shift[0]) + lean + fall // 2, 126 + bob + shift[1] + fall)
    offhand = (96 - side * 35 + lean + fall // 2, 127 + bob + fall)
    if anim == 'scream':
        hand = (96 + side * 29, 103 + bob)
        offhand = (96 - side * 33, 106 + bob)
    if anim == 'death' and frame >= 4:
        hand, offhand = fallen_wrists(direction, frame)
    return bob, lean, fall, side, hand, offhand


def fallen_wrists(direction, frame):
    positions = {
        'left': ((65, 160), (125, 158)),
        'right': ((126, 160), (66, 158)),
        'up': ((65, 156), (127, 156)),
        'down': ((127, 162), (65, 162)),
    }
    lift = 4 if frame == 4 else 0
    hand, offhand = positions[direction]
    return (hand[0], hand[1] - lift), (offhand[0], offhand[1] - lift)


def walk_foot_pose(direction, frame, leg):
    phase = (frame + (0 if leg < 0 else 4)) % 9
    travel = [10, 7, 4, 0, -5, -9, -5, 2, 8][phase]
    lift = [0, 0, 0, 0, 0, 5, 10, 10, 5][phase]
    side = -1 if direction in ('left', 'up') else 1
    if direction in ('left', 'right'):
        foot_x = 96 + side * travel
        foot_y = 178 - lift
    else:
        foot_x = 96 + leg * 19 + travel // 3
        foot_y = 178 if lift == 0 else min(177, 178 - lift + side * travel // 4)
    return foot_x, foot_y


def draw_foot(c, direction, foot_x, foot_y):
    if direction == 'down':
        points = [(foot_x-9,foot_y-11),(foot_x+9,foot_y-11),(foot_x+12,foot_y-5),
                  (foot_x+9,foot_y),(foot_x-9,foot_y),(foot_x-12,foot_y-5)]
        stripe = (foot_x-6,foot_y-5,foot_x+6,foot_y-5)
    elif direction == 'up':
        points = [(foot_x-9,foot_y),(foot_x+9,foot_y),(foot_x+12,foot_y-5),
                  (foot_x+9,foot_y-11),(foot_x-9,foot_y-11),(foot_x-12,foot_y-5)]
        stripe = (foot_x-6,foot_y-7,foot_x+6,foot_y-7)
    elif direction == 'left':
        points = [(foot_x+8,foot_y-8),(foot_x-7,foot_y-8),(foot_x-13,foot_y-4),
                  (foot_x-15,foot_y),(foot_x+9,foot_y),(foot_x+13,foot_y-4)]
        stripe = (foot_x-6,foot_y-5,foot_x+6,foot_y-5)
    else:
        points = [(foot_x-8,foot_y-8),(foot_x+7,foot_y-8),(foot_x+13,foot_y-4),
                  (foot_x+15,foot_y),(foot_x-9,foot_y),(foot_x-13,foot_y-4)]
        stripe = (foot_x-6,foot_y-5,foot_x+6,foot_y-5)
    poly(c, points, HEAD)
    c.draw_line(*stripe,*BONE,thickness=2)


def head(c, x, y, direction, scream):
    side = -1 if direction in ('left', 'up') else 1
    if direction in ('left', 'right'):
        poly(c, [(x-23*side,y-8),(x-24*side,y-24),(x-12*side,y-17),(x+4*side,y-22),(x+20*side,y-14),(x+24*side,y-2),(x+36*side,y+6),(x+32*side,y+17),(x+9*side,y+20),(x-15*side,y+13)], HEAD)
        poly(c, [(x-15*side,y-13),(x+5*side,y-18),(x+17*side,y-10),(x+20*side,y-2),(x+3*side,y+2),(x-13*side,y-2)], HEAD_LIGHT, False)
        poly(c, [(x+15*side,y+4),(x+34*side,y+7),(x+30*side,y+17),(x+11*side,y+15)], BONE)
        poly(c, [(x+5*side,y-10),(x+18*side,y-12),(x+17*side,y-6),(x+7*side,y-5)], INK, False)
        c.fill_rect(x + side * 11 - 2, y - 8, 5, 4, *GOLD)
        c.fill_rect(x + side * 12 - 1, y - 7, 2, 3, *INK)
        c.fill_ellipse(x+28*side,y+8,2,2,*DARK)
        poly(c, [(x+16*side,y+13),(x+21*side,y+10),(x+19*side,y+22)], BONE)
        if scream:
            poly(c, [(x+11*side,y+12),(x+32*side,y+14),(x+28*side,y+25),(x+10*side,y+24)], INK)
            poly(c, [(x+10*side,y+22),(x+28*side,y+23),(x+25*side,y+29),(x+9*side,y+27)], BONE)
            c.draw_line(x+14*side,y+16,x+22*side,y+17,*CLOTH_LIGHT,thickness=2)
    else:
        poly(c, [(x-25,y-12),(x-21,y-25),(x-10,y-20),(x,y-24),(x+11,y-20),(x+22,y-25),(x+26,y-12),(x+23,y+11),(x+12,y+20),(x-12,y+20),(x-23,y+11)], HEAD)
        poly(c, [(x-18,y-14),(x,y-20),(x+18,y-14),(x+20,y-4),(x,y+1),(x-20,y-4)], HEAD_LIGHT, False)
        if direction == 'down':
            poly(c, [(x-19,y+4),(x-12,y-1),(x+12,y-1),(x+19,y+4),(x+16,y+15),(x,y+19),(x-16,y+15)], BONE)
            for s in (-1, 1):
                poly(c, [(x+s*7,y-10),(x+s*20,y-12),(x+s*18,y-5),(x+s*8,y-5)], INK, False)
                c.fill_rect(x+s*13-2, y-8, 5, 4, *GOLD)
                c.fill_rect(x+s*13-1, y-7, 2, 3, *INK)
                c.fill_ellipse(x+s*7,y+6,2,2,*DARK)
                poly(c, [(x+s*16,y+7),(x+s*22,y+3),(x+s*19,y+18)], BONE)
            if scream:
                c.fill_ellipse(x, y+15, 11, 9, *INK)
                poly(c, [(x-13,y+19),(x-9,y+25),(x+9,y+25),(x+13,y+19),(x+9,y+28),(x-9,y+28)], BONE)
                c.fill_rect(x-7, y+10, 14, 3, *BONE)
                c.fill_ellipse(x,y+20,5,2,*CLOTH_LIGHT)
        else:
            poly(c, [(x-9,y-14),(x,y-19),(x+9,y-14),(x+7,y+15),(x,y+19),(x-7,y+15)], DARK, False)
    for s in (-1, 1):
        poly(c, [(x+s*18,y-17),(x+s*39,y-31),(x+s*29,y-13)], FIRE)
        poly(c, [(x+s*12,y-20),(x+s*23,y-42),(x+s*22,y-16)], FIRE)
        poly(c, [(x+s*20,y-20),(x+s*32,y-30),(x+s*25,y-18)], LIGHT, False)


def fallen_profile(c, frame):
    lift = 4 if frame == 4 else 0
    poly(c, [(113,157-lift),(148,160-lift),(159,168-lift),(155,176-lift),(125,173-lift)], DARK)
    poly(c, [(131,157-lift),(157,155-lift),(168,164-lift),(166,172-lift),(145,170-lift)], SKIN)
    poly(c, [(138,169-lift),(160,168-lift),(168,173-lift),(166,178-lift),(139,178-lift)], HEAD)
    poly(c, [(60,159-lift),(75,144-lift),(111,137-lift),(138,148-lift),(145,163-lift),(121,174-lift),(75,177-lift)], SKIN)
    for dx in (0, 10, 20):
        poly(c, [(81+dx,145-lift),(91+dx,141-lift),(100+dx,145-lift),(96+dx,154-lift),(85+dx,155-lift)], LIGHT)
    poly(c, [(108,157-lift),(126,155-lift),(135,174-lift),(109,177-lift)], TEAL)
    poly(c, [(117,160-lift),(138,156-lift),(151,170-lift),(137,177-lift),(117,175-lift)], CLOTH)
    poly(c, [(35,155-lift),(42,142-lift),(65,138-lift),(80,146-lift),(83,163-lift),(68,174-lift),(45,175-lift),(32,168-lift)], HEAD)
    poly(c, [(38,145-lift),(25,135-lift),(35,153-lift),(23,150-lift),(37,160-lift)], FIRE)
    poly(c, [(40,158-lift),(35,164-lift),(41,172-lift),(59,171-lift),(64,164-lift),(58,157-lift)], BONE)
    c.fill_rect(48,152-lift,6,3,*GOLD)
    c.draw_line(46,151-lift,56,152-lift,*INK,thickness=2)
    poly(c, [(43,168-lift),(39,163-lift),(37,173-lift)], BONE)
    limb(c, [(106,149-lift),(119,150),(125,158)], SKIN, 14)
    limb(c, [(83,154-lift),(73,158),(65,160)], DARK, 12)
    for hx, hy in fallen_wrists('left', frame):
        c.fill_ellipse(hx,hy,7,6,*INK)
        c.fill_ellipse(hx,hy,5,4,*LIGHT)


def fallen_front(c, direction, frame):
    lift = 4 if frame == 4 else 0
    if direction == 'down':
        poly(c, [(65,123-lift),(76,111-lift),(91,115-lift),(98,134-lift),
                 (85,146-lift),(66,143-lift),(56,133-lift)], DARK)
        poly(c, [(98,134-lift),(108,114-lift),(126,111-lift),(139,124-lift),
                 (140,139-lift),(126,147-lift),(105,145-lift)], HEAD)
        poly(c, [(71,128-lift),(81,119-lift),(94,123-lift),(96,139-lift),
                 (82,145-lift),(69,138-lift)], SKIN)
        poly(c, [(103,137-lift),(114,120-lift),(129,118-lift),(136,130-lift),
                 (130,145-lift),(114,149-lift)], SKIN)
        limb(c, [(78,142-lift),(68,151-lift),(65,162-lift)], DARK, 14)
        limb(c, [(114,142-lift),(124,151-lift),(127,162-lift)], SKIN, 14)
        poly(c, [(66,137-lift),(81,131-lift),(105,133-lift),(124,143-lift),
                 (122,159-lift),(105,166-lift),(79,161-lift),(67,151-lift)], TEAL)
        poly(c, [(77,142-lift),(98,137-lift),(117,144-lift),(114,158-lift),
                 (98,162-lift),(80,156-lift)], CLOTH)
        poly(c, [(91,140-lift),(102,139-lift),(108,157-lift),(97,160-lift)], CLOTH_LIGHT, False)
        poly(c, [(77,146-lift),(96,141-lift),(115,146-lift),(109,153-lift),
                 (96,157-lift),(80,153-lift)], DARK)
        c.draw_line(82,148-lift,96,145-lift,*LIGHT,thickness=2)
        c.draw_line(96,145-lift,110,149-lift,*LIGHT,thickness=2)
        poly(c, [(68,129-lift),(59,115-lift),(75,123-lift),(79,109-lift),
                 (87,125-lift)], FIRE)
        poly(c, [(115,124-lift),(127,109-lift),(126,127-lift),(141,119-lift),
                 (132,136-lift)], FIRE)
        poly(c, [(68,150-lift),(78,145-lift),(88,151-lift),(87,163-lift),
                 (77,173-lift),(64,169-lift),(59,159-lift)], HEAD)
        poly(c, [(73,153-lift),(82,150-lift),(89,155-lift),(87,165-lift),
                 (78,169-lift),(68,164-lift)], HEAD_LIGHT, False)
        for eye_x in (74, 84):
            c.fill_rect(eye_x,157-lift,4,3,*GOLD)
            c.fill_rect(eye_x+1,158-lift,2,2,*INK)
        poly(c, [(69,163-lift),(64,160-lift),(68,171-lift)], BONE)
        poly(c, [(87,163-lift),(92,159-lift),(89,171-lift)], BONE)
        for hx, hy in fallen_wrists(direction, frame):
            c.fill_ellipse(hx,hy,7,6,*INK)
            c.fill_ellipse(hx,hy,5,4,*LIGHT)
    else:
        poly(c, [(65,155-lift),(73,145-lift),(88,148-lift),(93,166-lift),
                 (82,177-lift),(64,176-lift),(56,166-lift)], DARK)
        poly(c, [(99,166-lift),(107,147-lift),(124,144-lift),(139,155-lift),
                 (141,170-lift),(129,178-lift),(108,177-lift)], HEAD)
        poly(c, [(70,158-lift),(80,151-lift),(91,155-lift),(91,170-lift),
                 (80,175-lift),(67,169-lift)], SKIN)
        poly(c, [(107,156-lift),(119,151-lift),(134,159-lift),(134,172-lift),
                 (122,177-lift),(107,171-lift)], SKIN)
        limb(c, [(78,146-lift),(68,151-lift),(65,156-lift)], DARK, 14)
        limb(c, [(114,146-lift),(124,151-lift),(127,156-lift)], SKIN, 14)
        poly(c, [(69,133-lift),(81,123-lift),(105,121-lift),(124,132-lift),
                 (126,151-lift),(108,162-lift),(82,159-lift),(68,148-lift)], TEAL)
        poly(c, [(79,132-lift),(98,127-lift),(117,134-lift),(113,149-lift),
                 (98,156-lift),(81,149-lift)], DARK)
        poly(c, [(85,130-lift),(98,126-lift),(111,131-lift),(109,147-lift),
                 (98,151-lift),(86,146-lift)], OLIVE)
        for spine_y in (130, 138, 146):
            poly(c, [(88,spine_y-lift),(96,spine_y-7-lift),(104,spine_y-lift)], FIRE)
        poly(c, [(74,132-lift),(64,119-lift),(79,126-lift),(84,112-lift),
                 (90,128-lift)], FIRE)
        poly(c, [(110,127-lift),(121,111-lift),(121,130-lift),(137,121-lift),
                 (128,138-lift)], FIRE)
        poly(c, [(72,127-lift),(80,113-lift),(96,107-lift),(112,113-lift),
                 (120,127-lift),(116,142-lift),(96,149-lift),(77,141-lift)], HEAD)
        poly(c, [(79,125-lift),(88,115-lift),(96,112-lift),(105,116-lift),
                 (113,126-lift),(107,137-lift),(96,141-lift),(84,136-lift)], HEAD_LIGHT, False)
        poly(c, [(89,124-lift),(96,119-lift),(103,124-lift),(101,138-lift),
                 (96,141-lift),(91,137-lift)], DARK, False)
        poly(c, [(73,119-lift),(61,104-lift),(76,114-lift),(83,99-lift),
                 (89,116-lift)], FIRE)
        poly(c, [(104,115-lift),(116,99-lift),(114,117-lift),(130,108-lift),
                 (119,124-lift)], FIRE)
        for hx, hy in fallen_wrists(direction, frame):
            c.fill_ellipse(hx,hy,7,6,*INK)
            c.fill_ellipse(hx,hy,5,4,*LIGHT)


def fallen_body(c, direction, frame):
    if direction in ('left', 'right'):
        profile = FrameCanvas(192, 192)
        fallen_profile(profile, frame)
        if direction == 'left':
            c.data[:] = profile.data
            return
        for y in range(192):
            for x in range(192):
                index = (y * 192 + x) * 4
                pixel_data = profile.data[index:index + 4]
                if pixel_data[3]:
                    c.set_pixel(191 - x, y, *pixel_data)
        return
    fallen_front(c, direction, frame)


def body_frame(c, anim, direction, frame):
    if anim == 'death' and frame >= 4:
        fallen_body(c, direction, frame)
        return
    bob, lean, fall, side, hand, offhand = pose(anim, frame, direction)
    x = 96 + lean + fall // 2
    y = 104 + bob + fall
    profile = direction in ('left', 'right')
    poly(c, [(x-side*15,y+12),(x-side*34,y+22),(x-side*52,y+19),(x-side*61,y+8),(x-side*58,y+24),(x-side*47,y+33),(x-side*25,y+29)], DARK)
    limb(c, [(x-side*24,y+21),(x-side*45,y+25),(x-side*58,y+16)], SKIN, 8)
    if direction == 'up':
        poly(c, [(x-22,y-20),(x-34,y-36),(x-23,y-31),(x-25,y-47),(x-12,y-31),(x,y-42),(x+12,y-31),(x+25,y-47),(x+23,y-31),(x+34,y-36),(x+22,y-20)], DARK)
    for s in (-1, 1):
        if anim == 'walk':
            foot_x, foot_y = walk_foot_pose(direction, frame, s)
        else:
            foot_x = 96 + s*20 + fall//2
            foot_y = 178 if fall < 25 else 178 - (fall - 25)//3
        limb(c, [(x+s*14,y+20),(foot_x+s*4,foot_y-17),(foot_x,foot_y-5)], DARK if s < 0 else SKIN, 16)
        draw_foot(c,direction,foot_x,foot_y)
    limb(c, [(x-side*24,y-13),(x-side*33,y+4),offhand], DARK, 16)
    width = 25 if profile else 34
    if profile:
        poly(c, [(x-side*24,y-25),(x-side*10,y-35),(x+side*17,y-30),(x+side*27,y-13),(x+side*30,y+12),(x+side*15,y+29),(x-side*19,y+28),(x-side*26,y+4)], SKIN)
    else:
        poly(c, [(x-width+4,y-23),(x-18,y-34),(x+18,y-34),(x+width-4,y-23),(x+width,y+8),(x+23,y+30),(x-23,y+30),(x-width,y+8)], SKIN)
    poly(c, [(x-width+9,y-22),(x-14,y-30),(x+10,y-30),(x+width-11,y-20),(x+width-14,y-9),(x-15,y-8)], LIGHT, False)
    for s in (-1, 1):
        poly(c, [(x+s*12,y-30),(x+s*29,y-28),(x+s*36,y-18),(x+s*31,y-8),(x+s*19,y-11)], SKIN)
        poly(c, [(x+s*16,y-27),(x+s*28,y-25),(x+s*32,y-19),(x+s*22,y-17)], LIGHT, False)
        poly(c, [(x+s*23,y-7),(x+s*30,y-8),(x+s*29,y+3),(x+s*21,y+7)], DARK)
    for offset in (0, 8):
        if profile:
            poly(c, [(x-side*20,y+offset),(x+side*4,y+offset+3),(x+side*25,y+offset-3),(x+side*23,y+offset+4),(x+side*4,y+offset+10),(x-side*18,y+offset+6)], DARK)
            c.draw_line(x-side*17,y+offset+2,x+side*4,y+offset+6,*LIGHT,thickness=2)
        else:
            poly(c, [(x-22,y+offset),(x,y+offset+4),(x+22,y+offset),(x+20,y+offset+6),(x,y+offset+10),(x-20,y+offset+6)], DARK)
            c.draw_line(x-18,y+offset+2,x,y+offset+6,*LIGHT,thickness=2)
    poly(c, [(x-25,y+15),(x+25,y+15),(x+22,y+27),(x-22,y+27)], TEAL)
    poly(c, [(x-14,y+25),(x+15,y+25),(x+20,y+49),(x+3,y+55),(x-18,y+48)], CLOTH)
    poly(c, [(x-10,y+29),(x+5,y+29),(x+8,y+47),(x-3,y+50)], CLOTH_LIGHT, False)
    c.fill_rect(x-5,y+18,10,6,*GOLD)
    if direction == 'up':
        poly(c, [(x-8,y-23),(x,y-28),(x+8,y-23),(x+6,y+10),(x,y+14),(x-6,y+10)], DARK, False)
        for offset in (-16,-7,2):
            c.draw_line(x-5,y+offset,x+5,y+offset,*FIRE,thickness=2)
    else:
        crest_x = x + (side*8 if profile else 0)
        poly(c, [(crest_x-11,y-21),(crest_x,y-27),(crest_x+11,y-21),(crest_x+8,y-9),(crest_x,y-4),(crest_x-8,y-9)], DARK)
        poly(c, [(crest_x-7,y-19),(crest_x,y-23),(crest_x+7,y-19),(crest_x+4,y-11),(crest_x,y-8),(crest_x-4,y-11)], GOLD, False)
        c.fill_rect(crest_x-1,y-19,3,8,*DARK)
    poly(c, [(x-16,y-34),(x+16,y-34),(x+18,y-22),(x-18,y-22)], OLIVE)
    head(c, x + (side*5 if profile else 0), y-45, direction, anim == 'scream')
    limb(c, [(x+side*23,y-15),(x+side*33,y+1),hand], SKIN, 18)
    for hx, hy in (hand, offhand):
        c.fill_ellipse(hx,hy,8,7,*INK)
        c.fill_ellipse(hx,hy-1,6,5,*LIGHT)


def point(hand, dx, dy, along, across):
    return (round(hand[0] + dx*along - dy*across), round(hand[1] + dy*along + dx*across))


def equipment(c, anim, direction, frame, phase):
    _, _, _, side, hand, offhand = pose(anim, frame, direction)
    angles = [-150, -145, -105, -55, -35, -74] if anim == 'slash' else [-74]*6
    angle = angles[frame] if anim == 'slash' else -72
    if anim == 'scream':
        angle = -55
    if side < 0:
        angle = -180-angle
    if anim == 'death' and frame >= 4:
        angle = {'left': -125, 'right': -55, 'up': -140, 'down': -60}[direction]
    radians = math.radians(angle)
    dx, dy = math.cos(radians), math.sin(radians)
    end = point(hand,dx,dy,43,0)
    limb(c, [point(hand,dx,dy,-5,0), end], WOOD, 5)
    if phase == 'war_pick':
        a = point(hand,dx,dy,43,-18)
        b = point(hand,dx,dy,43,13)
        poly(c, [point(hand,dx,dy,38,-17), point(hand,dx,dy,42,-23),
                 point(hand,dx,dy,51,-28), point(hand,dx,dy,49,-17),
                 point(hand,dx,dy,46,-7), point(hand,dx,dy,47,14),
                 point(hand,dx,dy,42,21), point(hand,dx,dy,37,13)], METAL)
        limb(c, [a, b], METAL_LIGHT, 3)
        poly(c, [point(hand,dx,dy,43,-22), point(hand,dx,dy,51,-28),
                 point(hand,dx,dy,47,-18)], METAL_LIGHT, False)
        hx, hy = offhand
        c.fill_ellipse(hx,hy,20,24,*INK)
        c.fill_ellipse(hx,hy,17,21,*WOOD)
        c.fill_ellipse(hx,hy,12,16,*METAL)
        c.fill_ellipse(hx,hy,5,7,*GOLD)
    else:
        blade = [point(hand,dx,dy,11,-7), point(hand,dx,dy,35,-11),
                 point(hand,dx,dy,57,-14), point(hand,dx,dy,68,-7),
                 point(hand,dx,dy,65,17), point(hand,dx,dy,43,22),
                 point(hand,dx,dy,16,13)]
        poly(c, blade, METAL)
        poly(c, [point(hand,dx,dy,15,-5), point(hand,dx,dy,53,-11),
                 point(hand,dx,dy,62,-6), point(hand,dx,dy,26,1)], METAL_LIGHT, False)
        limb(c, [point(hand,dx,dy,64,14), point(hand,dx,dy,43,19),
                 point(hand,dx,dy,19,11)], HEAD, 3)
        limb(c, [point(hand,dx,dy,10,-10),point(hand,dx,dy,10,10)], METAL, 5)
    c.fill_ellipse(*hand,4,4,*LIGHT)
    c.draw_line(hand[0]-3,hand[1],hand[0]+3,hand[1],*DARK,thickness=2)


class FrameCanvas(PixelCanvas):
    def set_pixel(self, x, y, r, g, b, a=255):
        if not (0 <= x < self.width and 0 <= y < self.height):
            raise ValueError('drawing outside frame: %s, %s' % (x, y))
        super().set_pixel(x, y, r, g, b, a)


def pixel(c, point):
    x, y = point
    index = (y * c.width + x) * 4
    return tuple(c.data[index:index + 4])


def validate_grips(body, weapon, anim, direction, frame, phase):
    _, _, _, _, hand, offhand = pose(anim, frame, direction)
    if pixel(body, hand) != LIGHT or pixel(body, offhand) != LIGHT:
        raise ValueError('missing body hand: %s %s %s' % (anim, direction, frame))
    if pixel(weapon, hand) != DARK:
        raise ValueError('missing weapon grip: %s %s %s' % (anim, direction, frame))
    if phase == 'war_pick' and pixel(weapon, offhand) != GOLD:
        raise ValueError('missing targe grip: %s %s %s' % (anim, direction, frame))


def generate(layout, phase):
    width, height = 192, 192
    rows = max(row for anim in layout['animations'].values() for row in anim['rows'].values()) + 1
    body = PixelCanvas(13*width, rows*height)
    weapon = PixelCanvas(13*width, rows*height)
    for name, anim in layout['animations'].items():
        for direction, row in anim['rows'].items():
            for frame in range(anim['frame_count']):
                b, w = FrameCanvas(width,height), FrameCanvas(width,height)
                body_frame(b,name,direction,frame)
                equipment(w,name,direction,frame,phase)
                validate_grips(b,w,name,direction,frame,phase)
                for y in range(height):
                    start = ((row*height+y)*body.width+frame*width)*4
                    src = y*width*4
                    body.data[start:start+width*4] = b.data[src:src+width*4]
                    weapon.data[start:start+width*4] = w.data[src:src+width*4]
    return body, weapon


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--enemies', default='thornback_warden')
    parser.add_argument('--weapon-set', choices=('war_pick','cleaver'), default='war_pick')
    parser.add_argument('--weapon-out', default='weapon.png')
    args = parser.parse_args()
    if args.enemies != 'thornback_warden':
        raise ValueError('unknown enemy')
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    with open(os.path.join(root,'data/sprites/layout_thornback_warden.json'), encoding='utf-8') as f:
        layout = json.load(f)
    body, weapon = generate(layout,args.weapon_set)
    dest = os.path.join(root,'assets/characters/thornback_warden')
    write_png(os.path.join(dest,'body.png'),body.width,body.height,body.data)
    write_png(os.path.join(dest,args.weapon_out),weapon.width,weapon.height,weapon.data)
    print('Generated', args.weapon_out, body.width, body.height)


if __name__ == '__main__':
    main()
