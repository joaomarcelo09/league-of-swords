#!/usr/bin/env python3
"""Open the southeast court after restoring the authored Floor 1 changes.

Run from the repository root: python3 tools/apply_floor1_southeast_court.py
The existing town floor atlas supplies the paving.
"""

from pathlib import Path


MAP = Path("data/zones/floor1/chunk_x3_y2.map")
FACADE = ("12222223", "45555556", "77777777", "77877777", "77777877", "77779777")


def main() -> None:
    rows = MAP.read_text().splitlines()
    for y, facade in enumerate(FACADE, 22):
        current = rows[y][22:30]
        if current not in (facade, "TTTTTTTT"):
            raise ValueError(f"Unexpected court facade at row {y}: {current}")
        rows[y] = rows[y][:22] + "TTTTTTTT" + rows[y][30:]
    MAP.write_text("\n".join(rows) + "\n")


if __name__ == "__main__":
    main()
