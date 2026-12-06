import json
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'assets/characters/player_design/staged_standing'
PROOF = ROOT / 'docs/img/jgt-172'


def proof_background():
    sheet = Image.new('RGBA', (512, 128), '#d2c9b8')
    draw = ImageDraw.Draw(sheet)
    for y in range(0, 128, 16):
        for x in range(0, 512, 16):
            if (x // 16 + y // 16) % 2:
                draw.rectangle((x, y, x + 15, y + 15), fill='#c0b6a4')
    draw.line((0, 120, 511, 120), fill='#a69a86')
    return sheet


def main():
    metadata = json.loads((OUT / 'frames.json').read_text())
    sheet = proof_background()
    PROOF.mkdir(parents=True, exist_ok=True)
    for index, (direction, pose) in enumerate(metadata['directions'].items()):
        composite = Image.new('RGBA', (128, 128))
        for name in pose['order']:
            path = pose['hand_mask'] if name == 'hand' else pose[name]
            composite.alpha_composite(Image.open(OUT / path).convert('RGBA'))
        composite.save(OUT / f'{direction}.png')
        sheet.alpha_composite(composite, (128 * index, 0))
    sheet.resize((256, 64), Image.Resampling.NEAREST).save(PROOF / 'game-zoom.png')
    sheet.resize((1024, 256), Image.Resampling.NEAREST).save(PROOF / 'enlarged.png')


if __name__ == '__main__':
    main()
