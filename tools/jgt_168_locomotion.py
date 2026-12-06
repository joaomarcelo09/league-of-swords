from pathlib import Path
import json

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'docs/img/jgt-168'
DIRECTIONS = ('north', 'east', 'south', 'west')
COLORS = {
    'edge': '#1c202b', 'pants': '#3c4553', 'shadow': '#303744',
    'light': '#525d6b', 'boot_edge': '#171c25', 'boot': '#35434f',
    'boot_shadow': '#28313b', 'boot_light': '#4b5965',
}
POSES = (
    ((-4, 0), (4, 0)),
    ((-4, 0), (2, 2)),
    ((-4, 0), (0, 4)),
    ((1, 0), (-2, 2)),
    ((4, 0), (-4, 0)),
    ((2, 2), (-4, 0)),
    ((0, 4), (-4, 0)),
    ((-2, 2), (1, 0)),
)


def draw_leg(draw, hip, foot, lift, direction, near):
    x, y = foot, 59 - lift
    edge = COLORS['edge']
    pants = COLORS['pants' if near else 'shadow']
    boot = COLORS['boot' if near else 'boot_shadow']
    knee = (hip + x) // 2
    draw.polygon([(hip - 3, 39), (hip + 3, 39), (knee + 3, 47),
                  (x + 3, y - 4), (x - 3, y - 4), (knee - 3, 47)], fill=edge)
    draw.polygon([(hip - 2, 40), (hip + 2, 40), (knee + 2, 47),
                  (x + 2, y - 5), (x - 2, y - 5), (knee - 2, 47)], fill=pants)
    toe = -2 if direction == 'west' else 2
    left = x - 3 + min(toe, 0)
    right = x + 3 + max(toe, 0)
    draw.polygon([(x - 3, y - 6), (x + 3, y - 6), (x + 3, y - 3),
                  (right, y - 2), (right, y), (left, y), (left, y - 2),
                  (x - 3, y - 3)], fill=COLORS['boot_edge'])
    draw.line((x - 2, y - 5, x + 2, y - 5), fill=COLORS['boot_light'])
    draw.line((left + 1, y - 2, right - 1, y - 2), fill=boot)


def idle(standing, direction, index):
    image = standing.copy()
    if index in (0, 4):
        return image
    draw = ImageDraw.Draw(image)
    x = 30 if direction in ('east', 'west') else 31
    shades = ('#303541', '#35404a', '#424956', '#35404a', '#303541')
    lengths = (1, 2, 3, 2, 1)
    draw.line((x, 31, x + lengths[index] - 1, 31), fill=shades[index])
    return image


def walk(standing, direction, index):
    if index == 0:
        return standing.copy()
    image = standing.copy()
    draw = ImageDraw.Draw(image)
    draw.rectangle((18, 40, 46, 59), fill=(0, 0, 0, 0))
    a, b = POSES[index]
    if direction in ('east', 'west'):
        if index >= 4:
            a, b = (
                ((-4, 0), (4, 0)),
                ((-2, 2), (4, 0)),
                ((0, 4), (4, 0)),
                ((2, 2), (-1, 0)),
            )[index - 4]
        sign = -1 if direction == 'west' else 1
        legs = [(32, 32 + b[0] * sign, b[1], False),
                (32, 32 + a[0] * sign, a[1], True)]
    else:
        legs = [(36, 36 + b[0] // 2, b[1], False),
                (28, 28 + a[0] // 2, a[1], True)]
    for hip, foot, lift, near in legs:
        draw_leg(draw, hip, foot, lift, direction, near)
    return image


def composite(body, frame, metadata, weapon, grip):
    position = tuple(frame['grip'][i] - metadata['weapon_pivot'][i] for i in (0, 1))
    image = Image.new('RGBA', (64, 64))
    for layer in frame['order']:
        if layer == 'body':
            image.alpha_composite(body)
        elif layer == 'sword':
            image.alpha_composite(weapon, position)
        else:
            image.alpha_composite(grip, position)
    return image


def contact(images, labels, scale=1, crop=None):
    cell = (64, 64) if crop is None else (crop[2] - crop[0], crop[3] - crop[1])
    result = Image.new('RGB', (len(images) * cell[0] * scale, (cell[1] + 12) * scale), '#777777')
    draw = ImageDraw.Draw(result)
    for i, image in enumerate(images):
        frame = image if crop is None else image.crop(crop)
        frame = frame.resize((cell[0] * scale, cell[1] * scale), Image.Resampling.NEAREST)
        result.paste(frame, (i * cell[0] * scale, 12 * scale), frame)
        draw.text((i * cell[0] * scale + 2, 1), labels[i], fill='white')
    return result


def save_gif(images, path, duration):
    frames = []
    for image in images:
        background = Image.new('RGBA', image.size, '#777777')
        background.alpha_composite(image)
        frames.append(background.convert('RGB'))
    frames[0].save(path, save_all=True, append_images=frames[1:], duration=duration,
                   loop=0, disposal=2, optimize=False)


def main():
    metadata = json.loads((ROOT / 'assets/characters/player_design/locomotion/frames.json').read_text())
    weapon = Image.open(ROOT / metadata['weapon']).convert('RGBA')
    grip = Image.open(ROOT / metadata['grip_mask']).convert('RGBA')
    walks = {}
    transitions = {}
    for direction in DIRECTIONS:
        standing = Image.open(ROOT / f'docs/img/jgt-167/standing/{direction}.png').convert('RGBA')
        for action, count, duration in (('idle', 5, 240), ('walk', 8, 100)):
            (OUT / action).mkdir(parents=True, exist_ok=True)
            sheet = Image.new('RGBA', (64 * count, 64))
            previews = []
            for index in range(count):
                body = idle(standing, direction, index) if action == 'idle' else walk(standing, direction, index)
                sheet.alpha_composite(body, (64 * index, 0))
                frame = metadata['directions'][direction][action]['frames'][index]
                previews.append(composite(body, frame, metadata, weapon, grip))
            sheet.save(OUT / action / f'{direction}.png')
            labels = [str(i) for i in range(count)]
            save_gif(previews, OUT / f'{action}-{direction}.gif', duration)
            contact(previews, labels).save(OUT / f'{action}-{direction}-native.png')
            contact(previews, labels, 3).save(OUT / f'{action}-{direction}-contact.png')
            contact(previews, labels, 4, (16, 24, 48, 50)).save(OUT / f'{action}-{direction}-grips.png')
            if action == 'idle':
                transitions[direction] = [composite(standing, metadata['directions'][direction]['idle']['frames'][0], metadata, weapon, grip), previews[0]]
            else:
                walks[direction] = previews
                transitions[direction].append(previews[0])
                contact(transitions[direction], ('stand', 'idle 0', 'walk 0'), 3).save(OUT / f'transition-{direction}.png')
    turns = [walks[DIRECTIONS[(i // 5) % 4]][i % 8] for i in range(40)]
    save_gif(turns, OUT / 'walk-turns.gif', 100)
    labels = [f'{DIRECTIONS[(i // 5) % 4]} {i % 8}' for i in range(40)]
    contact(turns, labels).save(OUT / 'walk-turns-native.png')


if __name__ == '__main__':
    main()
