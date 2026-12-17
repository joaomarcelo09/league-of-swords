import json
from pathlib import Path
import shutil
import sys

from PIL import Image, ImageChops

from verify_jgt16 import git, regular, require_ancestor, separate
from verify_jgt19 import check_engine_log, check_log_context, read_raw_gut
from verify_jgt20 import check_historical
from verify_jgt22 import copy_project, execute
from verify_jgt13 import record_hashes
from verify_jgt9 import check

BASE = '8fc2eb6e9865173ab6b78cb1ed3b0edd755f7462'
HISTORY = 'd6c35091de2473493810d9ab2ab4d6ae7a2be3c3'
PROJECT = Path(__file__).resolve().parents[1]
DRIVER = Path('tools/capture_jgt23.gd')
SUITES = ('orrin_workshop', 'apothecary_house', 'watchkeeper_house', 'cartographer_house', 'floor1_shops', 'world_travel_flow')
ADDED = {('test/unit/test_floor1_shops.gd', name) for name in (
    'test_profession_cues_and_rebuild_on_both_atlases',
    'test_tavi_sign_preserves_the_original_wall_selector',
    'test_all_profession_selectors_have_exact_indices',
)}



def stage(before, after, historical, scratch):
    separate(scratch, before, after, historical, PROJECT)
    check(git(before, 'rev-parse', 'HEAD') == BASE, 'Wrong base revision')
    check(git(historical, 'rev-parse', 'HEAD') == HISTORY, 'Wrong historical revision')
    for tree in (before, historical):
        check(not git(tree, 'status', '--porcelain', '--untracked-files=no'), 'Dirty baseline')
    require_ancestor(BASE, after)
    scratch.mkdir(parents=True)
    for revision, tree in (('before', before), ('after', after), ('historical', historical)):
        project = scratch / revision / 'project'
        copy_project(tree, project)
        if revision != 'historical':
            shutil.copyfile(regular(after, DRIVER), project / DRIVER)
        if revision == 'after':
            target = Path('assets/tiles/tavi_cues.svg')
            shutil.copyfile(regular(after, target), project / target)
        (scratch / f'{revision}.sha').write_text(git(tree, 'rev-parse', 'HEAD') + '\n')
        record_hashes(project, scratch / f'{revision}-inputs.sha256')
        if revision != 'historical':
            fallback = scratch / revision / 'fallback'
            shutil.copytree(project, fallback)
            tileset = fallback / 'data/tilesets/floor1.json'
            data = json.loads(tileset.read_text())
            data['atlas'] = 'res://assets/tiles/world_tiles.png'
            tileset.write_text(json.dumps(data, indent=2) + '\n')
            record_hashes(fallback, scratch / f'{revision}-fallback-inputs.sha256')


def imports(scratch, evidence):
    separate(evidence, scratch, PROJECT)
    evidence.mkdir(parents=True)
    for revision in ('before', 'after', 'historical'):
        modes = ('project', 'fallback') if revision != 'historical' else ('project',)
        for mode in modes:
            prefix = evidence / f'{revision}-{mode}'
            check(execute(['tools/godot', '--headless', '--audio-driver', 'Dummy', '--import'], scratch / revision / mode, prefix, 600) == 0, f'{revision}-{mode}: import failed')
            check_engine_log(prefix.with_suffix('.log'))



def capture(scratch, evidence):
    separate(evidence, scratch, PROJECT)
    evidence.mkdir(parents=True)
    for revision in ('before', 'after'):
        for mode in ('project', 'fallback'):
            name = f'{revision}-{mode}'
            folder = evidence / name
            folder.mkdir()
            command = ['xvfb-run', '-a', '-s', '-screen 0 1600x900x24', 'tools/godot', '--audio-driver', 'Dummy', '--rendering-method', 'gl_compatibility', '--rendering-driver', 'opengl3', '--resolution', '1280x720', '--fixed-fps', '30', '--script', f'res://{DRIVER}', '--', str(folder), revision, '--character-128']
            prefix = evidence / name
            check(execute(command, scratch / revision / mode, prefix, 1200) == 0, f'{name}: capture failed')
            check_engine_log(prefix.with_suffix('.log'), native=True)


