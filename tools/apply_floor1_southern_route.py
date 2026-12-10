#!/usr/bin/env python3

import json
from pathlib import Path


DIRECTORY = Path("data/zones/floor1")
ROAD = {"type": "path", "walkable": True}
MARKER = {"type": "grass", "walkable": True, "decor": "bones"}


def main() -> None:
    for chunk_x, chunk_y in [(6, 2), (6, 3), (5, 3)]:
        stem = DIRECTORY / f"chunk_x{chunk_x}_y{chunk_y}"
        map_path = stem.with_suffix(".map")
        json_path = stem.with_suffix(".json")
        rows = map_path.read_text().splitlines()
        zone_text = json_path.read_text()
        zone = json.loads(zone_text)
        legends = {"p": ROAD, "b": MARKER}
        for glyph, definition in legends.items():
            if glyph in zone["legend"] and zone["legend"][glyph] != definition:
                raise ValueError(f"Conflicting legend in {json_path}: {glyph}")
        for y in range(32):
            for x in range(32):
                wx, wy = chunk_x * 32 + x, chunk_y * 32 + y
                route = (wx in (202, 203) and 65 <= wy <= 109) or (174 <= wx <= 203 and wy in (108, 109))
                marker = wx in (175, 176) and wy == 107
                if not route and not marker:
                    continue
                glyph = "p" if route else "b"
                if rows[y][x] not in (".", ",", glyph):
                    raise ValueError(f"Route would cover {stem} tile {x},{y}")
                rows[y] = rows[y][:x] + glyph + rows[y][x + 1:]
        for glyph, definition in legends.items():
            if any(glyph in row for row in rows) and glyph not in zone["legend"]:
                entry = json.dumps(definition, separators=(", ", ": "))
                zone_text = zone_text.replace('  "legend": {\n', f'  "legend": {{\n    "{glyph}": {entry},\n', 1)
        map_path.write_text("\n".join(rows) + "\n")
        json_path.write_text(zone_text)


if __name__ == "__main__":
    main()
