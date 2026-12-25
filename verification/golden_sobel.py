
import numpy as np
from PIL import Image
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
INPUT_DIR = BASE_DIR / "testcases"
OUTPUT_DIR = BASE_DIR / "expected"

OUTPUT_DIR.mkdir(exist_ok=True)

# Sobel kernels
KERNEL_X = np.array([
    [1, 0, -1],
    [2, 0, -2],
    [1, 0, -1]
], dtype=np.int32)

KERNEL_Y = np.array([
    [1, 2, 1],
    [0, 0, 0],
    [-1, -2, -1]
], dtype=np.int32)


def sobel(image):
    height, width = image.shape

    # Convert to signed integers
    image = image.astype(np.int32)

    # Zero padding
    padded = np.pad(
        image,
        pad_width=1,
        mode="constant",
        constant_values=0
    )

    output = np.zeros(
        (height, width),
        dtype=np.uint8
    )

    # Calculate every output pixel
    for y in range(height):
        for x in range(width):

            region = padded[y:y+3, x:x+3]

            gx = np.sum(region * KERNEL_X)
            gy = np.sum(region * KERNEL_Y)

            magnitude = abs(gx) + abs(gy)

            output[y, x] = min(magnitude, 255)

    return output


def save_output(name, image):

    Image.fromarray(image).save(
        OUTPUT_DIR / f"{name}_golden.png"
    )

    with open(
        OUTPUT_DIR / f"{name}_golden.hex", "w"
    ) as f:

        for pixel in image.flatten():
            f.write(f"{int(pixel):08X}\n")


# Process all test images
for path in sorted(INPUT_DIR.glob("*.png")):

    image = np.array(
        Image.open(path).convert("L")
    )

    result = sobel(image)

    save_output(path.stem, result)

    print(f"Processed: {path.stem}")
    print(f"  Shape: {result.shape}")
    print(f"  Min: {result.min()}")
    print(f"  Max: {result.max()}")
    print(f"  Nonzero pixels: {np.count_nonzero(result)}")

print("All golden outputs generated successfully.")
