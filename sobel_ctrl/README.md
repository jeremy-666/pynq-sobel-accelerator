# AXI-Lite 控制與 IP 封裝（第 2 組，楊元碩）

Python 透過這個 IP 啟動 Sobel 核心、得知是否完成、讀取硬體計時。

## 檔案安排

```
sobel_ctrl/
├── README.md                    本說明
├── rtl/                         硬體程式碼
│   ├── sobel_axi_ctrl.v         控制 IP 本體
│   └── dummy_core4.v            測試用假核心，正式版不會用到
├── sim/
│   └── tb_sobel_axi_ctrl.v      模擬測試，自動比對
├── vivado/
│   ├── package_ip.tcl           封裝 IP，產生 ip_repo/
│   └── build_test.tcl           產生測試用 bitstream
├── python/
│   ├── sobel_ctrl.py            Python 驅動程式
│   └── test_on_board.py         上板測試
└── ip_repo/                     封裝好的 IP（跑完 package_ip.tcl 才會出現）
```

| 你負責 | 先看 |
|---|---|
| conv 核心、四核頂層 | 下面的「接到核心的訊號」 |
| 系統整合 | `ip_repo/` 和「使用步驟」最後一段 |
| 板端 Python | 「暫存器表」和 `python/sobel_ctrl.py` |
| 模擬驗證 | `sim/`，可用 `rtl/dummy_core4.v` 代替真核心 |

## 暫存器表

| 位址 | 名稱 | 位元 | 讀寫 | 說明 |
|---|---|---|---|---|
| 0x00 | CTRL | [0] | W | 寫 1 啟動一次，自動清除 |
| | | [1] | R/W | 軟體 reset，寫 1 再寫 0 |
| | | [3:2] | R/W | 版本：0 模板、1 加速、2 面積 |
| 0x04 | STATUS | [0] | R | done：啟用的核心全部完成，維持到下次 start |
| | | [1] | R | busy：運算中 |
| | | [7:4] | R | 各核心的 done |
| 0x08 | CYCLES | [31:0] | R | 從 start 到全部完成的 clock 數 |
| 0x0C | CORE_EN | [3:0] | R/W | 啟用哪些核心，預設 0001 |
| 0x10 | ID | [31:0] | R | 固定 0x50BE0001，確認 IP 有接通 |

運算中再寫 start 會被忽略；運算中改版本或 CORE_EN，下次 start 才生效。

## 接到核心的訊號

| 訊號 | 方向 | 行為 |
|---|---|---|
| core_rst_n | 輸出 | active-low，硬體或軟體 reset 時為 0 |
| core_start[3:0] | 輸出 | 每個核心一條，預設亮 1 個 clock |
| core_mode[1:0] | 輸出 | 版本選擇，運算中不變 |
| core_done[3:0] | 輸入 | 每個核心一條，亮一拍或持續為 1 都可以 |

- 單核版本：只接 bit 0，core_done[3:1] 接 0，CORE_EN 維持 0001。
- 核心需要「start 一直為 1 直到 done」時，把 IP 參數 START_HOLD 設成 1。
- 核心要和 s_axi_aclk 用同一個 clock。
- done 必須由 0 變 1 才算完成。若 done 持續為 1，核心收到 start 後要先把它降回 0。

## 使用步驟

1. 模擬：
   `cd sim && iverilog -g2005-sv -o t tb_sobel_axi_ctrl.v ../rtl/sobel_axi_ctrl.v ../rtl/dummy_core4.v && vvp t`
   最後要看到 ALL PASS。也可以把三個檔案加進 Vivado 專案跑 simulation。
2. 封裝：`cd vivado && vivado -mode batch -source package_ip.tcl`
   產生 ip_repo/sobel_axi_ctrl，交給系統整合的組員。
3. 測試用 bitstream：`vivado -mode batch -source build_test.tcl`
   產生 python/sobel_ctrl_test.bit 和 .hwh（接的是假核心）。
4. 上板：把 python 資料夾整個傳到 PYNQ，執行 `sudo -E python3 test_on_board.py`，最後要看到「全部通過」。

整合時，在 Block Design 加入 Sobel AXI-Lite Control，把 s_axi 接到 PS 的 M_AXI_GP0，再接上面四組核心訊號。
