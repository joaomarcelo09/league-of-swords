import json
import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'assets/characters/player_design/staged_action'
SOURCE = OUT / 'source'
PROOF = ROOT / 'docs/img/jgt-174'
DIRECTIONS = ('south', 'north', 'east', 'west')
LAYERS = ('far_leg', 'near_leg', 'body', 'free_arm', 'sword', 'sword_arm', 'hand')
ORDERS = {
    'south': LAYERS,
    'north': LAYERS,
    'east': ('far_leg', 'near_leg', 'free_arm', 'body', 'sword', 'sword_arm', 'hand'),
    'west': ('far_leg', 'near_leg', 'sword', 'sword_arm', 'body', 'free_arm', 'hand'),
}
GRIPS = {'south': (51, 78), 'north': (79, 79), 'east': (62, 78), 'west': (52, 78)}
SHOULDERS = {'south': (51, 61), 'north': (79, 62), 'east': (62, 60), 'west': (62, 59)}
ARM_ANGLES = (20, 35, 45, 35, 35, 25, 10, 5, 0)
SWORD_ANGLES = (-40, -85, -140, -140, -105, -50, -20, -10, 0)
LEAN = (-2, -4, 2, 5, 4, 2, 1, 1, 0)
STANCE = (1, 2, 4, 5, 4, 2, 1, 0, 0)
SIDE_GRIPS = {
    'east': ((62, 77), (64, 73), (69, 69), (72, 73), (69, 77), (66, 79), (64, 79), (63, 78), (62, 78)),
    'west': ((53, 77), (57, 74), (59, 70), (59, 73), (58, 76), (56, 78), (54, 78), (53, 78), (52, 78)),
}
SIDE_ELBOWS = {
    'east': ((61, 69), (61, 68), (65, 65), (67, 67), (65, 70), (63, 71), (62, 71), (62, 70), (62, 69)),
    'west': ((57, 68), (57, 67), (57, 65), (57, 67), (57, 69), (57, 70), (57, 70), (57, 69), (57, 69)),
}


def position(point, center, angle):
    radians = math.radians(angle)
    x, y = point[0] - center[0], point[1] - center[1]
    return [round(center[0] + x * math.cos(radians) + y * math.sin(radians)),
            round(center[1] - x * math.sin(radians) + y * math.cos(radians))]


def assemble(layers, order):
    image = Image.new('RGBA', (128, 128))
    for layer in order:
        image.alpha_composite(layers[layer])
    return image


def move(image, x, y=0):
    result = Image.new('RGBA', image.size)
    result.alpha_composite(image, (x, y))
    return result


def shift_body(image, direction, lean, stance):
    result = Image.new('RGBA', image.size)
    for y in range(128):
        weight = max(0, min(1, (120 - y) / 35))
        shift = round(lean * weight)
        if y >= 88 and direction in ('south', 'north'):
            spread = round(stance * min(1, (y - 88) / 24))
            result.alpha_composite(image.crop((0, y, 64, y + 1)), (shift - spread, y))
            result.alpha_composite(image.crop((64, y, 128, y + 1)), (64 + shift + spread, y))
        else:
            result.alpha_composite(image.crop((0, y, 128, y + 1)), (shift, y))
    return result


def rotate_sword(image, grip, shoulder, sword_angle, arm_angle):
    padded = Image.new('RGBA', (384, 384))
    padded.alpha_composite(image, (128, 128))
    pivot = (grip[0] + 128, grip[1] + 128)
    target = position(grip, shoulder, arm_angle)
    padded = padded.rotate(sword_angle + arm_angle, Image.Resampling.NEAREST, center=pivot,
                           translate=(target[0] - grip[0], target[1] - grip[1]))
    return padded.crop((128, 128, 256, 256))


def side_sword(image, grip, target, angle):
    padded = Image.new('RGBA', (384, 384))
    padded.alpha_composite(image, (128, 128))
    pivot = (grip[0] + 128, grip[1] + 128)
    padded = padded.rotate(angle, Image.Resampling.NEAREST, center=pivot,
                           translate=(target[0] - grip[0], target[1] - grip[1]))
    return padded.crop((128, 128, 256, 256))


