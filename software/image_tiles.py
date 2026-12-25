"""
區塊編號：
    0 | 1
    --+--
    2 | 3
"""
import cv2
import numpy as np

SIZE = 256 
HALF = SIZE // 2 
TILE = HALF + 1 

STARTS = [(0, 0), (0, HALF - 1), (HALF - 1, 0), (HALF - 1, HALF - 1)]


def decode_image(data):
    """把上傳檔案的 bytes 解碼成 BGR 彩色圖。"""
    if not data:
        raise ValueError("檔案是空的")
    raw = np.frombuffer(data, dtype=np.uint8)
    img = cv2.imdecode(raw, cv2.IMREAD_COLOR) 
    if img is None:
        raise ValueError("無法讀取圖片，請改用 JPG 或 PNG")
    return img


def to_gray256(img):
    """置中裁成正方形，縮放到 256x256，再轉灰階。"""
    h, w = img.shape[:2]
    side = min(h, w)
    top = (h - side) // 2
    left = (w - side) // 2
    square = img[top:top + side, left:left + side]

    method = cv2.INTER_AREA if side > SIZE else cv2.INTER_LINEAR
    small = cv2.resize(square, (SIZE, SIZE), interpolation=method)

    return cv2.cvtColor(small, cv2.COLOR_BGR2GRAY)


def split_tiles(gray):
    """(256,256) uint8 -> (4,129,129) uint32，每個 32-bit word 放一個像素。"""
    if gray.shape != (SIZE, SIZE):
        raise ValueError("輸入必須是 256x256 灰階圖")
    tiles = np.zeros((4, TILE, TILE), dtype=np.uint32)
    for i, (r, c) in enumerate(STARTS):
        tiles[i] = gray[r:r + TILE, c:c + TILE]
    return tiles


def merge_tiles(results):
    """(4,129,129) 硬體結果 -> (256,256) uint8，丟掉重疊的那一排。"""
    if results.shape != (4, TILE, TILE):
        raise ValueError("硬體結果必須是 (4, 129, 129)")
    pixels = (results & 0xFF).astype(np.uint8)
    out = np.zeros((SIZE, SIZE), dtype=np.uint8)
    out[:HALF, :HALF] = pixels[0, :HALF, :HALF]
    out[:HALF, HALF:] = pixels[1, :HALF, 1:]
    out[HALF:, :HALF] = pixels[2, 1:, :HALF]
    out[HALF:, HALF:] = pixels[3, 1:, 1:]
    return out


def uploaded_bytes(value):
    """取出 FileUpload 的檔案內容（ipywidgets 7 是 dict，8 是 tuple）。"""
    files = list(value.values()) if isinstance(value, dict) else list(value)
    if not files:
        raise ValueError("請先選擇圖片")
    return bytes(files[-1]["content"])
