#!/usr/bin/env python3
"""Restore the town supply lane after the authored Floor 1 changes.

Run from the repository root: python3 tools/apply_floor1_supply_lane.py
The lane uses the existing court paving atlas.
"""

from pathlib import Path


MAP = Path("data/zones/floor1/chunk_x1_y1.map")


def main() -> None:
    rows = MAP.read_text().splitlines()
    for y, start, end in ((26, 13, 30), (27, 12, 18), (27, 29, 31)):
        current = rows[y][start:end]
        if any(tile not in "TQ" for tile in current):
            raise ValueError(f"Unexpected supply lane tile at row {y}: {current}")
        rows[y] = rows[y][:start] + "Q" * (end - start) + rows[y][end:]
    MAP.write_text("\n".join(rows) + "\n")


if __name__ == "__main__":
    main()
