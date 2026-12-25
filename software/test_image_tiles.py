import os
import sys
import numpy as np
from image_tiles import decode_image, to_gray256, split_tiles, merge_tiles
from sobel_sim import run_tiles

def read_hex(path):
    with open(path) as f:
        values = [int(line, 16) & 0xFF for line in f if line.strip()]
    return np.array(values, dtype=np.uint8).reshape(256, 256)
    
failed = False
for n in (1, 2, 3):
    folder = os.path.join(sys.argv[1], "tb%d" % n)
    with open(os.path.join(folder, "input.png"), "rb") as f:
        gray = to_gray256(decode_image(f.read()))
    bad_in = np.count_nonzero(gray != read_hex(os.path.join(folder, "bram0_tb%d.hex" % n)))
    out = merge_tiles(run_tiles(split_tiles(gray)))
    bad_out = np.count_nonzero(out != read_hex(os.path.join(folder, "golden_tb%d.hex" % n)))
    print("tb%d: 前處理錯 %d 個, 最終結果錯 %d 個" % (n, bad_in, bad_out))
    failed = failed or bad_in > 0 or bad_out > 0
print("FAIL" if failed else "PASS")
sys.exit(1 if failed else 0)
