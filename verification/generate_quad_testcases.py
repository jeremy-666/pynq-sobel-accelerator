import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from software.image_tiles import split_tiles

BASE = ROOT / "verification"

INPUT_DIR = BASE / "testcases"
TILE_DIR = BASE / "quad_testcases"

TILE_DIR.mkdir(parents=True, exist_ok=True)

CASES = [
    "case1_uniform",
    "case2_edge",
    "case3_random"
]

for case in CASES:

    image = np.array(
        Image.open(INPUT_DIR / f"{case}.png").convert("L")
    )

    tiles = split_tiles(image)

    print("=" * 50)
    print("Test case:", case)
    print("Original shape:", image.shape)
    print("Tiles shape:", tiles.shape)

    for core in range(4):

        tile = tiles[core]

        output_file = TILE_DIR / f"{case}_core{core}.hex"

        with open(output_file, "w") as f:

            for pixel in tile.flatten():

                f.write(f"{int(pixel):08x}\n")

        print(
            f"Core {core}: "
            f"{tile.shape}, "
            f"{tile.size} pixels"
        )

        print("Saved:", output_file.name)

print("=" * 50)
print("ALL QUAD TESTCASES GENERATED")