def side_arm(direction, index):
    shoulder = SHOULDERS[direction]
    elbow = SIDE_ELBOWS[direction][index]
    grip = SIDE_GRIPS[direction][index]
    arm = Image.new('RGBA', (128, 128))
    draw = ImageDraw.Draw(arm)
    draw.line((shoulder, elbow, grip), fill='#17151b', width=10, joint='curve')
    draw.line((shoulder, elbow), fill='#d58c70', width=7, joint='curve')
    draw.line((elbow, grip), fill='#d58c70', width=6, joint='curve')
    draw.line((shoulder, elbow), fill='#f3b08b', width=3)
    draw.line((elbow, grip), fill='#f3b08b', width=2)
    hand = Image.new('RGBA', (128, 128))
    draw = ImageDraw.Draw(hand)
    x, y = grip
    draw.rectangle((x - 3, y - 3, x + 3, y + 3), fill='#17151b')
    draw.rectangle((x - 2, y - 2, x + 2, y + 2), fill='#e9a080')
    return arm, hand


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    PROOF.mkdir(parents=True, exist_ok=True)
    metadata = {'canvas': [128, 128], 'ground_anchor': [64, 120], 'world_scale': 0.5,
                'sampling': 'nearest', 'weapon_hand': 'right', 'attack_duration_ms': 450,
                'recovery_duration_ms': 200, 'contact_ms': 150, 'slash_duration_ms': 75,
                'facing': 'committed', 'source': 'source', 'directions': {}}
    sheet = Image.new('RGBA', (128 * 9, 128 * 4), '#c2b9aa')
    for row, direction in enumerate(DIRECTIONS):
        originals = {name: Image.open(SOURCE / f'{direction}-{name}.png').convert('RGBA') for name in LAYERS}
        direction_data = {}
        images = []
        sign = -1 if direction in ('south', 'west') else 1
        for action, indices in (('attack', range(6)), ('recovery', range(6, 9))):
            folder = OUT / action
            folder.mkdir(exist_ok=True)
            sheets = {name: Image.new('RGBA', (128 * len(indices), 128)) for name in (*LAYERS, 'composite')}
            frames = []
            for frame, index in enumerate(indices):
                angle = -ARM_ANGLES[index] * sign
                sword_angle = -SWORD_ANGLES[index] * sign
                center = SHOULDERS[direction]
                lean = LEAN[index] * (-1 if direction in ('south', 'west') else 1)
                layers = {name: image.copy() for name, image in originals.items()}
                layers['sword'] = rotate_sword(layers['sword'], GRIPS[direction], center, sword_angle, angle)
                for name in ('sword_arm', 'hand'):
                    layers[name] = layers[name].rotate(angle, Image.Resampling.NEAREST, center=center)
                layers['body'] = shift_body(layers['body'], direction, lean, STANCE[index])
                order = ORDERS[direction]
                if direction in SIDE_GRIPS and index < 8:
                    layers['sword'] = side_sword(originals['sword'], GRIPS[direction], SIDE_GRIPS[direction][index], sword_angle + angle)
                    layers['sword_arm'], layers['hand'] = side_arm(direction, index)
                    order = ('far_leg', 'near_leg', 'body', 'free_arm', 'sword', 'sword_arm', 'hand')
                for name in ('free_arm', 'sword_arm', 'hand', 'sword'):
                    layers[name] = move(layers[name], lean)
                composite = assemble(layers, order)
                images.append(composite)
                sheet.alpha_composite(composite, (128 * index, 128 * row))
                for name, layer in {**layers, 'composite': composite}.items():
                    sheets[name].alpha_composite(layer, (128 * frame, 0))
                grip = list(SIDE_GRIPS[direction][index]) if direction in SIDE_GRIPS and index < 8 else position(GRIPS[direction], center, angle)
                grip[0] += lean
                frames.append({'grip': grip, 'sword_pivot': grip, 'rotation_degrees': -(angle + sword_angle),
                               'torso_offset_x': lean,
                               'stance_spread': STANCE[index] if direction not in SIDE_GRIPS else 0,
                               'order': order})
            for name, layer_sheet in sheets.items():
                layer_sheet.save(folder / f'{direction}-{name}.png')
            direction_data[action] = {'frame_count': len(frames), 'duration_ms': 450 if action == 'attack' else 200,
                                      'sheets': {name: f'{action}/{direction}-{name}.png' for name in sheets},
                                      'frames': frames}
        metadata['directions'][direction] = direction_data
        playback = []
        for image in images:
            bg = Image.new('RGBA', (128, 128), '#c2b9aa')
            bg.alpha_composite(image)
            playback.append(bg.convert('RGB').resize((256, 256), Image.Resampling.NEAREST))
        playback[0].save(PROOF / f'{direction}.gif', save_all=True, append_images=playback[1:],
                         duration=[75] * 6 + [67, 66, 67], loop=0, disposal=2)
    (OUT / 'frames.json').write_text(json.dumps(metadata, indent=2) + '\n')
    sheet.resize((576, 256), Image.Resampling.NEAREST).save(PROOF / 'game-zoom.png')
    sheet.resize((2304, 1024), Image.Resampling.NEAREST).save(PROOF / 'enlarged.png')


if __name__ == '__main__':
    main()
