import argparse
from collections import Counter
import json
from pathlib import Path
import shutil
import subprocess
import sys

from PIL import Image, ImageChops

from gen_jgt16 import MANIFESTS, OUT
from verify_jgt7 import DIAGNOSTICS, MARKERS
from verify_jgt9 import check, read_gut
from verify_jgt10 import assert_markers, scoped_logs, stage_jgt10
from verify_jgt13 import record_hashes, run


BASE = "6399c73f885142b42a2d44c90f0e7926ac699f7a"
TOOLS = Path(__file__).resolve().parent
DRIVER = Path("tools/capture_jgt16.gd")
ASSETS = tuple(OUT / group / (slot + ".png") for group in MANIFESTS for slot in ("tee", "pants"))
SIZE = (1280, 720)
PNG = b"\x89PNG\r\n\x1a\n"
SUITES = ("wayfarer_outfit", "player_outfit", "player_design_candidate", "game_glue", "full")
ADDED = {
    "wayfarer_outfit": ("test_tavi_wayfarer_art_persists_on_reentry_and_continue",),
    "player_design_candidate": ("test_wayfarer_clothing_covers_all_candidate_poses",
                                "test_wayfarer_invalid_slot_keeps_current_pose_and_can_recover"),
}
STRENGTHENED = {
    ("test/unit/test_player_outfit.gd", "test_flagged_outfit_swaps_keep_pose_and_in_flight_strike"),
    ("test/unit/test_game_glue.gd", "test_flagged_startup_loads_saved_outfit_then_commits_default"),
}
RENDERERS = {"before": "player_design", "after": "player_design_128"}


def suite_ids(suite):
    return {(f"test/unit/test_{name}.gd", test)
            for name, tests in ADDED.items() if suite in (name, "full") for test in tests}


def compare_gut(evidence):
    for suite in SUITES:
        results = []
        for revision in RENDERERS:
            prefix = evidence / f"{revision}-{suite}"
            results.append(read_gut(prefix))
        (before, old_failures, old_diagnostics), (after, failures, diagnostics) = results
        additions = suite_ids(suite)
        check(after.keys() == before.keys() | additions,
              f"{suite}: unexpected tests {after.keys() - before.keys() - additions}, missing {before.keys() - after.keys()}")
        if suite != "full":
            check({name for name, _ in before} == {f"test/unit/test_{suite}.gd"}, f"Wrong focused suite {suite}")
        for identity, previous in before.items():
            if identity in STRENGTHENED:
                check(previous[0] == after[identity][0] == "pass" and after[identity][1] > previous[1] > 0,
                      f"{suite}: expected stronger passing assertions for {identity}: {previous} -> {after[identity]}")
            else:
                check(after[identity] == previous, f"{suite}: result or assertion count changed for {identity}")
        for identity in additions:
            check(after[identity][0] == "pass" and after[identity][1] > 0, f"{suite}: incomplete addition {identity}")
        check(old_failures == failures,
              f"{suite}: added failures {failures - old_failures}, removed {old_failures - failures}")
        for kind, prior in old_diagnostics.items():
            current = diagnostics[kind]
            check(current == prior, f"{suite}: added {kind} {current - prior}, removed {prior - current}")
        compare_log_context(evidence, suite)
        for script, case in sorted({(script, case) for script, case, _ in old_failures}):
            print(f"{suite}: retained {script} {case}")


def compare_log_context(evidence, suite):
    (_, before, old_summary), (_, after, summary) = (
        scoped_logs(evidence, revision, suite) for revision in RENDERERS
    )
    for case in before.keys() | after.keys():
        left, right = (sections.get(case, []) for sections in (before, after))
        for pattern in (DIAGNOSTICS, MARKERS):
            check(Counter(line for line in left if pattern.search(line)) ==
                  Counter(line for line in right if pattern.search(line)),
                  f"{suite}: diagnostic context changed in {case}")
    for case in old_summary.keys() | summary.keys():
        check(assert_markers(old_summary.get(case, [])) == assert_markers(summary.get(case, [])),
              f"{suite}: failure summary changed in {case}")


