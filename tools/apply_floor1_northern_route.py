#!/usr/bin/env python3
"""Restore the northern field route after the authored Floor 1 changes.

Run from the repository root: python3 tools/apply_floor1_northern_route.py
The path and rubble use project-created atlas tiles. Junction signs use
assets/tiles/ruin_wayfinding.svg and are restored after the other routes.
"""

import json
from pathlib import Path


DIRECTORY = Path("data/zones/floor1")
ROAD = {"type": "path", "walkable": True}
MARKER = {"type": "grass", "walkable": True, "decor": "rubble"}


def restore_signs() -> None:
    signs = {6: (24, 2, "ruin_way_north"), 7: (7, 2, "ruin_way_south")}
    for chunk_x, (x, y, decor) in signs.items():
        stem = DIRECTORY / f"chunk_x{chunk_x}_y2"
        map_path = stem.with_suffix(".map")
        json_path = stem.with_suffix(".json")
        rows = map_path.read_text().splitlines()
        zone_text = json_path.read_text()
        zone = json.loads(zone_text)
        definition = {"type": "grass", "walkable": True, "decor": decor}
        if "w" in zone["legend"] and zone["legend"]["w"] != definition:
            raise ValueError(f"Conflicting legend in {json_path}: w")
        if rows[y][x] not in (".", ",", "w"):
            raise ValueError(f"Sign would cover {stem} tile {x},{y}")
        rows[y] = rows[y][:x] + "w" + rows[y][x + 1:]
        if "w" not in zone["legend"]:
            entry = json.dumps(definition, separators=(", ", ": "))
            zone_text = zone_text.replace('  "legend": {\n', f'  "legend": {{\n    "w": {entry},\n', 1)
        map_path.write_text("\n".join(rows) + "\n")
        json_path.write_text(zone_text)


def main() -> None:
    for chunk_x in (6, 7):
        stem = DIRECTORY / f"chunk_x{chunk_x}_y1"
        map_path = stem.with_suffix(".map")
        json_path = stem.with_suffix(".json")
        rows = map_path.read_text().splitlines()
        zone_text = json_path.read_text()
        zone = json.loads(zone_text)
        legends = {"p": ROAD, "r": MARKER}
        for glyph, definition in legends.items():
            if glyph in zone["legend"] and zone["legend"][glyph] != definition:
                raise ValueError(f"Conflicting legend in {json_path}: {glyph}")
        for y in range(32):
            for x in range(32):
                wx, wy = chunk_x * 32 + x, 32 + y
                route = (wx in (218, 219, 229, 230) and 52 <= wy <= 63) or (218 <= wx <= 230 and wy in (52, 53))
                marker = (wx, wy) in ((222, 51), (227, 51))
                if not route and not marker:
                    continue
                glyph = "p" if route else "r"
                if rows[y][x] not in (".", ",", glyph):
                    raise ValueError(f"Route would cover {stem} tile {x},{y}")
                rows[y] = rows[y][:x] + glyph + rows[y][x + 1:]
        for glyph, definition in legends.items():
            if any(glyph in row for row in rows) and glyph not in zone["legend"]:
                entry = json.dumps(definition, separators=(", ", ": "))
                zone_text = zone_text.replace('  "legend": {\n', f'  "legend": {{\n    "{glyph}": {entry},\n', 1)
        map_path.write_text("\n".join(rows) + "\n")
        json_path.write_text(zone_text)

    restore_signs()


if __name__ == "__main__":
    main()
