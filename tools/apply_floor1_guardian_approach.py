#!/usr/bin/env python3
"""Restore the guardian approach after the other authored Floor 1 changes.

Run from the repository root: python3 tools/apply_floor1_guardian_approach.py
The path and rubble use project-created atlas tiles.
"""

import json
from pathlib import Path


DIRECTORY = Path("data/zones/floor1")
ROAD = {"type": "path", "walkable": True}
MARKER = {"type": "grass", "walkable": True, "decor": "rubble"}


def main() -> None:
    stem = DIRECTORY / "chunk_x7_y2"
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
            route = (x in (5, 6) and 1 <= y <= 16) or (5 <= x <= 13 and y in (15, 16))
            marker = (x, y) in ((8, 3), (11, 14))
            if not route and not marker:
                continue
            glyph = "p" if route else "r"
            if rows[y][x] not in (".", ",", glyph):
                raise ValueError(f"Approach would cover {stem} tile {x},{y}")
            rows[y] = rows[y][:x] + glyph + rows[y][x + 1:]
    for glyph, definition in legends.items():
        if glyph not in zone["legend"]:
            entry = json.dumps(definition, separators=(", ", ": "))
            zone_text = zone_text.replace('  "legend": {\n', f'  "legend": {{\n    "{glyph}": {entry},\n', 1)
    map_path.write_text("\n".join(rows) + "\n")
    json_path.write_text(zone_text)


if __name__ == "__main__":
    main()
