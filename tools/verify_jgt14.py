import argparse
from hashlib import sha256
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

from PIL import ImageChops

from verify_jgt9 import check
from verify_jgt10 import stage_jgt10
from verify_jgt13 import compare_gut, record_hashes, rgba_image, run


BASE = "8cb01828edd09f9294d2ac163e99e4e08af3ddbb"
ROOT = Path(__file__).resolve().parent
ART = Path("assets/characters/npc")
FIGURES = ("tavi", "orrin", "elowen", "mara", "neris", "merchant", "resident")
SUITES = ("npc_range", "entity_draw_order", "orrin_workshop", "apothecary_house",
          "watchkeeper_house", "cartographer_house", "full")
ADDITIONS = {
    "npc_range": ("test_authored_npc_identities_use_profession_figures_at_two_tile_range",
                  "test_fallback_figures_keep_town_and_field_names_and_tiles",
                  "test_idle_figure_sources_have_distinct_footed_pixel_silhouettes"),
    "entity_draw_order": ("test_npc_room_rebuild_preserves_feet_sort_and_label_attachment",),
}
SITES = dict(zip(
    ("tavi_house", "orrin_workshop", "apothecary_house", "watchkeeper_house", "cartographer_house",
     "floor1", "sandbox-town-merchant", "sandbox-town-resident", "sandbox-field-merchant", "sandbox-field-resident"),
    ("Merchant Tavi", "Smith Orrin", "Apothecary Elowen", "Watchkeeper Mara", "Cartographer Neris",
     "Smith Orrin", "Traveling Merchant", "Unknown Resident", "Traveling Merchant", "Unknown Resident"),
))
SIZE = (1280, 720)
SORT_TICKS = (26, 28, 30)
BAR_TICKS = (33, 34, 35)
HERO_TICK = 46
LABEL_TICKS = (*SORT_TICKS, *BAR_TICKS, HERO_TICK)
MODES = {"default": "player_design", "character-128": "player_design_128"}


def assets(tree, evidence):
    for trial in (1, 2):
        generated = evidence / f"generated-{trial}"
        subprocess.run(["python3", "-B", str(ROOT / "gen_jgt14.py"), "--out", str(generated)], check=True)
        check({p.stem for p in generated.glob("*.png")} == set(FIGURES), "Wrong figure inventory")
        for figure in FIGURES:
            relative = ART / f"{figure}.png"
            source = tree / relative
            lfs = subprocess.check_output(["git", "-C", tree, "check-attr", "filter", "--", relative], text=True)
            check(lfs.endswith(": filter: lfs\n"), f"Missing LFS filter for {relative}")
            check(source.is_file() and source.resolve() == source, f"Expected regular file {relative}")
            check(source.read_bytes() == (generated / relative.name).read_bytes(), f"{figure} differs from generation")
            check(rgba_image(source).size == (128, 128), f"Wrong source dimensions for {figure}")
        record_hashes(generated, evidence / f"generated-{trial}.sha256")


def stage_projects(trees, scratch, evidence):
    scenes = {}
    for revision, tree in trees.items():
        project = scratch / revision / "project"
        stage_jgt10(tree, project)
        for path in (project / "assets").rglob("*.png"):
            with path.open("rb") as stream:
                check(stream.read(8) == b"\x89PNG\r\n\x1a\n", f"Hydrate LFS input {path.relative_to(project)}")
        if revision == "after":
            for figure in FIGURES:
                for suffix in (".png", ".png.import"):
                    relative = ART / f"{figure}{suffix}"
                    source, target = tree / relative, project / relative
                    check(source.is_file() and source.resolve() == source, f"Expected regular file {relative}")
                    if not target.exists():
                        target.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copyfile(source, target)
                with (project / ART / f"{figure}.png").open("rb") as stream:
                    check(stream.read(8) == b"\x89PNG\r\n\x1a\n", f"Hydrate LFS figure {figure}")
        scenes[revision] = project
        record_hashes(project, evidence / f"{revision}-inputs.sha256")
    for site in SITES:
        if site.startswith("sandbox-"):
            continue
        for extension in (".json", ".map"):
            relative = Path("data/zones/floor1") / (site + extension)
            check((scenes["before"] / relative).read_bytes() == (scenes["after"] / relative).read_bytes(),
                  f"Authored fixture changed: {relative}")
    return scenes