def regular(tree, relative):
    path = tree / relative
    check(path.is_file() and path.resolve() == path, f"Expected regular file {path}")
    return path


def separate(target, *trees):
    check(all(target != tree and tree not in target.parents for tree in trees), f"Use an external path for {target}")


def git(tree, *args):
    return subprocess.check_output(["git", "-C", str(tree), *args], text=True).strip()


def require_ancestor(revision, tree):
    result = subprocess.run(["git", "-C", str(tree), "merge-base", "--is-ancestor", revision, "HEAD"])
    check(result.returncode == 0, f"{revision} is not an ancestor of {tree}")


def verify_assets(tree, destination):
    separate(destination, tree, TOOLS.parent)
    destination.mkdir(parents=True)
    for number in (1, 2):
        trial = destination / str(number)
        subprocess.run([sys.executable, "-B", str(TOOLS / "gen_jgt16.py"),
                        "--source", str(tree), "--out", str(trial)], check=True)
        check({p.relative_to(trial) for p in trial.rglob("*.png")} ==
              {relative.relative_to(OUT) for relative in ASSETS}, "Unexpected generated files")
        for relative in ASSETS:
            source = regular(tree, relative)
            check(git(tree, "check-attr", "filter", "--", str(relative)).endswith(": filter: lfs"),
                  f"Missing LFS filter for {relative}")
            check(source.read_bytes() == (trial / relative.relative_to(OUT)).read_bytes(),
                  f"{relative} differs from regeneration")
        record_hashes(trial, destination / f"generated-{number}.sha256")


def stage_projects(before, after, scratch):
    separate(scratch, before, after, TOOLS.parent)
    require_ancestor(BASE, before)
    baseline = git(before, "rev-parse", "HEAD")
    require_ancestor(baseline, after)
    scratch.mkdir(parents=True)
    for revision, tree in (("before", before), ("after", after)):
        project = scratch / revision / "project"
        stage_jgt10(tree, project)
        if revision == "after":
            copies = [*ASSETS, DRIVER, *(Path(str(p) + ".import") for p in ASSETS), Path(str(DRIVER) + ".uid")]
            for relative in copies:
                if relative in (*ASSETS, DRIVER) or (tree / relative).exists():
                    source = regular(tree, relative)
                    target = project / relative
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(source, target)
        else:
            shutil.copyfile(regular(after, DRIVER), project / DRIVER)
        for path in project.rglob("*.png"):
            with path.open("rb") as stream:
                check(stream.read(8) == PNG, f"Hydrate LFS input {path.relative_to(project)}")
        (scratch / f"{revision}.sha").write_text(git(tree, "rev-parse", "HEAD") + "\n")
        record_hashes(project, scratch / f"{revision}-inputs.sha256")


def capture(scratch, evidence):
    separate(evidence, scratch, TOOLS.parent)
    evidence.mkdir(parents=True)
    for revision, renderer in RENDERERS.items():
        project = scratch / revision / "project"
        destination = evidence / revision
        destination.mkdir()
        run(["xvfb-run", "-a", "-s", "-screen 0 1600x900x24", "tools/godot",
             "--audio-driver", "Dummy", "--rendering-method", "gl_compatibility",
             "--rendering-driver", "opengl3", "--resolution", "1280x720", "--fixed-fps", "30",
             "--script", f"res://{DRIVER}", "--", str(destination), renderer],
            project, evidence / f"{revision}.log", 600, allow_xvfb_vsync_warning=True)
    compare_captures(evidence)


