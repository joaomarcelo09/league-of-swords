import json
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'assets/characters/player_design/staged_action/source'
OUT = ROOT / 'assets/characters/player_design/staged_death'
PROOF = ROOT / 'docs/img/jgt-175'
DIRECTIONS = ('south', 'north', 'east', 'west')
LAYERS = ('far_leg', 'near_leg', 'body', 'free_arm', 'sword', 'sword_arm', 'hand')


def assemble(layers, order):
    image = Image.new('RGBA', (128, 128))
    for name in order:
        image.alpha_composite(layers[name])
    return image


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    PROOF.mkdir(parents=True, exist_ok=True)
    locomotion = json.loads((ROOT / 'assets/characters/player_design/staged_locomotion/frames.json').read_text())
    metadata = {'canvas': [128, 128], 'ground_anchor': [64, 120], 'world_scale': 0.5,
                'sampling': 'nearest', 'weapon_hand': 'right', 'source': '../staged_action/source',
                'directions': {}}
    sheet = Image.new('RGBA', (128 * 4, 128), '#c2b9aa')
    transitions = Image.new('RGBA', (128 * 5, 128 * 4), '#c2b9aa')
    for index, direction in enumerate(DIRECTIONS):
        source_pose = locomotion['directions'][direction]['idle']['frames'][0]
        order = source_pose['order']
        layers = {name: Image.open(SOURCE / f'{direction}-{name}.png').convert('RGBA').transpose(Image.Transpose.ROTATE_270) for name in LAYERS}
        x, y = source_pose['grip']
        rotated_grip = (127 - y, x)
        sword_angle = 0 if direction in ('south', 'west') else -90
        layers['sword'] = layers['sword'].rotate(sword_angle, Image.Resampling.NEAREST, center=rotated_grip)
        bounds = assemble(layers, order).getbbox()
        dx = (128 - (bounds[2] - bounds[0])) // 2 - bounds[0]
        dy = 120 - bounds[3]
        shifted = {}
        for name, image in layers.items():
            shifted[name] = Image.new('RGBA', (128, 128))
            shifted[name].alpha_composite(image, (dx, dy))
            shifted[name].save(OUT / f'{direction}-{name}.png')
        composite = assemble(shifted, order)
        composite.save(OUT / f'{direction}-composite.png')
        sheet.alpha_composite(composite, (index * 128, 0))
        for column, (group, action, frame) in enumerate((('locomotion', 'walk', 4), ('action', 'attack', 3), ('action', 'recovery', 0), ('locomotion', 'idle', 0))):
            path = ROOT / f'assets/characters/player_design/staged_{group}/{action}/{direction}-composite.png'
            source = Image.open(path).convert('RGBA').crop((frame * 128, 0, (frame + 1) * 128, 128))
            transitions.alpha_composite(source, (column * 128, index * 128))
        transitions.alpha_composite(composite, (512, index * 128))
        x, y = source_pose['grip']
        grip = [127 - y + dx, x + dy]
        metadata['directions'][direction] = {
            'grip': grip, 'sword_pivot': grip, 'rotation_degrees': 90 - sword_angle,
            'order': order, 'layers': {name: f'{direction}-{name}.png' for name in LAYERS},
            'composite': f'{direction}-composite.png'}
    (OUT / 'frames.json').write_text(json.dumps(metadata, indent=2) + '\n')
    sheet.resize((1024, 256), Image.Resampling.NEAREST).save(PROOF / 'death-contact.png')
    sheet.resize((256, 64), Image.Resampling.NEAREST).save(PROOF / 'game-zoom.png')
    transitions.save(PROOF / 'transition-contact.png')


if __name__ == '__main__':
    main()
