#!/usr/bin/env python3
"""Restore the western field route after the other authored Floor 1 changes.

Run from the repository root: python3 tools/apply_floor1_western_route.py
The route uses the project-created dirt path atlas tile.
"""

import json
from pathlib import Path


DIRECTORY = Path("data/zones/floor1")
ROAD = {"type": "path", "walkable": True}


def main() -> None:
    for chunk_x in range(2):
        stem = DIRECTORY / f"chunk_x{chunk_x}_y2"
        map_path = stem.with_suffix(".map")
        json_path = stem.with_suffix(".json")
        rows = map_path.read_text().splitlines()
        zone_text = json_path.read_text()
        zone = json.loads(zone_text)
        if "p" in zone["legend"] and zone["legend"]["p"] != ROAD:
            raise ValueError(f"Conflicting road legend in {json_path}")
        for world_x in range(max(10, chunk_x * 32), min(35, (chunk_x + 1) * 32)):
            for y in (0, 1):
                x = world_x % 32
                if rows[y][x] not in ".p":
                    raise ValueError(f"Route would cover {stem} tile {x},{y}")
                rows[y] = rows[y][:x] + "p" + rows[y][x + 1:]
        if "p" not in zone["legend"]:
            zone_text = zone_text.replace('  "legend": {\n', '  "legend": {\n    "p": {"type": "path", "walkable": true},\n', 1)
        map_path.write_text("\n".join(rows) + "\n")
        json_path.write_text(zone_text)


if __name__ == "__main__":
    main()
