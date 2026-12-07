import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'assets/characters/player_design'
OUTPUT = ROOT / 'docs/img/jgt-175/runtime-data.js'


def main():
    data = {name: json.loads((ASSETS / name / 'frames.json').read_text())
            for name in ('locomotion', 'action')}
    OUTPUT.write_text('const runtimeData = ' + json.dumps(data, separators=(',', ':')) + ';\n')


if __name__ == '__main__':
    main()
