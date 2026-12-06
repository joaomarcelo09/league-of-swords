from pathlib import Path
import json

from PIL import Image, ImageChops, ImageDraw

from jgt_168_locomotion import DIRECTIONS, contact, walk


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'docs/img/jgt-169'
ASSETS = ROOT / 'assets/characters/player_design'


def pose(standing, direction, index, hand):
    step = (1, 2, 4, 5, 3, 1)[index]
    image = walk(standing, direction, step)
    offset = (-2, -3, 2, 3, 2, 1)[index]
    if direction == 'west':
        offset = -offset
    upper = standing.crop((0, 0, 64, 40))
    image.paste((0, 0, 0, 0), (0, 0, 64, 40))
    image.alpha_composite(upper, (offset, 0))
    draw = ImageDraw.Draw(image)
    if direction == 'south':
        draw.rectangle((18 + offset, 27, 23 + offset, 40), fill=(0, 0, 0, 0))
        shoulder = (25 + offset, 28)
    elif direction == 'north':
        draw.rectangle((40 + offset, 27, 45 + offset, 40), fill=(0, 0, 0, 0))
        shoulder = (39 + offset, 28)
    else:
        shoulder = (30 + offset, 29)
    elbow = ((shoulder[0] + hand[0]) // 2, (shoulder[1] + hand[1]) // 2 + 2)
    draw.line((shoulder, elbow, tuple(hand)), fill='#171a23', width=7)
    draw.line((shoulder, elbow), fill='#303541', width=5)
    draw.line((elbow, tuple(hand)), fill='#c8896a', width=4)
    draw.rectangle((hand[0] - 1, hand[1] - 1, hand[0] + 1, hand[1] + 1), fill='#e5a780')
    return image


def recovery(standing, direction, index, hand):
    if index == 2:
        return standing.copy()
    return pose(standing, direction, 5 if index == 0 else 0, hand)


def death(standing, direction):
    angle = 90 if direction in ('south', 'east') else -90
    rotated = standing.rotate(angle, resample=Image.Resampling.NEAREST, expand=True)
    cropped = rotated.crop(rotated.getbbox())
    image = Image.new('RGBA', (64, 64))
    image.alpha_composite(cropped, ((64 - cropped.width) // 2, 60 - cropped.height))
    return image


def composite(body, frame, metadata, weapon, grip):
    image = Image.new('RGBA', (64, 64))
    x, y = frame['grip']
    layers = {'body': body}
    for name, asset in (('sword', weapon), ('grip', grip)):
        layers[name] = asset.rotate(-frame['rotation_degrees'], resample=Image.Resampling.NEAREST,
                                    center=tuple(metadata['weapon_pivot']),
                                    translate=(x - metadata['weapon_pivot'][0], y - metadata['weapon_pivot'][1]))
    for layer in frame['order']:
        image.alpha_composite(layers[layer])
    return image


def preview(images, durations, path):
    frames = []
    for image in images:
        background = Image.new('RGBA', (64, 64), '#777777')
        background.alpha_composite(image)
        frames.append(background.convert('RGB'))
    frames[0].save(path, save_all=True, append_images=frames[1:], duration=durations,
                   loop=0, disposal=2, optimize=False)


def main():
    metadata = json.loads((ASSETS / 'action/frames.json').read_text())
    locomotion = json.loads((ASSETS / 'locomotion/frames.json').read_text())
    weapon = Image.open(ROOT / metadata['weapon']).convert('RGBA')
    grip = Image.open(ROOT / metadata['grip_mask']).convert('RGBA')
    for direction in DIRECTIONS:
        standing = Image.open(ROOT / f'docs/img/jgt-167/standing/{direction}.png').convert('RGBA')
        frames = {
            'attack': [pose(standing, direction, i, metadata['directions'][direction]['attack']['frames'][i]['grip']) for i in range(6)],
            'recovery': [recovery(standing, direction, i, metadata['directions'][direction]['recovery']['frames'][i]['grip']) for i in range(3)],
            'death': [death(standing, direction)],
        }
        compositions = {}
        for action, bodies in frames.items():
            (OUT / action).mkdir(parents=True, exist_ok=True)
            sheet = Image.new('RGBA', (64 * len(bodies), 64))
            compositions[action] = []
            for index, body in enumerate(bodies):
                sheet.alpha_composite(body, (64 * index, 0))
                entry = metadata['directions'][direction][action]['frames'][index]
                compositions[action].append(composite(body, entry, metadata, weapon, grip))
            sheet.save(OUT / action / f'{direction}.png')
        idle_frame = locomotion['directions'][direction]['idle']['frames'][0]
        idle = composite(standing, idle_frame, locomotion, weapon, grip)
        cue = ImageChops.multiply(idle, Image.new('RGBA', (64, 64), (140, 217, 255, 255)))
        slash = Image.open(ROOT / metadata['directions'][direction]['slash']['image']).convert('RGBA')
        hit = [frame.copy() for frame in compositions['attack']]
        hit[2].alpha_composite(slash)
        tail = compositions['recovery'] + [idle, compositions['recovery'][0], idle, cue, idle, compositions['death'][0]]
        durations = [70, 80, 70, 80, 70, 80, 70, 60, 70, 240, 120, 120, 120, 240, 800]
        for name, attack in (('hit', hit), ('whiff', compositions['attack'])):
            preview(attack + tail, durations, OUT / f'{name}-{direction}.gif')
        labels = [f'a{i}' for i in range(6)] + [f'r{i}' for i in range(3)] + ['idle', 'hurt', 'cue', 'death']
        images = compositions['attack'] + compositions['recovery'] + [idle, compositions['recovery'][0], cue, compositions['death'][0]]
        contact(images, labels, 3).save(OUT / f'poses-{direction}.png')


if __name__ == '__main__':
    main()
