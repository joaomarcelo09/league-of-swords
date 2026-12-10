#!/usr/bin/env python3
"""Restore the western circuit after the other authored Floor 1 routes.

Run from the repository root: python3 tools/apply_floor1_western_circuit.py
The circuit uses existing project-created dirt path and rubble atlas tiles.
"""

import json
from pathlib import Path


DIRECTORY = Path("data/zones/floor1")
ROAD = {"type": "path", "walkable": True}
MARKER = {"type": "grass", "walkable": True, "decor": "rubble"}
MARKERS = {(9, 67), (12, 67), (9, 71), (12, 71), (32, 70), (35, 72)}


def on_circuit(x: int, y: int) -> bool:
    return ((10 <= x <= 34 and y in (64, 65, 72, 73))
            or (x in (10, 11, 33, 34) and 64 <= y <= 73))


def main() -> None:
    for chunk_x in (0, 1):
        stem = DIRECTORY / f"chunk_x{chunk_x}_y2"
        map_path = stem.with_suffix(".map")
        json_path = stem.with_suffix(".json")
        rows = map_path.read_text().splitlines()
        zone_text = json_path.read_text()
        zone = json.loads(zone_text)
        if "p" in zone["legend"] and zone["legend"]["p"] != ROAD:
            raise ValueError(f"Conflicting road legend in {json_path}")
        if "r" in zone["legend"] and zone["legend"]["r"] != MARKER:
            raise ValueError(f"Conflicting marker legend in {json_path}")
        for y in range(32):
            for x in range(32):
                if not on_circuit(chunk_x * 32 + x, 64 + y):
                    continue
                if rows[y][x] not in ".,p":
                    raise ValueError(f"Circuit would cover {stem} tile {x},{y}")
                rows[y] = rows[y][:x] + "p" + rows[y][x + 1:]
        for wx, wy in sorted(MARKERS):
            if wx // 32 != chunk_x:
                continue
            x, y = wx % 32, wy - 64
            if rows[y][x] not in ".,r":
                raise ValueError(f"Marker would cover {stem} tile {x},{y}")
            rows[y] = rows[y][:x] + "r" + rows[y][x + 1:]
        if "p" not in zone["legend"]:
            zone_text = zone_text.replace('  "legend": {\n', '  "legend": {\n    "p": {"type": "path", "walkable": true},\n', 1)
        if "r" not in zone["legend"]:
            entry = json.dumps(MARKER, separators=(", ", ": "))
            zone_text = zone_text.replace('  "legend": {\n', f'  "legend": {{\n    "r": {entry},\n', 1)
        map_path.write_text("\n".join(rows) + "\n")
        json_path.write_text(zone_text)


if __name__ == "__main__":
    main()