def import_project(project, evidence, revision):
    original = {p.name: p.read_bytes() for p in (project / ART).glob("*.png.import")}
    run(["tools/godot", "--headless", "--audio-driver", "Dummy", "--import"],
        project, evidence / f"{revision}-import.log", 600)
    if revision == "after":
        metadata = evidence / "after-import-metadata"
        metadata.mkdir()
        for figure in FIGURES:
            name = f"{figure}.png.import"
            source = project / ART / name
            settings = source.read_text()
            check(source.read_bytes() == original[name], f"Pinned Godot changed {name}")
            for required in ('type="CompressedTexture2D"', "compress/mode=0",
                             "mipmaps/generate=false", f'source_file="res://{ART}/{figure}.png"'):
                check(required in settings, f"{name} is missing {required}")
            shutil.copyfile(source, metadata / name)


def gut_runs(projects, evidence):
    for revision, project in projects.items():
        import_project(project, evidence, revision)
        for suite in SUITES:
            prefix = evidence / f"{revision}-{suite}"
            select = "" if suite == "full" else f"test_{suite}.gd"
            status = run(["bash", "tools/test.sh", select, "--audio-driver", "Dummy", "-gdisable_colors",
                          f"-gjunit_xml_file={prefix.with_suffix('.xml')}"],
                         project, prefix.with_suffix(".log"), 1200, allow_failure=True)
            prefix.with_suffix(".exit").write_text(f"{status}\n")
    compare_gut(evidence, suites=SUITES, added_cases=ADDITIONS, baseline_totals=(1213, 1235))


def render_runs(projects, evidence, driver):
    for revision, project in projects.items():
        shutil.copyfile(driver, project / "tools/capture_jgt14.gd")
        import_project(project, evidence, revision)
        for mode in MODES:
            name = f"{revision}-{mode}"
            destination = evidence / name
            destination.mkdir()
            flags = ["--character-128"] if mode == "character-128" else []
            run(["xvfb-run", "-a", "-s", "-screen 0 1600x900x24",
                 "tools/godot", "--audio-driver", "Dummy", "--rendering-method", "gl_compatibility",
                 "--rendering-driver", "opengl3", "--resolution", "1280x720", "--fixed-fps", "30",
                 "--script", "res://tools/capture_jgt14.gd", "--", str(destination), *flags],
                project, evidence / f"{name}.log", 1200, allow_xvfb_vsync_warning=True)
    compare_renders(evidence)


def load_trace(folder, mode):
    trace = json.loads((folder / "trace.json").read_text())
    check(trace["size"] == list(SIZE) and trace["tick_hz"] == 30 and trace["renderer"] == MODES[mode],
          f"Wrong trace settings for {folder.name}")
    frames = trace["frames"]
    check([(f["site"], f["tick"]) for f in frames] == [(site, tick) for site in SITES for tick in range(62)],
          f"Expected 620 ordered frames for {folder.name}")
    return frames


def load_frame(path):
    image = rgba_image(path)
    check(image.size == SIZE, f"Wrong dimensions for {path}")
    return image.convert("RGB")


def verify_label(folder, frame, image, checkpoint, after):
    raised = load_frame(folder / f"{checkpoint}-label-front.png")
    hidden = load_frame(folder / f"{checkpoint}-actors.png")
    visible_mask = ImageChops.difference(raised, hidden)
    ink = visible_mask.getbbox()
    check(ink is not None, f"{checkpoint} has no visible label")
    x, y, width, height = frame["label"]
    check(ink[0] >= x - 4 and ink[1] >= y - 4 and ink[2] <= x + width + 4 and ink[3] <= y + height + 4,
          f"{checkpoint} glyphs escaped the label bounds")
    check(ink[2] - ink[0] >= 30 and ink[3] - ink[1] >= 6, f"{checkpoint} label is too small")
    covered = ImageChops.difference(image, raised).getbbox() is not None
    check(not after or not covered, f"{checkpoint} label changed when brought above all actors")
    return covered, hidden


def verify_clearance(folder, checkpoint):
    background = load_frame(folder / f"{checkpoint}-background.png")
    figure = load_frame(folder / f"{checkpoint}-figure-only.png")
    label = load_frame(folder / f"{checkpoint}-label-only.png")
    figure_ink = ImageChops.difference(figure, background).getbbox()
    label_ink = ImageChops.difference(label, background).getbbox()
    check(figure_ink is not None and label_ink is not None, f"{checkpoint} missing figure or label ink")
    empty_rows = figure_ink[1] - label_ink[3]
    check(empty_rows >= 2, f"{checkpoint} has {empty_rows} empty rows between label and figure")


def verify_order(folder, frame, checkpoint, actors):
    hero = load_frame(folder / f"{checkpoint}-hero-front.png")
    npc = load_frame(folder / f"{checkpoint}-npc-front.png")
    check(ImageChops.difference(hero, npc).getbbox() is not None, f"{checkpoint} does not exercise actor overlap")
    expected = hero if frame["player_feet"][1] > frame["npc"][1] else npc
    check(ImageChops.difference(actors, expected).getbbox() is None, f"{checkpoint} breaks feet ordering")


