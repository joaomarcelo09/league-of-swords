import argparse
from collections import Counter
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

from PIL import Image, ImageChops

from verify_jgt7 import ANSI_SGR, DIAGNOSTICS, LOAD_ERROR
from verify_jgt9 import check
from verify_jgt10 import FALLBACK_WARNING, stage_jgt10
from verify_jgt13 import XVFB_VSYNC_WARNING, child_env, record_hashes
from verify_jgt16 import git, regular, require_ancestor, separate
from verify_jgt19 import BANNER, check_engine_log, check_log_context, read_raw_gut
from verify_jgt20 import check_historical


BASE = "ce901f6446017f8de1d44bf3803b3ecc2c0ff5f7"
HISTORY = "d6c35091de2473493810d9ab2ab4d6ae7a2be3c3"
PROJECT = Path(__file__).resolve().parents[1]
DRIVER = Path("tools/capture_jgt22.gd")
UID = DRIVER.with_suffix(".gd.uid")
PARENT = Path("tools/capture_jgt20.gd")
ART = Path("assets/characters/player_design")
FIXTURES = {"normal": None, "missing-weapon": ART / "weapons/hunting_bow.png",
            "missing-outfit": ART / "workshop/candidate/death/tee.png"}
REVISIONS = ("before", "after")
FOCUSED = {
    "player_design_candidate": ("unit", 24, "test_default_and_flagged_renderers_match_every_outfit_equipment_pose"),
    "player_outfit": ("unit", 7, "test_partial_outfit_layer_switches_to_complete_previous_outfit"),
    "character_animation": ("unit", 38, None),
    "character_appearance": ("unit", 19, None),
    "continue_flow": ("integration", 7, "test_title_continue_selects_saved_layered_outfit_and_equipment"),
    "death_screen_flow": (
        "integration", 7, "test_guardian_travel_death_successor_and_reload_keep_current_layered_appearance"),
    "game_glue": ("unit", 12, "test_default_launch_and_explicit_previous_renderer_selection"),
}
SIZE = (1280, 720)
FRAMES = (
    "new-game", "continue-default", "live-wayfarer", "continue-wayfarer",
    "live-workshop", "continue-workshop", "live-surveyor", "continue-surveyor",
    "walk-00", "walk-01", "walk-02", "walk-03", "walk-sword", "walk-bow",
    "walk-04", "walk-05", "walk-06", "walk-07",
    "guardian-arrival", "guardian-hit", "guardian-live-outfit", "guardian-live-restore",
    *(f"death-{index:02d}" for index in range(4)), "successor", "continue-successor",
)


def outfit_warning(outfit, reason):
    return f"WARNING: MainView: 128px outfit '{outfit}' unavailable ({reason}); trying previous player appearance"


def weapon_warning(weapon):
    return f"WARNING: PlayerDesignCandidate: invalid or missing weapon atlas res://{ART}/weapons/{weapon}.png; using default weapon"


def armor_warning(armor):
    return f"WARNING: PlayerDesignCandidate: invalid or missing armor atlas res://{ART}/armor/{armor}.png; hiding armor overlay"


def unit_case(suite, name):
    return f"test/unit/test_{suite}.gd", f"test_{name}"


