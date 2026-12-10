#!/usr/bin/env python3

from pathlib import Path


MAP = Path("data/zones/floor1/chunk_x7_y2.map")
OBJECTS = {(12, 18), (19, 18), (20, 16)}


def main() -> None:
    rows = MAP.read_text().splitlines()
    for y in range(32):
        for x in range(32):
            route = (11 <= x <= 20 and y in (19, 20)) or (x in (11, 12) and 16 <= y <= 20) or (x in (18, 19) and 15 <= y <= 20)
            if not route or (x, y) in OBJECTS:
                continue
            if rows[y][x] not in ".,p":
                raise ValueError(f"Clearing would cover tile {x},{y}")
            rows[y] = rows[y][:x] + "p" + rows[y][x + 1:]
    MAP.write_text("\n".join(rows) + "\n")


if __name__ == "__main__":
    main()
