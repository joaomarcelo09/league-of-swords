#!/usr/bin/env python3
"""Restore the workshop and apothecary street after the authored Floor 1 archive.

Run from the repository root: python3 tools/apply_floor1_workshop_street.py
The street uses the existing court paving atlas.
"""

from pathlib import Path


MAP = Path("data/zones/floor1/chunk_x2_y1.map")
ZONE = MAP.with_suffix(".json")
FACADE = ("12222223", "45555556", "77777777", "78777777", "77778777", "77797777")


def main() -> None:
    rows = MAP.read_text().splitlines()
    for y, facade in enumerate(FACADE, 4):
        current = rows[y][2:10]
        if current not in (facade, "QQQQQQQQ"):
            raise ValueError(f"Unexpected street facade at row {y}: {current}")
        rows[y] = rows[y][:2] + "QQQQQQQQ" + rows[y][10:]
    for y, start, end in ((10, 2, 10), (11, 2, 28), (12, 2, 28)):
        current = rows[y][start:end]
        if any(tile not in "TQ" for tile in current):
            raise ValueError(f"Unexpected street tile at row {y}: {current}")
        rows[y] = rows[y][:start] + "Q" * (end - start) + rows[y][end:]
    text = ZONE.read_text()
    marker = '    "R": {'
    legend = '    "Q": {\n      "type": "court_floor",\n      "walkable": true,\n      "safe": true\n    },\n'
    if '    "Q": {' not in text:
        text = text.replace(marker, legend + marker, 1)
    MAP.write_text("\n".join(rows) + "\n")
    ZONE.write_text(text)


if __name__ == "__main__":
    main()
