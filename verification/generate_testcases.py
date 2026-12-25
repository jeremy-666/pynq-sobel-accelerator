
import numpy as np
from PIL import Image
from pathlib import Path

WIDTH = 256
HEIGHT = 256

BASE_DIR = Path(__file__).resolve().parent
OUTPUT_DIR = BASE_DIR / "testcases"
OUTPUT_DIR.mkdir(exist_ok=True)


def save_case(name, image):
    # Save PNG image
    Image.fromarray(image).save(
        OUTPUT_DIR / f"{name}.png"
    )

    # Save hexadecimal pixel data
    with open(OUTPUT_DIR / f"{name}.hex", "w") as f:
        for pixel in image.flatten():
            f.write(f"{int(pixel):08X}\n")

    print(f"Generated: {name}")


# Case 1: Uniform grayscale image
case1 = np.full(
    (HEIGHT, WIDTH), 128, dtype=np.uint8
)
save_case("case1_uniform", case1)


# Case 2: Vertical black-white boundary
case2 = np.zeros(
    (HEIGHT, WIDTH), dtype=np.uint8
)
case2[:, WIDTH // 2:] = 255
save_case("case2_edge", case2)


# Case 3: Reproducible random image
rng = np.random.default_rng(42)

case3 = rng.integers(
    0, 256,
    size=(HEIGHT, WIDTH),
    dtype=np.uint8
)
save_case("case3_random", case3)

print("All testcases generated successfully.")
