"""Sobel 控制 IP 的 Python 驅動程式 (PYNQ)

    from pynq import Overlay, MMIO
    from sobel_ctrl import SobelCtrl
    ol   = Overlay("sobel_ctrl_test.bit")
    info = ol.ip_dict["ctrl"]                 # Block Design 裡的 IP 名稱
    ctrl = SobelCtrl(MMIO(info["phys_addr"], info["addr_range"]))
    ctrl.run(mode=SobelCtrl.TEMPLATE, cores=0b0001)
"""
import time


class SobelCtrl:
    CTRL, STATUS, CYCLES, CORE_EN, ID = 0x00, 0x04, 0x08, 0x0C, 0x10
    ID_VALUE = 0x50BE0001
    TEMPLATE, FAST, AREA = 0, 1, 2

    def __init__(self, mmio, clk_hz=100_000_000):
        self.mmio = mmio
        self.clk_hz = clk_hz
        got = mmio.read(self.ID)
        if got != self.ID_VALUE:
            raise RuntimeError(f"ID 不對：讀到 {got:#010x}，請檢查位址和接線")

    def reset(self):
        """軟體 reset：中止運算並清掉 done"""
        self.mmio.write(self.CTRL, 0b10)
        self.mmio.write(self.CTRL, 0)

    def start(self, mode=0, cores=0b0001):
        if not 0 <= mode <= 3:
            raise ValueError("mode 必須是 0~3")
        if not 1 <= cores <= 0xF:
            raise ValueError("cores 必須是 0b0001~0b1111")
        if self.status()["busy"]:
            raise RuntimeError("還在運算中")
        self.mmio.write(self.CORE_EN, cores)
        self.mmio.write(self.CTRL, (mode << 2) | 1)

    def status(self):
        s = self.mmio.read(self.STATUS)
        return {"done": bool(s & 1), "busy": bool(s & 2), "core_done": (s >> 4) & 0xF}

    def wait(self, timeout=2.0):
        """等到 done，回傳硬體計時的 clock 數；逾時會指出哪些核心沒完成"""
        deadline = time.monotonic() + timeout
        while True:
            s = self.status()
            if s["done"]:
                return self.mmio.read(self.CYCLES)
            if time.monotonic() > deadline:
                raise TimeoutError(f"逾時，core_done = {s['core_done']:04b}")

    def run(self, mode=0, cores=0b0001, timeout=2.0):
        """啟動並等待完成，回傳 (clock 數, 毫秒)"""
        self.start(mode, cores)
        cycles = self.wait(timeout)
        return cycles, cycles / self.clk_hz * 1e3
