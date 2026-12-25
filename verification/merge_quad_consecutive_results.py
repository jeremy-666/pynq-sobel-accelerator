import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from software.image_tiles import merge_tiles

RESULT_DIR = ROOT / "verification" / "results"

TILE = 129
PIXELS = TILE * TILE


def read_hex(path):

    values = []

    with open(path, "r") as f:

        for line in f:

            line = line.split("//", 1)[0].strip()

            if line:

                value = int(line, 16)

                if not 0 <= value <= 255:
                    raise ValueError(
                        f"Invalid pixel value: {value}"
                    )

                values.append(value)

    if len(values) != PIXELS:

        raise ValueError(
            f"{path}: expected {PIXELS} pixels, "
            f"got {len(values)}"
        )

    return np.array(
        values, dtype=np.uint32
    ).reshape(TILE, TILE)


if len(sys.argv) != 2:

    print("Usage: py merge_quad_results.py CASE_NAME")

    sys.exit(1)


case = sys.argv[1]

tiles = []

for core in range(4):

    path = RESULT_DIR / f"{case}_quad_consecutive_core{core}.hex"

    tile = read_hex(path)

    tiles.append(tile)

    print(f"Core {core}: {tile.shape}")


tiles = np.stack(tiles)

merged = merge_tiles(tiles)

output_file = RESULT_DIR / f"{case}_quad_consecutive.hex"

with open(output_file, "w") as f:

    for pixel in merged.flatten():

        f.write(f"{int(pixel):08x}\n")


print("=" * 50)
print("QUAD MERGE COMPLETED")
print("Merged shape:", merged.shape)
print("Total pixels:", merged.size)
print("Output:", output_file)