def compare_captures(evidence):
    traces = {}
    for revision, renderer in RENDERERS.items():
        folder = evidence / revision
        trace = json.loads((folder / "trace.json").read_text())
        check(trace["size"] == list(SIZE) and trace["tick_hz"] == 30, f"{revision}: wrong capture size or rate")
        frames = trace["frames"]
        check({p.name for p in folder.glob("*.png")} == {frame["image"] for frame in frames}
              and len(frames) == len({frame["image"] for frame in frames}), f"{revision}: frame inventory mismatch")
        for frame in frames:
            expected = "player_design_128" if frame["outfit"] == "default" else renderer
            check(frame.pop("renderer") == expected and frame["zoom"] == 1, f"{revision}: wrong renderer or zoom")
        traces[revision] = frames
    frames = traces["after"]
    check(frames == traces["before"], "Tavi and meadow trace differ in ticks, pose, state or camera")
    check([f["image"] for f in frames[:4]] ==
          ["tavi-default.png", "tavi-choose.png", "tavi-selected.png", "tavi-wayfarer.png"], "Missing Tavi selection")
    check([f["outfit"] for f in frames[:4]] == ["default", "default", "wayfarer", "wayfarer"],
          "Tavi selection did not change the outfit")
    meadow = frames[4:]
    check([frame["tick"] for frame in meadow] == list(range(1, len(meadow) + 1)), "Meadow ticks are discontinuous")
    check(len({tuple(frame["camera"]) for frame in meadow}) == 1, "Meadow camera is not fixed")
    check({f["pose"][2] for f in meadow if f["pose"][:2] == ["walk", "right"]} == set(range(8)),
          "Missing side stride poses")
    check({f["pose"][2] for f in meadow if f["pose"][:2] == ["attack", "up"]} == set(range(6))
          and any(f["pose"][0] == "recovery" for f in meadow)
          and any(f["strike_count"] == 1 for f in meadow), "Missing north swing, strike, or recovery")
    check(sum(f["pose"][:2] == ["hurt", "up"] for f in meadow) >= 2
          and all(f["pose"] == ["death", "up", 0] and f["hp"] == 0 for f in meadow[-8:]),
          "Missing hurt frames or held death")
    changes = set()
    wayfarer_changed = False
    for frame in frames:
        images = []
        for revision in RENDERERS:
            with Image.open(evidence / revision / frame["image"]) as image:
                check(image.size == SIZE, f"Wrong image dimensions for {frame['image']}")
                images.append(image.convert("RGB"))
        changed = ImageChops.difference(*images).getbbox() is not None
        if frame["outfit"] == "default":
            check(not changed, f"Default capture differs: {frame['image']}")
        if frame["image"] == "tavi-wayfarer.png":
            wayfarer_changed = changed
        if changed:
            changes.add(frame["image"].rsplit("-", 1)[0])
    check({"tavi", "stride", "north-swing", "hurt", "held-death"} <= changes and wayfarer_changed,
          f"Missing visible differences: {changes}")
    print(f"{len(frames)} matched native frames per revision")


def sync_metadata(imported, tree):
    separate(imported, tree, TOOLS.parent)
    for relative in (*ASSETS, DRIVER):
        suffix = ".uid" if relative == DRIVER else ".import"
        sidecar = Path(str(relative) + suffix)
        source = regular(tree, relative)
        check(regular(imported, relative).read_bytes() == source.read_bytes(), f"Source changed: {relative}")
        if (tree / sidecar).exists():
            continue
        generated = regular(imported, sidecar).read_bytes()
        portable = generated.decode()
        if suffix == ".import":
            for field in ('type="CompressedTexture2D"', 'compress/mode=0', 'mipmaps/generate=false',
                          f'source_file="res://{relative}"'):
                check(field in portable, f"Invalid {sidecar}: {field}")
        else:
            check(portable.strip().startswith("uid://"), f"Invalid script UID {sidecar}")
        with (tree / sidecar).open("xb") as target:
            target.write(generated)
        print(sidecar)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("assets", "stage", "capture", "compare-captures", "compare-gut", "sync-metadata"))
    parser.add_argument("paths", nargs="+", type=lambda value: Path(value).resolve())
    args = parser.parse_args()
    action, paths = {
        "assets": (verify_assets, 2), "stage": (stage_projects, 3), "capture": (capture, 2),
        "compare-captures": (compare_captures, 1), "compare-gut": (compare_gut, 1),
        "sync-metadata": (sync_metadata, 2),
    }[args.action]
    if len(args.paths) != paths:
        parser.error(f"{args.action} requires {paths} paths")
    action(*args.paths)


if __name__ == "__main__":
    main()
