import argparse
from collections import Counter
from hashlib import sha512
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import zipfile

from verify_jgt19 import check_engine_log, check_log_context, read_raw_gut
from verify_jgt20 import check_historical

BASE = '52bccfc5a52c88d407e9aad23645ef942d7de888'
HISTORICAL = 'd6c35091de2473493810d9ab2ab4d6ae7a2be3c3'
SUITES = ('floor1_ruin', 'zone_view', 'world_transitions', 'world_travel_flow', 'game_glue', 'full')
FOCUSED = SUITES[:4]
ADDED = {('test/unit/test_floor1_ruin.gd', 'test_ruin_sources_and_return_cue_in_both_atlas_modes'),
         ('test/unit/test_world_travel_flow.gd', 'test_guardian_return_cue_preserves_real_door_travel')}
STRENGTHENED = {('test/unit/test_floor1_ruin.gd', name) for name in (
    'test_guardian_room_masonry_preserves_geometry_and_entry',
    'test_entrance_art_is_grounded_on_the_existing_walkable_door',
    'test_ruin_visual_layers_align_and_clear_on_reload',
    'test_ruin_southern_stairs_open_onto_terrain')}
STRENGTHENED |= {('test/unit/test_world_transitions.gd', 'test_real_world_json_transitions_are_valid_and_walkable'),
                 ('test/unit/test_game_glue.gd', 'test_main_view_integration')}
DRIVERS = ('tools/capture_jgt11.gd', 'tools/capture_jgt11.gd.uid', 'tools/capture_jgt25.gd',
           'tools/capture_jgt25.gd.uid')


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def git(tree, *args):
    return subprocess.check_output(['git', '-C', str(tree), *args], text=True).strip()


def stage(tree, project, candidate, archive):
    project.mkdir(parents=True)
    paths = subprocess.check_output(['git', '-C', str(tree), 'ls-files', '-z', '--',
                                     'assets', 'data', 'src', 'scenes', 'test', 'addons',
                                     'project.godot', '.gutconfig.json']).split(b'\0')
    for raw in filter(None, paths):
        relative = Path(os.fsdecode(raw))
        require(not any(part.lower().startswith(('.env', 'credentials', 'id_rsa')) or
                        part.lower() in ('.npmrc', '.pypirc') for part in relative.parts) and
                relative.suffix.lower() not in ('.pem', '.key', '.p12'),
                f'Sensitive path excluded: {relative}')
        source = tree / relative
        require(source.is_file() and not source.is_symlink(), f'Missing project input: {source}')
        if relative.suffix.lower() in ('.png', '.wav', '.ogg', '.mp3', '.aseprite'):
            with source.open('rb') as stream:
                require(not stream.read(64).startswith(b'version https://git-lfs.github.com/spec/v1'),
                        f'Hydrate LFS input: {source}')
        destination = project / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, destination)
    for relative in ('tools/godot', 'tools/godot-version.txt', 'tools/test.sh', *DRIVERS):
        source = candidate / relative
        target = project / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
    (project / 'tools/godot').chmod(0o700)
    (project / 'tools/test.sh').chmod(0o700)
    pin = (project / 'tools/godot-version.txt').read_text()
    version = re.search(r'^GODOT_VERSION=(.+)$', pin, re.M)
    digest = re.search(r'^GODOT_SHA512=([0-9a-f]{128})$', pin, re.M)
    require(version and version[1] == '4.7.2-stable' and digest, 'Unexpected Godot pin')
    require(sha512(archive.read_bytes()).hexdigest() == digest[1], 'Godot archive does not match pinned SHA512')
    target = project / '.tools/godot' / f'Godot_v{version[1]}_linux.x86_64'
    target.parent.mkdir(parents=True)
    with zipfile.ZipFile(archive) as bundle:
        name = f'Godot_v{version[1]}_linux.x86_64'
        require(bundle.namelist() == [name], 'Unexpected Godot archive contents')
        with bundle.open(name) as source, target.open('wb') as destination:
            shutil.copyfileobj(source, destination)
    target.chmod(0o700)


def invoke(project, run, output, command, log):
    env = os.environ.copy()
    for name, part in (('XDG_DATA_HOME', 'user'), ('XDG_CONFIG_HOME', 'config'), ('XDG_CACHE_HOME', 'cache')):
        path = run / part
        path.mkdir(parents=True, exist_ok=True)
        env[name] = str(path)
    with log.open('wb') as stream:
        return subprocess.run(command, cwd=project, env=env, stdout=stream, stderr=subprocess.STDOUT).returncode


def import_project(project, run, evidence, name):
    log = evidence / f'{name}-import.log'
    status = invoke(project, run, evidence, ['tools/godot', '--headless', '--audio-driver', 'Dummy', '--import'], log)
    require(status == 0, f'Import failed: {log}')
    check_engine_log(log)


def run_tests(project, run, evidence, revision):
    suites = ('full',) if revision == 'historical' else SUITES
    for suite in suites:
        prefix = evidence / 'historical/full' if revision == 'historical' else evidence / f'{revision}-{suite}'
        prefix.parent.mkdir(parents=True, exist_ok=True)
        command = ['tools/test.sh', '' if suite == 'full' else suite, '--audio-driver', 'Dummy',
                   '-gdisable_colors', f'-gjunit_xml_file={prefix}.xml']
        status = invoke(project, run, evidence, command, prefix.with_suffix('.log'))
        prefix.with_suffix('.exit').write_text(f'{status}\n')