def gut_warnings():
    appearance = unit_case("character_appearance", "invalid_configured_candidate_uses_complete_legacy_appearance")
    stacked = unit_case("character_appearance", "stacked_body_validation_and_marker_fallback")
    outfit_swap = unit_case("player_outfit", "flagged_outfit_swaps_keep_pose_and_in_flight_strike")
    partial = unit_case("player_outfit", "partial_outfit_layer_switches_to_complete_previous_outfit")
    armor = unit_case("player_design_candidate", "invalid_armor_art_clears_active_overlay_and_caches_failure")
    sword = unit_case("player_design_candidate", "missing_weapon_art_uses_default_without_reloading_or_resetting_pose")
    bow = unit_case("player_design_candidate", "bad_bow_atlas_falls_back_in_held_death_without_equipment_changes")
    slots = "incomplete or invalid clothing/equipment slots in res://data/appearances.json"
    missing = "missing or invalid candidate_128 entry in res://data/appearances.json"
    death_tee = f"empty tee cell (0, 1) in res://{FIXTURES['missing-outfit']}"
    before = {appearance: [FALLBACK_WARNING]}
    after = {
        appearance: [outfit_warning("surveyor", slots)],
        stacked: [outfit_warning("default", missing),
                  f"WARNING: MainView: previous player appearance incomplete (res://{ART}/locomotion/frames.json, "
                  f"res://{ART}/action/frames.json); trying stacked player sheets",
                  "WARNING: CharacterAppearance: invalid player body sheet user://test_character_appearance/blank_player_body.png (walk up frame 0)",
                  "WARNING: MainView: stacked player body unavailable in res://data/appearances.json; using marker",
                  "WARNING: CharacterAppearance: sheet for layer 'body' missing (user://test_character_appearance/missing_player_body.png)"],
        outfit_swap: [outfit_warning("unsupported", missing)],
        partial: [outfit_warning("workshop", death_tee),
                  f"WARNING: MainView: previous player appearance incomplete (res://{ART}/locomotion/frames.json, "
                  f"res://{ART}/action/frames.json); trying stacked player sheets"],
        armor: [armor_warning("iron_plate"), armor_warning("reinforced_vest")],
        sword: [weapon_warning("iron_sword")],
        bow: [weapon_warning("hunting_bow")],
    }
    return before, after


def copy_project(tree, project):
    stage_jgt10(tree, project)
    tracked = subprocess.check_output(["git", "-C", str(tree), "ls-files", "-z", "--", "tools"])
    for entry in filter(None, tracked.split(b"\0")):
        relative = Path(os.fsdecode(entry))
        if relative.suffix not in {".gd", ".uid", ".py"}:
            continue
        source = regular(tree, relative)
        target = project / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
    for path in project.rglob("*.png"):
        with path.open("rb") as stream:
            check(stream.read(8) == b"\x89PNG\r\n\x1a\n", f"Hydrate LFS PNG {path.relative_to(project)}")


def stage(before, after, historical, scratch):
    separate(scratch, before, after, historical, PROJECT)
    check(git(before, "rev-parse", "HEAD") == BASE, "Wrong launch baseline")
    check(git(historical, "rev-parse", "HEAD") == HISTORY, "Wrong historical baseline")
    for tree in (before, historical):
        check(not git(tree, "status", "--porcelain", "--untracked-files=no"), f"Dirty baseline {tree}")
    require_ancestor(BASE, after)
    for path in (PARENT, PARENT.with_suffix(".gd.uid")):
        check(regular(before, path).read_bytes() == regular(after, path).read_bytes(),
              f"Inherited capture input differs: {path}")
    scratch.mkdir(parents=True)
    for revision, tree in zip((*REVISIONS, "historical"), (before, after, historical)):
        project = scratch / revision / "normal" / "project"
        copy_project(tree, project)
        if revision in REVISIONS:
            for relative in (DRIVER, UID):
                if relative == UID and not (after / relative).exists():
                    continue
                shutil.copyfile(regular(after, relative), project / relative)
        (scratch / f"{revision}.sha").write_text(git(tree, "rev-parse", "HEAD") + "\n")
        fixtures = FIXTURES if revision in REVISIONS else ("normal",)
        for fixture in fixtures:
            target = scratch / revision / fixture / "project"
            if fixture != "normal":
                deleted = FIXTURES[fixture]
                shutil.copytree(project, target, ignore=lambda folder, names: (
                    [deleted.name, deleted.name + ".import"] if Path(folder).relative_to(project) == deleted.parent
                    else []))
                check(not (target / deleted).exists() and not (target / f"{deleted}.import").exists(),
                      f"Missing-layer fixture still has {deleted}")
            record_hashes(target, scratch / f"{revision}-{fixture}-inputs.sha256")
    first, second = (scratch / revision / "normal" / "project" for revision in REVISIONS)
    old_paths = {path.relative_to(first) for path in (first / "assets").rglob("*") if path.is_file()}
    new_paths = {path.relative_to(second) for path in (second / "assets").rglob("*") if path.is_file()}
    check(old_paths == new_paths, "Player promotion changed the staged asset set")
    for path in sorted(old_paths):
        check((first / path).read_bytes() == (second / path).read_bytes(), f"Asset bytes changed: {path}")


