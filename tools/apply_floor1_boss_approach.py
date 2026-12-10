#!/usr/bin/env python3

from pathlib import Path


def main() -> None:
    path = Path("data/zones/floor1/chunk_x5_y3.map")
    rows = path.read_text().splitlines()
    for y in range(32):
        for x in range(32):
            wx, wy = 160 + x, 96 + y
            route = (166 <= wx <= 174 and wy in (108, 109)) or (wx in (166, 167) and 110 <= wy <= 124)
            if not route:
                continue
            if rows[y][x] not in (".", ",", "p"):
                raise ValueError(f"Approach would cover tile {wx},{wy}")
            rows[y] = rows[y][:x] + "p" + rows[y][x + 1:]
    path.write_text("\n".join(rows) + "\n")


if __name__ == "__main__":
    main()
