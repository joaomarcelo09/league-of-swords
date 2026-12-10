#!/usr/bin/env python3
"""Restore the eastern fork sign after the authored Floor 1 routes.

Run from the repository root: python3 tools/apply_floor1_eastern_fork.py
The sign uses the project-created ruin_wayfinding.svg atlas.
"""

import json
from pathlib import Path


DIRECTORY = Path("data/zones/floor1")
SIGN = {"type": "grass", "walkable": True, "decor": "eastern_fork"}


def main() -> None:
    stem = DIRECTORY / "chunk_x6_y2"
    map_path = stem.with_suffix(".map")
    json_path = stem.with_suffix(".json")
    rows = map_path.read_text().splitlines()
    zone_text = json_path.read_text()
    zone = json.loads(zone_text)
    if "q" in zone["legend"] and zone["legend"]["q"] != SIGN:
        raise ValueError(f"Conflicting legend in {json_path}: q")
    if rows[2][9] not in ".,q":
        raise ValueError(f"Sign would cover {stem} tile 9,2")
    rows[2] = rows[2][:9] + "q" + rows[2][10:]
    if "q" not in zone["legend"]:
        entry = json.dumps(SIGN, separators=(", ", ": "))
        zone_text = zone_text.replace('  "legend": {\n', f'  "legend": {{\n    "q": {entry},\n', 1)
    map_path.write_text("\n".join(rows) + "\n")
    json_path.write_text(zone_text)


if __name__ == "__main__":
    main()