def execute(command, project, prefix, timeout):
    with prefix.with_suffix(".log").open("wb") as stream:
        try:
            result = subprocess.run(command, cwd=project, env=child_env(prefix.parent / f"{prefix.name}-runtime"),
                                    stdout=stream, stderr=subprocess.STDOUT, timeout=timeout)
            status = result.returncode
        except subprocess.TimeoutExpired:
            status = 124
    prefix.with_suffix(".exit").write_text(f"{status}\n")
    return status


def import_all(scratch, evidence):
    separate(evidence, scratch, PROJECT)
    evidence.mkdir(parents=True)
    for revision in (*REVISIONS, "historical"):
        for fixture in FIXTURES if revision in REVISIONS else ("normal",):
            prefix = evidence / f"{revision}-{fixture}"
            status = execute(["tools/godot", "--headless", "--audio-driver", "Dummy", "--import"],
                             scratch / revision / fixture / "project", prefix, 600)
            check(status == 0, f"Import exited {status}. See {prefix}.log")
            check_engine_log(prefix.with_suffix(".log"))


def native_runs():
    for revision in REVISIONS:
        for fixture in FIXTURES:
            for mode in ("plain", "flagged"):
                yield revision, fixture, mode
    yield "after", "normal", "previous"


def native_warnings(revision, fixture, mode):
    layered = mode == "flagged" or (revision == "after" and mode == "plain")
    if not layered:
        return []
    if fixture == "missing-outfit":
        message = FALLBACK_WARNING
        if revision == "after":
            reason = f"invalid or missing tee layer in death (res://{FIXTURES[fixture]})"
            message = outfit_warning("workshop", reason)
        return [message] * 2
    if fixture == "missing-weapon" and revision == "after":
        return [weapon_warning("hunting_bow")] * 2
    return []


def capture(scratch, evidence):
    separate(evidence, scratch, PROJECT)
    evidence.mkdir(parents=True)
    for revision, fixture, mode in native_runs():
        name = f"{revision}-{fixture}-{mode}"
        destination = evidence / name
        destination.mkdir()
        flags = {"flagged": ["--character-128"], "previous": ["--character-legacy"], "plain": []}[mode]
        command = ["xvfb-run", "-a", "-s", "-screen 0 1600x900x24", "tools/godot",
                   "--audio-driver", "Dummy", "--rendering-method", "gl_compatibility",
                   "--rendering-driver", "opengl3", "--resolution", "1280x720", "--fixed-fps", "30",
                   "--script", f"res://{DRIVER}", "--", str(destination), revision, fixture, *flags]
        status = execute(command, scratch / revision / fixture / "project", evidence / name, 1200)
        check(status == 0, f"Native capture exited {status}. See {name}.log")


def read_capture(evidence, revision, fixture, mode):
    name = f"{revision}-{fixture}-{mode}"
    check(regular(evidence, Path(name + ".exit")).read_text().strip() == "0", f"{name}: nonzero native exit")
    log = ANSI_SGR.sub("", regular(evidence, Path(name + ".log")).read_text())
    check(BANNER in log.splitlines() and not LOAD_ERROR.search(log), f"{name}: invalid pinned native log")
    diagnostics = Counter(line.strip() for line in log.splitlines() if DIAGNOSTICS.search(line.strip()))
    check(diagnostics.pop(XVFB_VSYNC_WARNING, 0) <= 1, f"{name}: repeated VSync diagnostic")
    check(diagnostics == Counter(native_warnings(revision, fixture, mode)), f"{name}: diagnostics {diagnostics}")
    folder = evidence / name
    trace = json.loads(regular(folder, Path("trace.json")).read_text())
    frames = trace["frames"]
    expected = [name + ".png" for name in FRAMES]
    check([frame["image"] for frame in frames] == expected, f"{folder}: wrong frame identity/order")
    check(set(folder.glob("*.png")) == {folder / image for image in expected}, f"{folder}: unexpected PNGs")
    check(all(frame["zoom"] == [1.0, 1.0] for frame in frames), f"{folder}: wrong zoom")
    return folder, frames, trace["audit"]


