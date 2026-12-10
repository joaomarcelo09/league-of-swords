#!/usr/bin/env python3
"""Restore the eastern circuit after the other authored Floor 1 routes.

Run from the repository root: python3 tools/apply_floor1_eastern_circuit.py
The circuit uses the existing project-created dirt path atlas tile.
"""

import json
from pathlib import Path


DIRECTORY = Path("data/zones/floor1")
ROAD = {"type": "path", "walkable": True}


def on_circuit(x: int, y: int) -> bool:
    return ((232 <= x <= 265 and y in (70, 71, 90, 91))
            or (x in (232, 233, 264, 265) and 70 <= y <= 91))


def main() -> None:
    for chunk_x in (7, 8):
        stem = DIRECTORY / f"chunk_x{chunk_x}_y2"
        map_path = stem.with_suffix(".map")
        json_path = stem.with_suffix(".json")
        rows = map_path.read_text().splitlines()
        zone_text = json_path.read_text()
        zone = json.loads(zone_text)
        if "p" in zone["legend"] and zone["legend"]["p"] != ROAD:
            raise ValueError(f"Conflicting road legend in {json_path}")
        for y in range(32):
            for x in range(32):
                if not on_circuit(chunk_x * 32 + x, 64 + y):
                    continue
                if rows[y][x] not in ".,p":
                    raise ValueError(f"Circuit would cover {stem} tile {x},{y}")
                rows[y] = rows[y][:x] + "p" + rows[y][x + 1:]
        if "p" not in zone["legend"]:
            zone_text = zone_text.replace('  "legend": {\n', '  "legend": {\n    "p": {"type": "path", "walkable": true},\n', 1)
        map_path.write_text("\n".join(rows) + "\n")
        json_path.write_text(zone_text)


if __name__ == "__main__":
    main()
