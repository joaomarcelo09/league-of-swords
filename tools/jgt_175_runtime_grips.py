import json
from pathlib import Path

from PIL import Image

from jgt_169_action import pose, recovery

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'assets/characters/player_design'


def main():
    metadata = json.loads((ASSETS / 'action/frames.json').read_text())
    standing = Image.open(ASSETS / 'standing/west.png').convert('RGBA')
    for action in ('attack', 'recovery'):
        frames = metadata['directions']['west'][action]['frames']
        sheet = Image.new('RGBA', (64 * len(frames), 64))
        for index, frame in enumerate(frames):
            if action == 'attack':
                body = pose(standing, 'west', index, frame['grip'])
            else:
                body = recovery(standing, 'west', index, frame['grip'])
            sheet.alpha_composite(body, (64 * index, 0))
        sheet.save(ASSETS / f'action/{action}/west.png')


if __name__ == '__main__':
    main()
