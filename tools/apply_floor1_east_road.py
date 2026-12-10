#!/usr/bin/env python3
"""Apply the eastern field road to existing Floor 1 chunks after map generation.

Run from the repository root after restoring the other authored Floor 1 changes:
    python3 tools/apply_floor1_east_road.py
The existing project-created dirt path atlas tile supplies the road artwork.
"""

import json
from pathlib import Path


DIRECTORY = Path("data/zones/floor1")
ROAD = {"type": "path", "walkable": True}


def main() -> None:
    for chunk_x in range(4, 8):
        stem = DIRECTORY / f"chunk_x{chunk_x}_y2"
        map_path = stem.with_suffix(".map")
        json_path = stem.with_suffix(".json")
        rows = map_path.read_text().splitlines()
        zone_text = json_path.read_text()
        zone = json.loads(zone_text)
        if "p" in zone["legend"] and zone["legend"]["p"] != ROAD:
            raise ValueError(f"Conflicting road legend in {json_path}")
        for world_x in range(max(157, chunk_x * 32), min(231, (chunk_x + 1) * 32)):
            for y in (0, 1):
                x = world_x % 32
                if rows[y][x] not in ".,p":
                    raise ValueError(f"Road would cover {stem} tile {x},{y}")
                rows[y] = rows[y][:x] + "p" + rows[y][x + 1:]
        if "p" not in zone["legend"]:
            zone_text = zone_text.replace('  "legend": {\n', '  "legend": {\n    "p": {"type": "path", "walkable": true},\n', 1)
        map_path.write_text("\n".join(rows) + "\n")
        json_path.write_text(zone_text)


if __name__ == "__main__":
    main()