def compare_captures(evidence):
    for mode in ('project', 'fallback'):
        traces = [json.loads(regular(evidence / f'{rev}-{mode}', Path('trace.json')).read_text()) for rev in ('before', 'after')]
        for trace in traces:
            check(trace['size'] == [1280, 720] and trace['tick_hz'] == 30, 'Incorrect capture settings')
            for frame in trace['frames']:
                frame.pop('rendered_weapon')
        check(traces[0] == traces[1], f'{mode}: camera, player, pose, tick or state differs')
        names = {frame['image'] for frame in traces[0]['frames']}
        for room in ('tavi_house', 'orrin_workshop', 'apothecary_house', 'watchkeeper_house', 'cartographer_house'):
            for suffix in ('outside', 'entry', 'merchant', 'returned'):
                check(f'{room}-{suffix}.png' in names, f'Missing {room}-{suffix}')
        for room in ('watchkeeper_house', 'cartographer_house'):
            check(f'{room}-read.png' in names, f'Missing {room} interaction')
        for frame in traces[0]['frames']:
            images = [Image.open(regular(evidence / f'{rev}-{mode}', Path(frame['image']))).convert('RGBA') for rev in ('before', 'after')]
            check(all(image.size == (1280, 720) for image in images), 'Unexpected image size')
            if frame['image'].endswith(('-outside.png', '-entry.png')):
                check(ImageChops.difference(images[0].convert('RGB'), images[1].convert('RGB')).getbbox() is not None, f"No visual change: {frame['image']}")



def gut(scratch, evidence):
    separate(evidence, scratch, PROJECT)
    evidence.mkdir(parents=True)
    for revision in ('before', 'after', 'historical'):
        folder = evidence / 'historical' if revision == 'historical' else evidence
        folder.mkdir(exist_ok=True)
        if revision == 'historical':
            shutil.copyfile(regular(scratch, Path('historical.sha')), folder / 'revision.sha')
        for suite in (('full',) if revision == 'historical' else (*SUITES, 'full')):
            prefix = folder / ('full' if revision == 'historical' else f'{revision}-{suite}')
            selector = '' if suite == 'full' else f'test_{suite}.gd'
            execute(['bash', 'tools/test.sh', selector, '--audio-driver', 'Dummy', '-gdisable_colors', f'-gjunit_xml_file={prefix.with_suffix(".xml")}'], scratch / revision / 'project', prefix, 1200)


def compare_gut(evidence, scratch):
    check(regular(scratch, Path('before.sha')).read_text().strip() == BASE, 'Wrong GUT base')
    for suite in (*SUITES, 'full'):
        base, failures, diagnostics, markers, *context = read_raw_gut(evidence / f'before-{suite}')
        actual, new_failures, new_diagnostics, new_markers, *new_context = read_raw_gut(evidence / f'after-{suite}')
        added = ADDED if suite in ('floor1_shops', 'full') else set()
        check(actual.keys() == base.keys() | added, f'{suite}: changed test identities')
        for case, result in base.items():
            check(actual[case] == result, f'{suite}: changed result or assertion count {case}')
        check(all(actual[case][0] == 'pass' and actual[case][1] > 0 for case in added), f'{suite}: added test failed')
        check(failures == new_failures and diagnostics == new_diagnostics and markers == new_markers, f'{suite}: failures or diagnostics changed')
        check_log_context(suite, context, new_context)
        if suite == 'full':
            check((len(base), sum(failures.values())) == (1274, 22), 'Wrong merged baseline totals')
            check_historical(evidence / 'historical', base, failures, context)


if __name__ == '__main__':
    action, *args = sys.argv[1:]
    actions = {'stage': (stage, 4), 'import': (imports, 2), 'capture': (capture, 2), 'compare-captures': (compare_captures, 1), 'gut': (gut, 2), 'compare-gut': (compare_gut, 2)}
    check(action in actions and len(args) == actions[action][1], 'Invalid action or arguments')
    actions[action][0](*(Path(arg).resolve() for arg in args))
