#!/usr/bin/env python3
"""Restore the east town route after the authored Floor 1 changes.

Run from the repository root: python3 tools/apply_floor1_east_town_route.py
The existing court paving supplies the route artwork.
"""

from pathlib import Path


DIRECTORY = Path("data/zones/floor1")
SEGMENTS = {
    3: [(y, 30, 31) for y in range(4, 28)] + [(5, 31, 32)],
    4: [(5, 0, 25), (4, 24, 25)],
}


def main() -> None:
    for chunk, segments in SEGMENTS.items():
        stem = DIRECTORY / f"chunk_x{chunk}_y2"
        map_path = stem.with_suffix(".map")
        json_path = stem.with_suffix(".json")
        rows = map_path.read_text().splitlines()
        zone_text = json_path.read_text()
        legend = '    "Q": {"type": "court_floor", "walkable": true, "safe": true},\n'
        if '"Q":' not in zone_text:
            zone_text = zone_text.replace('  "legend": {\n', '  "legend": {\n' + legend, 1)
        elif legend not in zone_text:
            raise ValueError(f"Conflicting route legend in {json_path}")
        for y, start, end in segments:
            current = rows[y][start:end]
            if any(tile not in "TQ" for tile in current):
                raise ValueError(f"Unexpected route tile in {stem} row {y}: {current}")
            rows[y] = rows[y][:start] + "Q" * (end - start) + rows[y][end:]
        map_path.write_text("\n".join(rows) + "\n")
        json_path.write_text(zone_text)


if __name__ == "__main__":
    main()
