import json
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

ROOT = Path(__file__).resolve().parents[1]
STANDING = ROOT / 'assets/characters/player_design/staged_standing'
OUT = ROOT / 'assets/characters/player_design/staged_locomotion'
PROOF = ROOT / 'docs/img/jgt-173'
DIRECTIONS = ('south', 'north', 'east', 'west')
STEPS = ((0, 0, 0, 0), (3, -3, 0, 3), (6, -6, 0, 0),
         (3, -3, 3, 0), (0, 0, 0, 0), (-3, 3, 3, 0),
         (-6, 6, 0, 0), (-3, 3, 0, 3))


SIDE_NEAR = ((0, 0, 0), (-2, -5, 0), (-5, -11, 0), (-3, -5, 4),
             (0, 0, 5), (3, 5, 4), (5, 11, 0), (2, 5, 0))
SIDE_FAR = ((0, 0, 5), (3, 5, 4), (5, 11, 0), (2, 5, 0),
            (0, 0, 0), (-2, -5, 0), (-5, -11, 0), (-3, -5, 4))


def side_leg(body, direction, pose, near):
    sign = -1 if direction == 'west' else 1
    knee, foot, lift = pose
    hip_x = 63
    knee_x = hip_x + sign * knee
    foot_x = hip_x + sign * foot
    knee_y = 99 - lift // 2
    foot_y = 120 - lift
    image = Image.new('RGBA', (128, 128))
    draw = ImageDraw.Draw(image)
    outline = '#111118'
    trouser = '#24242d' if near else '#1b1b24'
    highlight = '#3d3b47' if near else '#302e39'
    boot = '#292a34' if near else '#20212b'
    points = [(hip_x, 82), (knee_x, knee_y), (foot_x, foot_y - 6)]
    draw.line(points, fill=outline, width=10, joint='curve')
    draw.line(points, fill=trouser, width=7, joint='curve')
    draw.line((hip_x - 2, 85, knee_x - 2, knee_y - 2), fill=highlight, width=2)
    draw.line((knee_x - 4, knee_y, knee_x + 4, knee_y), fill=outline, width=2)
    draw.line((knee_x - 3, knee_y - 1, knee_x + 3, knee_y - 1), fill=highlight)
    toe = foot_x + sign * (8 if near else 7)
    heel = foot_x - sign * 5
    draw.polygon([(heel, foot_y - 8), (foot_x + sign * 4, foot_y - 8),
                  (foot_x + sign * 5, foot_y - 5), (toe, foot_y - 4),
                  (toe + sign, foot_y - 1), (toe, foot_y),
                  (heel, foot_y), (heel - sign, foot_y - 2)], fill=outline)
    draw.polygon([(heel + sign, foot_y - 6), (foot_x + sign * 3, foot_y - 6),
                  (foot_x + sign * 4, foot_y - 3), (toe - sign, foot_y - 3),
                  (toe, foot_y - 2), (heel + sign, foot_y - 2)], fill=boot)
    draw.line((heel + sign * 2, foot_y - 5, foot_x + sign * 3, foot_y - 5), fill=highlight)
    texture = Image.new('RGBA', (128, 128))
    for y in range(85, foot_y + 1):
        progress = (y - 85) / (foot_y - 85)
        source_y = 85 + round(progress * 35)
        if progress < 0.45:
            offset = round(sign * knee * progress / 0.45)
        else:
            offset = round(sign * (knee + (foot - knee) * (progress - 0.45) / 0.55))
        texture.alpha_composite(body.crop((40, source_y, 88, source_y + 1)), (40 + offset, y))
    if not near:
        shade = Image.new('RGBA', texture.size, (8, 8, 15, 45))
        shade.putalpha(texture.getchannel('A').point(lambda value: value * 45 // 255))
        texture = Image.alpha_composite(texture, shade)
    mask = image.getchannel('A').filter(ImageFilter.MinFilter(3))
    texture.putalpha(ImageChops.multiply(texture.getchannel('A'), mask))
    image.alpha_composite(texture)
    return image


def leg_piece(body, box, shift, lift, shade):
    x0, y0, x1, y1 = box
    crop = body.crop(box)
    if shade:
        overlay = Image.new('RGBA', crop.size, (10, 11, 17, 80))
        overlay.putalpha(crop.getchannel('A').point(lambda value: value * 80 // 255))
        crop = Image.alpha_composite(crop, overlay)
    height = y1 - y0 - lift
    leg = Image.new('RGBA', (128, 128))
    warped = crop.transform((x1 - x0 + abs(shift), height), Image.Transform.AFFINE,
                            (1, -shift / height, min(0, shift), 0, (y1 - y0) / height, 0),
                            resample=Image.Resampling.NEAREST)
    leg.alpha_composite(warped, (x0 + min(shift, 0), y0))
    return leg


def walking_layers(body, direction, frame):
    side = direction in ('east', 'west')
    shift_a, shift_b, lift_a, lift_b = STEPS[frame]
    if side:
        near = side_leg(body, direction, SIDE_NEAR[frame], True)
        far = side_leg(body, direction, SIDE_FAR[frame], False)
        if frame in (0, 4):
            planted = Image.new('RGBA', (128, 128))
            planted.alpha_composite(body.crop((0, 85, 128, 128)), (0, 85))
            if frame == 0:
                near = planted
            else:
                far = planted
    else:
        shift_a = shift_a // 3
        shift_b = shift_b // 3
        lift_a = (0, 0, 0, 2, 0, 2, 5, 2)[frame]
        lift_b = (0, 2, 5, 2, 0, 0, 0, 2)[frame]
        box_a, box_b = (42, 82, 64, 121), (64, 82, 86, 121)
        near = leg_piece(body, box_a, shift_a, lift_a, False)
        far = leg_piece(body, box_b, shift_b, lift_b, False)
    torso = body.copy()
    torso.paste((0, 0, 0, 0), (0, 85, 128, 128))
    return {'far_leg': far, 'near_leg': near, 'body': torso}


ARM_BOXES = {
    'south': ((73, 59, 85, 84), (46, 59, 57, 84)),
    'north': ((46, 61, 58, 85), (73, 61, 85, 85)),
    'east': (None, (56, 58, 68, 84)),
    'west': ((62, 55, 73, 83), None),
}
RIGHT_GRIP = {'south': (51, 78), 'north': (79, 79), 'east': (62, 78), 'west': (52, 78)}
SWORD_SIGN = {'south': -1, 'north': 1, 'east': 1, 'west': -1}
WALK_ARMS = (0, 2, 5, 2, 0, -2, -5, -2)
WALK_SWORD = (0, -1, -2, -1, 0, 1, 2, 1)
IDLE_ARMS = (0, 0, 1, 0, 0)


def extract_arm(body, box, direction):
    arm = Image.new('RGBA', (128, 128))
    arm.alpha_composite(body.crop(box), box[:2])
    body.paste((0, 0, 0, 0), box)
    if direction in ('east', 'west'):
        x0, y0, x1, y1 = box
        source_x = 69 if direction == 'east' else 59
        fill_start, fill_end = (61, x1) if direction == 'east' else (x0, 69)
        for y in range(y0, y1):
            pixel = body.getpixel((source_x, y))
            if pixel[3]:
                for x in range(fill_start, fill_end):
                    body.putpixel((x, y), pixel)
    else:
        x0, y0, x1, y1 = box
        if x0 < 60:
            fill_start, fill_end, source_x = (54, x1, 57)
        else:
            fill_start, fill_end, source_x = (x0, 76, 72)
        for y in range(75, y1):
            pixel = body.getpixel((source_x, y))
            if pixel[3]:
                for x in range(fill_start, fill_end):
                    body.putpixel((x, y), pixel)
    return arm


def bend_arm(arm, box, offset):
    x0, y0, x1, y1 = box
    result = Image.new('RGBA', (128, 128))
    for y in range(y0, y1):
        amount = round(offset * (y - y0) / (y1 - y0 - 1))
        row = arm.crop((x0, y, x1, y + 1))
        result.alpha_composite(row, (x0 + amount, y))
    return result


def move(image, dx, dy):
    result = Image.new('RGBA', image.size)
    result.alpha_composite(image, (dx, dy))
    return result


def arm_layers(body, direction, action, index, dy):
    free_box, sword_box = ARM_BOXES[direction]
    if free_box is not None:
        free = extract_arm(body, free_box, direction)
    if sword_box is not None:
        sword_arm = extract_arm(body, sword_box, direction)
    if direction == 'east':
        free = move(sword_arm, 5, 0)
        free_box = (sword_box[0] + 5, sword_box[1], sword_box[2] + 5, sword_box[3])
    if direction == 'west':
        sword_arm = move(free, -5, 0)
        sword_box = (free_box[0] - 5, free_box[1], free_box[2] - 5, free_box[3])
    if action == 'walk':
        free_offset = WALK_ARMS[index]
        sword_offset = WALK_SWORD[index]
        if direction == 'west':
            free_offset = -free_offset
            sword_offset = -sword_offset
        if direction in ('south', 'north'):
            free_offset = round(free_offset / 2)
    else:
        free_offset = IDLE_ARMS[index]
        sword_offset = 0
    free = shifted(bend_arm(free, free_box, free_offset), dy)
    sword_arm = shifted(bend_arm(sword_arm, sword_box, sword_offset), dy)
    if direction == 'west':
        sword_arm = Image.new('RGBA', (128, 128))
        draw = ImageDraw.Draw(sword_arm)
        points = [(62, 57 + dy), (57, 67 + dy), (52 + sword_offset, 76 + dy)]
        draw.line(points, fill='#17151b', width=9, joint='curve')
        draw.line(points, fill='#d58c70', width=6, joint='curve')
        draw.line((60, 60 + dy, 54 + sword_offset, 72 + dy), fill='#f3b08b', width=2)
    return free, sword_arm, free_offset, sword_offset


def sword_art(grip, sign):
    x, y = grip
    image = Image.new('RGBA', (128, 128))
    draw = ImageDraw.Draw(image)
    def points(values):
        return [(x + sign * dx, y + dy) for dx, dy in values]
    draw.line(points([(-4, -5), (5, 4)]), fill='#101118', width=5)
    draw.line(points([(-4, -5), (5, 4)]), fill='#4d4d59', width=2)
    blade = [(3, 2), (41, 36), (41, 41), (36, 41), (0, 7)]
    draw.polygon(points(blade), fill='#101117')
    draw.polygon(points([(4, 4), (39, 37), (39, 39), (37, 39), (2, 7)]), fill='#30303c')
    draw.line(points([(5, 5), (37, 35)]), fill='#555462', width=2)
    draw.line(points([(1, 8), (35, 40)]), fill='#1d1e28', width=2)
    draw.line(points([(-2, 8), (8, -2)]), fill='#111118', width=5)
    draw.line(points([(-2, 8), (8, -2)]), fill='#555462', width=2)
    return image


def shifted(image, dy):
    result = Image.new('RGBA', image.size)
    result.alpha_composite(image, (0, dy))
    return result


def idle_body(body, dy):
    if dy == 0:
        return body.copy()
    result = body.copy()
    result.paste((0, 0, 0, 0), (0, 0, 128, 83))
    upper = body.crop((0, 0, 128, 84))
    result.alpha_composite(upper, (0, dy))
    return result


def assemble(layers, order):
    image = Image.new('RGBA', (128, 128))
    for layer in order:
        image.alpha_composite(layers[layer])
    return image


def preview(images, scale):
    result = []
    for image in images:
        canvas = Image.new('RGBA', (128, 128), '#c8bead')
        ImageDraw.Draw(canvas).line((0, 120, 127, 120), fill='#a69a86')
        canvas.alpha_composite(image)
        result.append(canvas.convert('RGB').resize((64 * scale, 64 * scale), Image.Resampling.NEAREST))
    return result


def gif(images, path, duration):
    images[0].save(path, save_all=True, append_images=images[1:], duration=duration,
                   loop=0, disposal=2, optimize=False)


def contact(images, path):
    sheet = Image.new('RGB', (128 * len(images), 128), '#c8bead')
    for index, image in enumerate(images):
        sheet.paste(image, (128 * index, 0), image)
    sheet.save(path)


def transition_proof(idle, walk, direction, scale):
    frames = (idle[0], walk[0], walk[1], walk[2], walk[3], walk[4], walk[6])
    labels = ('idle', 'walk 0', 'walk 1', 'contact', 'passing', 'walk 4', 'opposite')
    size = 64 * scale
    sheet = Image.new('RGB', (size * len(frames), size + 16), '#c8bead')
    draw = ImageDraw.Draw(sheet)
    for index, frame in enumerate(preview(frames, scale)):
        draw.text((size * index + 2, 2), labels[index], fill='#25232a')
        sheet.paste(frame, (size * index, 16))
    label = 'game' if scale == 1 else 'enlarged'
    sheet.save(PROOF / f'{direction}-transition-{label}.png')


def stride_proof(images, direction):
    sign = -1 if direction == 'west' else 1
    sheet = Image.new('RGB', (128 * 8, 150), '#c8bead')
    draw = ImageDraw.Draw(sheet)
    for index, image in enumerate(images):
        cell = Image.new('RGBA', (128, 128), '#c8bead')
        cell.alpha_composite(image)
        sheet.paste(cell.convert('RGB'), (index * 128, 0))
        for track, color in ((SIDE_NEAR, '#e66639'), (SIDE_FAR, '#3d83c4')):
            x = index * 128 + 63 + sign * track[index][1]
            y = 120 - track[index][2]
            draw.ellipse((x - 2, y - 2, x + 2, y + 2), fill=color)
        draw.text((index * 128 + 2, 130), str(index), fill='#25232a')
    sheet.save(PROOF / f'{direction}-stride-tracks.png')


def arm_proof(images, direction, action):
    cell_width = 48 * 4
    cell_height = 48 * 4
    sheet = Image.new('RGB', (cell_width * len(images), cell_height), '#c8bead')
    for index, frame in enumerate(images):
        crop = frame.crop((40, 44, 88, 92)).resize((cell_width, cell_height), Image.Resampling.NEAREST)
        sheet.paste(crop, (index * cell_width, 0), crop)
    sheet.save(PROOF / f'{direction}-{action}-arms.png')


def continuity_proof(idle, walk, direction, scale):
    frames = (idle[0], walk[0], walk[1], walk[6], walk[7], walk[0], idle[0])
    labels = ('idle', 'start', 'walk 1', 'walk 6', 'seam 7', 'seam 0', 'stop')
    size = 64 * scale
    sheet = Image.new('RGB', (size * len(frames), size + 16), '#c8bead')
    draw = ImageDraw.Draw(sheet)
    for index, frame in enumerate(preview(frames, scale)):
        draw.text((size * index + 2, 2), labels[index], fill='#25232a')
        sheet.paste(frame, (size * index, 16))
    label = 'game' if scale == 1 else 'enlarged'
    sheet.save(PROOF / f'{direction}-continuity-{label}.png')


def main():
    original = json.loads((STANDING / 'frames.json').read_text())
    metadata = {key: original[key] for key in ('canvas', 'ground_anchor', 'world_scale', 'sampling', 'weapon_hand')}
    metadata['weapon_hand'] = 'right'
    metadata['directions'] = {}
    animations = {}
    OUT.mkdir(parents=True, exist_ok=True)
    PROOF.mkdir(parents=True, exist_ok=True)
    for direction in DIRECTIONS:
        pose = original['directions'][direction]
        base = {name: Image.open(STANDING / (pose['hand_mask'] if name == 'hand' else pose[name])).convert('RGBA') for name in ('body', 'sword', 'hand')}
        metadata['directions'][direction] = {}
        for action, count, duration in (('idle', 5, 240), ('walk', 8, 100)):
            folder = OUT / action
            folder.mkdir(exist_ok=True)
            names = ('far_leg', 'near_leg', 'body', 'free_arm', 'sword_arm', 'sword', 'hand', 'composite')
            sheets = {name: Image.new('RGBA', (128 * count, 128)) for name in names}
            frames = []
            images = []
            for index in range(count):
                dy = -1 if (action == 'idle' and index == 2) or (action == 'walk' and index in (2, 6)) else 0
                if action == 'walk':
                    layers = walking_layers(base['body'], direction, index)
                else:
                    layers = {'far_leg': Image.new('RGBA', (128, 128)), 'near_leg': Image.new('RGBA', (128, 128)), 'body': base['body'].copy()}
                layers['free_arm'], layers['sword_arm'], free_offset, sword_offset = arm_layers(layers['body'], direction, action, index, dy)
                layers['body'] = idle_body(layers['body'], dy)
                grip = [RIGHT_GRIP[direction][0] + sword_offset, RIGHT_GRIP[direction][1] + dy]
                layers['sword'] = sword_art(grip, SWORD_SIGN[direction])
                if direction in ('south', 'north'):
                    hand = ImageOps.mirror(base['hand'])
                    original_x = 127 - pose['socket'][0]
                else:
                    hand = base['hand']
                    original_x = pose['socket'][0]
                layers['hand'] = move(hand, grip[0] - original_x, grip[1] - pose['socket'][1])
                if direction == 'east':
                    order = ['far_leg', 'near_leg', 'free_arm', 'body', 'sword', 'sword_arm', 'hand']
                elif direction == 'west':
                    order = ['far_leg', 'near_leg', 'sword', 'sword_arm', 'body', 'free_arm', 'hand']
                else:
                    order = ['far_leg', 'near_leg', 'body', 'free_arm', 'sword', 'sword_arm', 'hand']
                layers['composite'] = assemble(layers, order)
                images.append(layers['composite'])
                for name in names:
                    sheets[name].alpha_composite(layers[name], (index * 128, 0))
                frame = {'grip': grip, 'sword_pivot': grip, 'sword_rotation_degrees': 0, 'free_arm_offset': free_offset, 'sword_arm_offset': sword_offset, 'order': order}
                if action == 'walk' and direction in ('east', 'west'):
                    sign = -1 if direction == 'west' else 1
                    frame['feet'] = {name: {'sole_reference': [63 + sign * track[index][1], 120 - track[index][2]],
                                             'planted': track[index][2] == 0}
                                     for name, track in (('near', SIDE_NEAR), ('far', SIDE_FAR))}
                frames.append(frame)
            for name, sheet in sheets.items():
                sheet.save(folder / f'{direction}-{name}.png')
            metadata['directions'][direction][action] = {'frame_count': count, 'frame_duration_ms': duration, 'sheets': {name: f'{action}/{direction}-{name}.png' for name in names}, 'frames': frames}
            animations[direction, action] = images
            contact(images, PROOF / f'{direction}-{action}-contact.png')
            arm_proof(images, direction, action)
            for scale, label in ((1, 'game'), (4, 'enlarged')):
                gif(preview(images, scale), PROOF / f'{direction}-{action}-{label}.gif', duration)
        for scale in (1, 4):
            continuity_proof(animations[direction, 'idle'], animations[direction, 'walk'], direction, scale)
        if direction in ('east', 'west'):
            stride_proof(animations[direction, 'walk'], direction)
            for scale in (1, 4):
                transition_proof(animations[direction, 'idle'], animations[direction, 'walk'], direction, scale)
        sequence = animations[direction, 'idle'] + animations[direction, 'walk'] + animations[direction, 'idle']
        for scale, label in ((1, 'game'), (4, 'enlarged')):
            gif(preview(sequence, scale), PROOF / f'{direction}-start-stop-{label}.gif', [240] * 5 + [100] * 8 + [240] * 5)
    turns = [animations[direction, 'walk'][index % 8] for index, direction in enumerate(DIRECTIONS * 4)]
    for scale, label in ((1, 'game'), (4, 'enlarged')):
        gif(preview(turns, scale), PROOF / f'turns-{label}.gif', 100)
    (OUT / 'frames.json').write_text(json.dumps(metadata, indent=2) + '\n')


if __name__ == '__main__':
    main()
