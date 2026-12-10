#!/usr/bin/env python3

import json
from pathlib import Path


DIRECTORY = Path("data/zones/floor1")
ROAD = {"type": "path", "walkable": True}
MARKER = {"type": "grass", "walkable": True, "decor": "rubble"}


def on_route(x: int, y: int) -> bool:
    return (x in (228, 229) and 21 <= y <= 51) or (17 <= y <= 21 and abs(x - 229) + abs(y - 19) <= 3)


def main() -> None:
    for chunk_y in (0, 1):
        stem = DIRECTORY / f"chunk_x7_y{chunk_y}"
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
                wx, wy = 224 + x, chunk_y * 32 + y
                marker = (wx, wy) in ((225, 17), (233, 17), (225, 21), (233, 21))
                if not on_route(wx, wy) and not marker:
                    continue
                glyph = "r" if marker else "p"
                if rows[y][x] not in (".", ",", glyph):
                    raise ValueError(f"Landmark would cover {stem} tile {x},{y}")
                rows[y] = rows[y][:x] + glyph + rows[y][x + 1:]
        for glyph, definition in legends.items():
            if any(glyph in row for row in rows) and glyph not in zone["legend"]:
                entry = json.dumps(definition, separators=(", ", ": "))
                zone_text = zone_text.replace('  "legend": {\n', f'  "legend": {{\n    "{glyph}": {entry},\n', 1)
        map_path.write_text("\n".join(rows) + "\n")
        json_path.write_text(zone_text)


if __name__ == "__main__":
    main()