def compare_tests(evidence):
    focused = 0
    for suite in SUITES:
        before = read_raw_gut(evidence / f'before-{suite}')
        after = read_raw_gut(evidence / f'after-{suite}')
        additions = {case for case in ADDED if suite == 'full' or case[0] == f'test/unit/test_{suite}.gd'}
        require(after[0].keys() == before[0].keys() | additions, f'{suite}: test identities changed')
        for identity, previous in before[0].items():
            current = after[0][identity]
            require(current[0] == previous[0], f'{suite}: status changed for {identity}')
            if identity in STRENGTHENED:
                require(current[1] >= previous[1] > 0, f'{suite}: assertions weakened for {identity}')
            else:
                require(current[1] == previous[1], f'{suite}: assertion count changed for {identity}')
        for identity in additions:
            require(after[0][identity][0] == 'pass' and after[0][identity][1] > 0, f'{suite}: added case failed: {identity}')
        require(before[1:4] == after[1:4], f'{suite}: failure, warning or diagnostic changed')
        check_log_context(suite, before[4:], after[4:])
        if suite in FOCUSED:
            require(not before[1], f'{suite}: baseline focused failure')
            focused += len(before[0])
        if suite == 'full':
            require((len(before[0]), sum(before[1].values())) == (1279, 22), 'Unexpected 1257/1279 baseline')
            check_historical(evidence / 'historical', before[0], before[1], before[4:])
    require(focused == 76, 'Unexpected focused baseline count')


def compare_captures(evidence):
    for mode in ('configured', 'fallback'):
        traces = []
        for revision in ('before', 'after'):
            folder = evidence / f'{revision}-{mode}'
            trace = json.loads((folder / 'trace.json').read_text())
            require(trace['size'] == [1280, 720] and trace['tick_hz'] == 30, 'Wrong capture dimensions or tick rate')
            require({frame['site'] for frame in trace['frames']} == {'approach', 'entrance', 'room', 'return'}, 'Missing capture sequence')
            for frame in trace['frames']:
                require(frame['zoom'] == 1.0 and (folder / frame['image']).is_file(), f'Missing frame {frame}')
            traces.append(trace)
        require(traces[0] == traces[1], f'{mode}: camera, tick, pose or position mismatch')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('baseline', type=Path)
    parser.add_argument('candidate', type=Path)
    parser.add_argument('historical', type=Path)
    parser.add_argument('godot_archive', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    before, after, historical, archive = (p.resolve(strict=True) for p in
                                          (args.baseline, args.candidate, args.historical, args.godot_archive))
    evidence = args.output.resolve()
    require(all(evidence != tree and tree not in evidence.parents for tree in (before, after, historical)), 'Output must be outside checkouts')
    require(git(before, 'rev-parse', 'HEAD') == BASE, 'Wrong current baseline')
    ancestry = subprocess.run(['git', '-C', str(after), 'merge-base', '--is-ancestor', BASE, 'HEAD'])
    require(ancestry.returncode == 0, 'Candidate does not descend from current baseline')
    require(git(historical, 'rev-parse', 'HEAD') == HISTORICAL, 'Wrong historical baseline')
    require(not git(before, 'status', '--porcelain', '--untracked-files=no'), 'Baseline checkout has changes')
    require(not git(historical, 'status', '--porcelain', '--untracked-files=no'), 'Historical checkout has changes')
    evidence.mkdir(parents=True, exist_ok=False)
    (evidence / 'historical').mkdir()
    (evidence / 'historical/revision.sha').write_text(HISTORICAL + '\n')
    for revision, tree in (('before', before), ('after', after), ('historical', historical)):
        run = evidence / 'staging' / revision
        project = run / 'project'
        stage(tree, project, after, archive)
        import_project(project, run, evidence, revision)
        run_tests(project, run, evidence, revision)
    compare_tests(evidence)
    for revision, tree in (('before', before), ('after', after)):
        for mode in ('configured', 'fallback'):
            name = f'{revision}-{mode}'
            run = evidence / 'staging' / name
            project = run / 'project'
            stage(tree, project, after, archive)
            if mode == 'fallback':
                path = project / 'data/tilesets/floor1.json'
                data = json.loads(path.read_text())
                data['atlas'] = 'res://assets/tiles/world_tiles.png'
                path.write_text(json.dumps(data, indent=2) + '\n')
            destination = evidence / name
            destination.mkdir()
            import_project(project, run, evidence, name)
            log = evidence / f'{name}.log'
            command = ['xvfb-run', '-a', '-s', '-screen 0 1600x900x24', 'tools/godot', '--audio-driver', 'Dummy',
                       '--rendering-method', 'gl_compatibility', '--rendering-driver', 'opengl3', '--resolution', '1280x720',
                       '--fixed-fps', '30', '--script', 'res://tools/capture_jgt25.gd', '--', str(destination), mode, revision]
            status = invoke(project, run, evidence, command, log)
            require(status == 0, f'Capture failed: {log}')
            check_engine_log(log, native=True)
    compare_captures(evidence)
    print('Paired tests, diagnostics and capture traces match; inspect captured images for visual quality.')


if __name__ == '__main__':
    main()
