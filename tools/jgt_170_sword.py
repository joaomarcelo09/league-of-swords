from pathlib import Path

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'docs/img/jgt-170'
DIRECTIONS = ('north', 'south', 'east', 'west')
INK = '#101218'
METAL = '#252a30'
EDGE = '#383e43'
GRIP = '#1a1c21'
PIVOT = (32, 35)
HANDS = {'north': (41, 38), 'south': (22, 38), 'east': (31, 38), 'west': (33, 38)}


def source():
    image = Image.new('RGBA', (64, 64))
    draw = ImageDraw.Draw(image)
    draw.rectangle((31, 30, 33, 30), fill=INK)
    draw.rectangle((31, 31, 33, 34), fill=GRIP)
    draw.line((31, 31, 31, 34), fill=METAL)
    draw.rectangle((30, 35, 34, 36), fill=INK)
    draw.line((31, 35, 33, 35), fill=METAL)
    draw.polygon([(31, 37), (33, 37), (33, 50), (31, 52)], fill=INK)
    draw.line((31, 37, 31, 51), fill=EDGE)
    draw.line((32, 37, 32, 50), fill=METAL)
    return image


def ready():
    image = Image.new('RGBA', (64, 64))
    draw = ImageDraw.Draw(image)
    for step in range(-3, 1):
        x, y = PIVOT[0] + step, PIVOT[1] + step
        draw.point((x, y), fill=GRIP)
        draw.point((x + 1, y), fill=INK)
    draw.point((29, 32), fill=METAL)
    draw.line((31, 37, 35, 33), fill=INK, width=1)
    draw.point((33, 35), fill=METAL)
    for step in range(2, 13):
        x, y = PIVOT[0] + step, PIVOT[1] + step
        draw.point((x - 1, y), fill=EDGE)
        draw.point((x, y), fill=METAL)
        draw.point((x + 1, y), fill=INK)
    draw.point((44, 47), fill=INK)
    draw.point((45, 48), fill=INK)
    return image


def composite(direction, weapon):
    body = Image.open(ROOT / f'docs/img/jgt-167/standing/{direction}.png').convert('RGBA')
    right = direction in ('north', 'east')
    sword = weapon if right else weapon.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    pivot_x = PIVOT[0] if right else 63 - PIVOT[0]
    hand = HANDS[direction]
    position = (hand[0] - pivot_x, hand[1] - PIVOT[1])
    image = Image.new('RGBA', (64, 64))
    if direction == 'west':
        image.alpha_composite(sword, position)
        image.alpha_composite(body)
    else:
        image.alpha_composite(body)
        image.alpha_composite(sword, position)
        for x in range(hand[0] - 2, hand[0] + 3):
            for y in range(hand[1] - 2, hand[1] + 2):
                color = body.getpixel((x, y))
                if color[3] and color[0] > 140 and color[0] > color[1] * 1.25:
                    image.putpixel((x, y), color)
    return image


def contact(images, scale=1, crop=None, labels=DIRECTIONS):
    box = crop or (0, 0, 64, 64)
    width, height = box[2] - box[0], box[3] - box[1]
    result = Image.new('RGB', (len(images) * width * scale, (height + 12) * scale), '#777777')
    draw = ImageDraw.Draw(result)
    for index, (direction, image) in enumerate(zip(labels, images)):
        frame = image.crop(box).resize((width * scale, height * scale), Image.Resampling.NEAREST)
        result.paste(frame, (index * width * scale, 12 * scale), frame)
        draw.text((index * width * scale + 2, 1), direction, fill='white')
    return result


def measurement(image):
    proof = Image.new('RGB', (400, 112), '#777777')
    draw = ImageDraw.Draw(proof)
    proof.paste(image, (12, 32), image)
    enlarged = image.resize((128, 128), Image.Resampling.NEAREST).crop((52, 56, 72, 108))
    proof.paste(enlarged, (90, 32), enlarged)
    draw.text((12, 8), 'SOURCE: NATIVE', fill='white')
    draw.text((105, 8), '2X', fill='white')
    draw.text((130, 30), 'Pommel y=30 to tip y=52', fill='white')
    draw.text((130, 45), '23 pixels / 54 pixels = 42.6%', fill='white')
    draw.text((130, 60), 'Inclusive source-axis pixel span', fill='white')
    return proof


def main():
    (OUT / 'standing').mkdir(parents=True, exist_ok=True)
    source_image = source()
    source_image.save(OUT / 'sword-source.png')
    measurement(source_image).save(OUT / 'measurement-native.png')
    weapon = ready()
    weapon.save(OUT / 'sword-ready.png')
    images = []
    for direction in DIRECTIONS:
        image = composite(direction, weapon)
        image.save(OUT / 'standing' / f'{direction}.png')
        images.append(image)
    contact(images).save(OUT / 'standing-native.png')
    contact(images, 4).save(OUT / 'standing-4x.png')
    contact(images, 6, (16, 28, 48, 50)).save(OUT / 'grips-6x.png')
    contact([images[3]], 8, (20, 30, 45, 57), ('west',)).save(OUT / 'west-occlusion-8x.png')


if __name__ == '__main__':
    main()
