
import argparse
import numpy as np
from pathlib import Path

WIDTH = 256
HEIGHT = 256
TOTAL_PIXELS = WIDTH * HEIGHT


def read_hex(path):
    values = []

    with open(path, "r") as f:
        for line in f:
            line = line.split("//", 1)[0].strip()

            if line:
                value = int(line, 16)

                if not 0 <= value <= 255:
                    raise ValueError(
                        f"Invalid pixel value: {line}"
                    )

                values.append(value)

    if len(values) != TOTAL_PIXELS:
        raise ValueError(
            f"{path}: expected {TOTAL_PIXELS} pixels, "
            f"got {len(values)}"
        )

    return np.array(values, dtype=np.int32)


def compare(expected_path, actual_path):

    expected = read_hex(expected_path)
    actual = read_hex(actual_path)

    # Find all mismatched pixels
    mismatch = np.flatnonzero(expected != actual)

    error_count = len(mismatch)
    correct_count = TOTAL_PIXELS - error_count

    accuracy = correct_count / TOTAL_PIXELS * 100

    # Calculate pixel error
    difference = np.abs(expected - actual)

    print("=" * 50)
    print("SOBEL VERIFICATION REPORT")
    print("=" * 50)

    print(f"Expected: {expected_path}")
    print(f"Actual:   {actual_path}")
    print(f"Total pixels:     {TOTAL_PIXELS}")
    print(f"Correct pixels:   {correct_count}")
    print(f"Incorrect pixels: {error_count}")
    print(f"Accuracy:         {accuracy:.4f}%")
    print(f"Maximum error:    {difference.max()}")
    print(f"Mean error:       {difference.mean():.4f}")

    # Convert mismatch indices to coordinates
    rows = mismatch // WIDTH
    cols = mismatch % WIDTH

    # Check image boundaries
    boundary = (
        (rows == 0) |
        (rows == HEIGHT - 1) |
        (cols == 0) |
        (cols == WIDTH - 1)
    )

    # Check central partition boundaries
    seam = (
        (rows == HEIGHT // 2 - 1) |
        (rows == HEIGHT // 2) |
        (cols == WIDTH // 2 - 1) |
        (cols == WIDTH // 2)
    )

    print(f"Boundary errors:  {np.count_nonzero(boundary)}")
    print(f"Center seam errors: {np.count_nonzero(seam)}")

    if error_count == 0:
        print("RESULT: PASS")
        return True

    print("\nFirst 10 mismatches:")

    for index in mismatch[:10]:

        y = index // WIDTH
        x = index % WIDTH

        print(
            f"Pixel ({x}, {y}): "
            f"expected={expected[index]}, "
            f"actual={actual[index]}"
        )

    print("RESULT: FAIL")
    return False


if __name__ == "__main__":

    parser = argparse.ArgumentParser()

    parser.add_argument("expected", type=Path)
    parser.add_argument("actual", type=Path)

    args = parser.parse_args()

    try:
        passed = compare(args.expected, args.actual)
    except (OSError, ValueError) as error:
        print(f"ERROR: {error}")
        print("RESULT: FAIL")
        raise SystemExit(1)

    raise SystemExit(0 if passed else 1)