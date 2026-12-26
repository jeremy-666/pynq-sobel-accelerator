"""上板介面測試：搭配 vivado/build_test.tcl 產生的 bitstream (接假核心)
在 PYNQ 上執行：sudo -E python3 test_on_board.py
"""
from sobel_ctrl import SobelCtrl

DELAY = [1000, 2000, 3000, 4000]     # 和 dummy_core4 的 D0~D3 相同


def run_tests(ctrl):
    ctrl.reset()
    assert ctrl.status() == {"done": False, "busy": False, "core_done": 0}
    for cores in range(1, 16):
        for mode in (0, 1, 2):
            expect = max(d for i, d in enumerate(DELAY) if cores >> i & 1)
            cycles, ms = ctrl.run(mode, cores)
            assert cycles == expect, f"cores={cores:04b}: {cycles} != {expect}"
            assert ctrl.status() == {"done": True, "busy": False, "core_done": cores}
        print(f"cores={cores:04b}  {cycles} clocks  {ms:.3f} ms  OK")
    for _ in range(1000):
        assert ctrl.run(0, 1)[0] == DELAY[0]
    print("連續啟動 1000 次 OK\n全部通過")


if __name__ == "__main__":
    from pynq import MMIO, Overlay
    ol = Overlay("sobel_ctrl_test.bit")
    info = ol.ip_dict["ctrl"]
    run_tests(SobelCtrl(MMIO(info["phys_addr"], info["addr_range"])))