def compare_renders(evidence):
    for mode in MODES:
        before, after = (evidence / f"{revision}-{mode}" for revision in ("before", "after"))
        changed_sites = set()
        occluded_original = 0
        hero_intersections = 0
        bar_intersections = 0
        for old, new in zip(load_trace(before, mode), load_trace(after, mode), strict=True):
            site, tick = old["site"], old["tick"]
            frame = f"{site}-{tick:03d}"
            check(old["image"] == new["image"] == frame + ".png", f"Wrong filename at {frame}")
            check({k: v for k, v in old.items() if k != "label"} == {k: v for k, v in new.items() if k != "label"},
                  f"{mode} changed framing, positions, identity, tick or hero pose at {frame}")
            check(new["name"] == SITES[site] and new["zoom"] == 1, f"Wrong name or zoom at {frame}")
            x, y, width, height = new["label"]
            check(0 <= x < x + width <= SIZE[0] and 0 <= y < y + height <= SIZE[1], f"Clipped label at {frame}")
            original = load_frame(before / old["image"])
            updated = load_frame(after / new["image"])
            if ImageChops.difference(original, updated).getbbox() is not None:
                changed_sites.add(site)
            if tick not in LABEL_TICKS:
                continue
            old_covered, old_actors = verify_label(before, old, original, frame, after=False)
            _, new_actors = verify_label(after, new, updated, frame, after=True)
            occluded_original += old_covered
            if tick == HERO_TICK:
                verify_clearance(after, frame)
                hero_front = load_frame(after / f"{frame}-hero-over-label.png")
                label_front = load_frame(after / f"{frame}-label-over-hero.png")
                hero_intersections += ImageChops.difference(hero_front, label_front).getbbox() is not None
            if tick in BAR_TICKS:
                bar_front = load_frame(after / f"{frame}-bar-over-label.png")
                label_front = load_frame(after / f"{frame}-label-over-bar.png")
                bar_intersections += ImageChops.difference(bar_front, label_front).getbbox() is not None
            if tick in SORT_TICKS:
                verify_order(before, old, frame, old_actors)
                verify_order(after, new, frame, new_actors)
        check(changed_sites == set(SITES), f"{mode} is missing changed figures")
        check(occluded_original > 0, f"{mode} did not reproduce the original label cover")
        check(hero_intersections > 0, f"{mode} never overlaps a candidate label with the hero")
        check(bar_intersections > 0, f"{mode} never overlaps a candidate label with the hero health bar")
        print(f"{mode}: 620 matched frames per revision, {occluded_original} original label covers, "
              f"{hero_intersections} hero intersections, {bar_intersections} health bar intersections")


def verify(action, before, after, evidence):
    trees = {"before": before.resolve(strict=True), "after": after.resolve(strict=True)}
    evidence = evidence.resolve()
    for tree in trees.values():
        check(tree != evidence and tree not in evidence.parents, "Use evidence storage outside both checkouts")
    revisions = {revision: subprocess.check_output(["git", "-C", tree, "rev-parse", "HEAD"], text=True).strip()
                 for revision, tree in trees.items()}
    check(revisions["before"] == BASE, "Incorrect JGT-14 baseline")
    evidence.mkdir()
    (evidence / "revisions.json").write_text(json.dumps(revisions, indent=2) + "\n")
    driver = evidence / "capture_jgt14.gd"
    shutil.copyfile(ROOT / driver.name, driver)
    scripts = ("capture_jgt14.gd", "verify_jgt14.py", "gen_jgt14.py", "gen_jgt1.py",
               "verify_jgt9.py", "verify_jgt10.py", "verify_jgt13.py", "verify_jgt7.py")
    (evidence / "harness.sha256").write_text("".join(
        f"{sha256((ROOT / name).read_bytes()).hexdigest()}  {name}\n" for name in scripts
    ))
    if action == "assets":
        assets(trees["after"], evidence)
        return
    with tempfile.TemporaryDirectory(prefix="scratch-", dir=evidence) as directory:
        projects = stage_projects(trees, Path(directory), evidence)
        if action == "gut":
            gut_runs(projects, evidence)
        else:
            render_runs(projects, evidence, driver)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Verify JGT-14 in external Linux scratch projects")
    parser.add_argument("action", choices=("assets", "gut", "capture"))
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    parser.add_argument("evidence", type=Path)
    args = parser.parse_args()
    verify(args.action, args.before, args.after, args.evidence)