def compare_frames(first, second, *, identical):
    old_folder, old, old_audit = first
    new_folder, new, new_audit = second
    check(old_audit == new_audit and len(old_audit) == 1 and old_audit[0]["from"] != old_audit[0]["to"],
          "Guardian remap/equipment audit changed")
    label = f"{old_folder.name} / {new_folder.name}"
    changed = 0
    for left, right in zip(old, new):
        name = left["image"]
        art = {"visual"}
        keys = left.keys() | right.keys()
        check(all(left[key] == right[key] for key in keys if key not in art or identical),
              f"{label} {name}: trace differs")
        with Image.open(regular(old_folder, Path(name))) as a, Image.open(regular(new_folder, Path(name))) as b:
            check(a.size == b.size == SIZE, f"{label} {name}: wrong native resolution")
            bounds = ImageChops.difference(a.convert("RGBA"), b.convert("RGBA")).getbbox(alpha_only=False)
        if identical or left["visual"]["source"] == right["visual"]["source"]:
            check(bounds is None, f"{label} {name}: pixels differ at {bounds}")
        else:
            check(bounds is not None, f"{label} {name}: promoted renderer did not change any pixels")
            x, y = (SIZE[index] / 2 + left["feet"][index] - left["camera"][index] for index in range(2))
            check(x - 100 <= bounds[0] <= bounds[2] <= x + 100 and
                  y - 100 <= bounds[1] <= bounds[3] <= y + 75, f"{label} {name}: pixels differ outside player area")
            changed += 1
    print(f"{label}: {len(old)} matched frames, {changed} expected visual changes")


def compare_captures(evidence):
    runs = {run: read_capture(evidence, *run) for run in native_runs()}
    for fixture in FIXTURES:
        plain = runs["after", fixture, "plain"]
        flagged = runs["after", fixture, "flagged"]
        compare_frames(plain, flagged, identical=True)
        compare_frames(runs["before", fixture, "flagged"], flagged, identical=True)
        compare_frames(runs["before", fixture, "plain"], plain, identical=False)
    compare_frames(runs["before", "normal", "plain"], runs["after", "normal", "previous"], identical=True)


def run_gut(scratch, evidence):
    separate(evidence, scratch, PROJECT)
    evidence.mkdir(parents=True)
    for revision in (*REVISIONS, "historical"):
        suites = (*FOCUSED, "full") if revision in REVISIONS else ("full",)
        folder = evidence if revision in REVISIONS else evidence / "historical"
        folder.mkdir(exist_ok=True)
        if revision == "historical":
            shutil.copyfile(regular(scratch, Path("historical.sha")), folder / "revision.sha")
        for suite in suites:
            prefix = folder / (f"{revision}-{suite}" if revision in REVISIONS else suite)
            test = "" if suite == "full" else f"test_{suite}.gd"
            command = ["bash", "tools/test.sh", test, "--audio-driver", "Dummy", "-gdisable_colors",
                       f"-gjunit_xml_file={prefix.with_suffix('.xml')}"]
            execute(command, scratch / revision / "normal" / "project", prefix, 1200)


def check_gut_warnings(suite, diagnostics, context, expected):
    scopes, summary = context
    scopes = {case: list(lines) for case, lines in scopes.items()}
    diagnostics = diagnostics.copy()
    for case, lines in expected.items():
        if suite != "full" and case[0] != f"test/unit/test_{suite}.gd":
            continue
        for line in lines:
            check(case in scopes and line in scopes[case], f"{suite}: missing diagnostic for {case}: {line}")
            check(diagnostics[line] > 0, f"{suite}: uncounted diagnostic {line}")
            scopes[case].remove(line)
            diagnostics[line] -= 1
    return +diagnostics, (scopes, summary)


