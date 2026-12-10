#!/usr/bin/env python3
"""Open the southwest court after restoring the authored Floor 1 changes.

Run from the repository root: python3 tools/apply_floor1_southwest_court.py
The existing town floor atlas supplies the paving.
"""

from pathlib import Path


MAP = Path("data/zones/floor1/chunk_x2_y2.map")
FACADE = ("12222223", "45555556", "77777777", "78777777", "77778777", "77797777")


def main() -> None:
    rows = MAP.read_text().splitlines()
    for y, facade in enumerate(FACADE, 22):
        current = rows[y][2:10]
        if current not in (facade, "TTTTTTTT"):
            raise ValueError(f"Unexpected court facade at row {y}: {current}")
        rows[y] = rows[y][:2] + "TTTTTTTT" + rows[y][10:]
    MAP.write_text("\n".join(rows) + "\n")


if __name__ == "__main__":
    main()
