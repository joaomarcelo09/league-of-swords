#!/usr/bin/env python3

import json
from pathlib import Path


STEM = Path("data/zones/floor1/chunk_x8_y2")
MARKER = {"type": "grass", "walkable": True, "decor": "eastern_beacon"}


def on_route(x: int, y: int) -> bool:
    return (264 <= x <= 278 and y in (70, 71, 78, 79)) or (x in (277, 278) and 70 <= y <= 79)


def main() -> None:
    map_path = STEM.with_suffix(".map")
    json_path = STEM.with_suffix(".json")
    rows = map_path.read_text().splitlines()
    zone_text = json_path.read_text()
    zone = json.loads(zone_text)
    if "b" in zone["legend"] and zone["legend"]["b"] != MARKER:
        raise ValueError("Conflicting beacon legend")
    for y in range(32):
        for x in range(32):
            marker = (x, y) == (24, 11)
            if not marker and not on_route(256 + x, 64 + y):
                continue
            glyph = "b" if marker else "p"
            if rows[y][x] not in (".", ",", glyph):
                raise ValueError(f"Landmark would cover tile {x},{y}")
            rows[y] = rows[y][:x] + glyph + rows[y][x + 1:]
    if "b" not in zone["legend"]:
        entry = json.dumps(MARKER, separators=(", ", ": "))
        zone_text = zone_text.replace('  "legend": {\n', f'  "legend": {{\n    "b": {entry},\n', 1)
    map_path.write_text("\n".join(rows) + "\n")
    json_path.write_text(zone_text)


if __name__ == "__main__":
    main()
