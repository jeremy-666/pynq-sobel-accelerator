import numpy as np


def sobel(img):
    h, w = img.shape
    p = np.pad(img.astype(np.int32), 1, mode="constant")

    def shift(r, c):
        return p[r:r + h, c:c + w]

    gx = (shift(0, 0) + 2 * shift(1, 0) + shift(2, 0)
          - shift(0, 2) - 2 * shift(1, 2) - shift(2, 2))
    gy = (shift(0, 0) + 2 * shift(0, 1) + shift(0, 2)
          - shift(2, 0) - 2 * shift(2, 1) - shift(2, 2))
    return np.minimum(np.abs(gx) + np.abs(gy), 255).astype(np.uint32)


def run_tiles(tiles):
    return np.stack([sobel(t) for t in tiles])