def compare_gut(evidence, scratch):
    check(regular(scratch, Path("before.sha")).read_text().strip() == BASE, "Wrong GUT baseline revision")
    old_warnings, new_warnings = gut_warnings()
    focused_before, focused_after = {}, {}
    for suite in (*FOCUSED, "full"):
        base, base_failures, diagnostics, markers, *before = read_raw_gut(evidence / f"before-{suite}")
        actual, failures, new_diagnostics, new_markers, *after = read_raw_gut(evidence / f"after-{suite}")
        added = {(f"test/{folder}/test_{name}.gd", case)
                 for name, (folder, _, case) in FOCUSED.items() if case and suite in (name, "full")}
        if suite in ("character_appearance", "full"):
            added.add(unit_case("character_appearance", "stacked_body_validation_and_marker_fallback"))
        check(actual.keys() == base.keys() | added,
              f"{suite}: unexpected {actual.keys() - base.keys() - added}, missing {base.keys() - actual.keys()}")
        for case, result in base.items():
            check(actual[case] == result, f"{suite}: status or assertion count changed for {case}")
        check(all(actual[case][0] == "pass" and actual[case][1] > 0 for case in added),
              f"{suite}: new coverage failed")
        check(failures == base_failures, f"{suite}: changed failures {failures - base_failures}, {base_failures - failures}")
        base_clean, before_clean = check_gut_warnings(suite, diagnostics, before, old_warnings)
        actual_clean, after_clean = check_gut_warnings(suite, new_diagnostics, after, new_warnings)
        check(base_clean == actual_clean and markers == new_markers,
              f"{suite}: unexpected diagnostics {actual_clean - base_clean}, missing {base_clean - actual_clean}")
        check_log_context(suite, before_clean, after_clean)
        if suite in FOCUSED:
            folder, count, _ = FOCUSED[suite]
            check(len(base) == count and {key[0] for key in base} == {f"test/{folder}/test_{suite}.gd"},
                  f"{suite}: wrong focused coverage")
            focused_before.update(base)
            focused_after.update(actual)
    check((len(base), sum(base_failures.values()), sum(diagnostics.values()), sum(markers.values())) ==
          (1268, 22, 238, 197), "Wrong 1246/1268 launch baseline")
    check((len(actual), sum(failures.values()), sum(new_diagnostics.values()), sum(new_markers.values())) ==
          (1274, 22, 250, 197), "Wrong candidate totals or diagnostic delta")
    check(all(base[key] == result for key, result in focused_before.items()) and
          all(actual[key] == result for key, result in focused_after.items()), "Focused and full results differ")
    historical = evidence / "historical"
    check(regular(historical, Path("revision.sha")).read_text().strip() == HISTORY, "Wrong historical GUT revision")
    check_historical(historical, base, base_failures, before)


def sync_metadata(imported, checkout, log):
    separate(imported, checkout, PROJECT)
    check_engine_log(log)
    check(regular(imported, DRIVER).read_bytes() == regular(checkout, DRIVER).read_bytes(), "Capture source bytes differ")
    desired = regular(imported, UID).read_bytes()
    check(re.fullmatch(rb"uid://[a-z0-9]+\n", desired), "Invalid pinned script UID")
    target = checkout / UID
    if target.exists():
        check(regular(checkout, UID).read_bytes() == desired, "Existing capture UID differs")
    else:
        with target.open("xb") as stream:
            stream.write(desired)
        print(UID)


def main():
    actions = {
        "stage": (stage, 4), "import": (import_all, 2), "capture": (capture, 2),
        "compare-captures": (compare_captures, 1), "gut": (run_gut, 2),
        "compare-gut": (compare_gut, 2), "sync-metadata": (sync_metadata, 3),
    }
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=actions)
    parser.add_argument("paths", nargs="+", type=lambda value: Path(value).resolve())
    args = parser.parse_args()
    action, count = actions[args.action]
    if len(args.paths) != count:
        parser.error(f"{args.action} requires {count} paths")
    action(*args.paths)


if __name__ == "__main__":
    main()
