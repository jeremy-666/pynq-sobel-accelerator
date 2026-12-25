// =============================================================================
// Project: Sobel Edge Detection Hardware Accelerator on PYNQ-Z2
// Module: sobel_quad_top_mem
// Engineer: 曹祖銘 (Tsao Tsu-Ming)
// Description: 四核頂層與分區記憶體控制器 (Quad-core Top & Memory Partitioning)
//              - 處理 256x256 灰階影像分區 (4 塊平行運算: 4 cores, 每區 64x256)
//              - BRAM 分區位址管理與交界處理 (Boundary/Halo overlapping address handling)
//              - 四核啟動 (start) 與完成 (done) 狀態整合
// =============================================================================

module sobel_quad_top_mem #(
    parameter IMG_WIDTH  = 256,
    parameter IMG_HEIGHT = 256,
    parameter PIXEL_DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 16 // 256*256 = 65536 = 16-bit address
)(
    input  wire                         clk,
    input  wire                         rst_n,

    // AXI-Lite 控制介面 (來自楊元碩負責的 AXI-Lite 介面)
    input  wire                         ap_start,
    output reg                          ap_done,
    output reg                          ap_idle,
    output reg                          ap_ready,

    // CDMA / Host 讀寫 BRAM0 影像輸入介面
    input  wire                         ext_bram0_we,
    input  wire [ADDR_WIDTH-1:0]        ext_bram0_addr,
    input  wire [PIXEL_DATA_WIDTH-1:0]  ext_bram0_din,
    output wire [PIXEL_DATA_WIDTH-1:0]  ext_bram0_dout,

    // CDMA / Host 讀取 BRAM1 影像輸出介面
    input  wire                         ext_bram1_we,
    input  wire [ADDR_WIDTH-1:0]        ext_bram1_addr,
    input  wire [PIXEL_DATA_WIDTH-1:0]  ext_bram1_din,
    output wire [PIXEL_DATA_WIDTH-1:0]  ext_bram1_dout
);

    // =========================================================================
    // 1. 分區規格定義 (4 塊平行運算，每核處理 64 列 x 256 行)
    // =========================================================================
    // 總像素：256 * 256 = 65,536 像素
    // 4 區塊縱向分割（Rows 0-63, 64-127, 128-191, 192-255）
    // 每區基礎大小：64 * 256 = 16,384 像素 (14-bit address)
    // 考量 Sobel 3x3 邊界：
    // - Core 0: 處理 Row 0   ~ 63   (需讀取 Row 0~64, 共 65x256 像素)
    // - Core 1: 處理 Row 64  ~ 127  (需讀取 Row 63~128, 共 66x256 像素)
    // - Core 2: 處理 Row 128 ~ 191  (需讀取 Row 127~192, 共 66x256 像素)
    // - Core 3: 處理 Row 192 ~ 255  (需讀取 Row 191~255, 共 65x256 像素)
    // =========================================================================

    localparam SUB_ADDR_WIDTH = 14; // 16384 words per core

    // 控制狀態機
    localparam ST_IDLE       = 3'b000,
               ST_START_CORES= 3'b001,
               ST_RUNNING    = 3'b010,
               ST_DONE       = 3'b011;

    reg [2:0] state, next_state;

    // 四核控制信號
    reg  [3:0] core_start;
    wire [3:0] core_done;
    wire [3:0] core_idle;

    // 核心內部記憶體訊號線 (Core 與 BRAM0 讀取 / BRAM1 寫入)
    wire [SUB_ADDR_WIDTH-1:0] core_raddr [0:3];
    wire [PIXEL_DATA_WIDTH-1:0] core_rdata [0:3];
    
    wire                      core_w_en  [0:3];
    wire [SUB_ADDR_WIDTH-1:0] core_waddr [0:3];
    wire [PIXEL_DATA_WIDTH-1:0] core_wdata [0:3];

    // =========================================================================
    // 2. BRAM 分區與定址路由 (BRAM0: 輸入, BRAM1: 輸出)
    // =========================================================================
    wire [3:0] bram0_we_demux;
    wire [3:0] bram1_we_demux;
    wire [SUB_ADDR_WIDTH-1:0] bram0_ext_addr_offset;
    wire [SUB_ADDR_WIDTH-1:0] bram1_ext_addr_offset;
    
    // 位址解碼：高 2 位元 [15:14] 決定哪一個 BRAM 區塊 (0~3)
    assign bram0_we_demux = (ext_bram0_we) ? (4'b0001 << ext_bram0_addr[15:14]) : 4'b0000;
    assign bram1_we_demux = (ext_bram1_we) ? (4'b0001 << ext_bram1_addr[15:14]) : 4'b0000;
    assign bram0_ext_addr_offset = ext_bram0_addr[SUB_ADDR_WIDTH-1:0];
    assign bram1_ext_addr_offset = ext_bram1_addr[SUB_ADDR_WIDTH-1:0];

    // 各區塊 BRAM 讀取輸出匯總給外部讀取用
    wire [PIXEL_DATA_WIDTH-1:0] bram0_dout_parts [0:3];
    wire [PIXEL_DATA_WIDTH-1:0] bram1_dout_parts [0:3];

    assign ext_bram0_dout = bram0_dout_parts[ext_bram0_addr[15:14]];
    assign ext_bram1_dout = bram1_dout_parts[ext_bram1_addr[15:14]];

    // 實例化 4 個分區 BRAM0 (輸入影像 BRAM)
    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : gen_bram_partition
            // BRAM0: 雙埠 (Port A 給外部 CDMA/Host 寫入讀取; Port B 給各核心平行讀取)
            bram_dual_port #(
                .DATA_WIDTH(PIXEL_DATA_WIDTH),
                .ADDR_WIDTH(SUB_ADDR_WIDTH),
                .DEPTH(16384)
            ) bram0_inst (
                .clk    (clk),
                // Port A: 外部 CDMA 寫入/讀取
                .wea    (bram0_we_demux[i]),
                .addra  (bram0_ext_addr_offset),
                .dina   (ext_bram0_din),
                .douta  (bram0_dout_parts[i]),
                // Port B: Sobel Core 平行讀取
                .web    (1'b0),
                .addrb  (core_raddr[i]),
                .dinb   ({PIXEL_DATA_WIDTH{1'b0}}),
                .doutb  (core_rdata[i])
            );

            // BRAM1: 雙埠 (Port A 給核心寫入邊緣偵測結果; Port B 給外部 CDMA 讀回)
            bram_dual_port #(
                .DATA_WIDTH(PIXEL_DATA_WIDTH),
                .ADDR_WIDTH(SUB_ADDR_WIDTH),
                .DEPTH(16384)
            ) bram1_inst (
                .clk    (clk),
                // Port A: Core 寫入端
                .wea    (core_w_en[i]),
                .addra  (core_waddr[i]),
                .dina   (core_wdata[i]),
                .douta  (),
                // Port B: 外部 CDMA 讀出端
                .web    (bram1_we_demux[i]),
                .addrb  (bram1_ext_addr_offset),
                .dinb   (ext_bram1_din),
                .doutb  (bram1_dout_parts[i])
            );
        end
    endgenerate

    // =========================================================================
    // 3. 四核狀態整合狀態機 (Quad-Core FSM & Synchronization)
    // =========================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= ST_IDLE;
        end else begin
            state <= next_state;
        end
    end

    always @(*) begin
        next_state = state;
        case (state)
            ST_IDLE: begin
                if (ap_start)
                    next_state = ST_START_CORES;
            end
            ST_START_CORES: begin
                next_state = ST_RUNNING;
            end
            ST_RUNNING: begin
                // 當 4 個核心全部完成 (core_done 全為 1)
                if (core_done == 4'b1111)
                    next_state = ST_DONE;
            end
            ST_DONE: begin
                next_state = ST_IDLE;
            end
            default: next_state = ST_IDLE;
        endcase
    end

    // 控制輸出與訊號同步
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            core_start <= 4'b0000;
            ap_done    <= 1'b0;
            ap_idle    <= 1'b1;
            ap_ready   <= 1'b1;
        end else begin
            case (state)
                ST_IDLE: begin
                    core_start <= 4'b0000;
                    ap_done    <= 1'b0;
                    ap_idle    <= 1'b1;
                    ap_ready   <= 1'b1;
                end
                ST_START_CORES: begin
                    core_start <= 4'b1111; // 同時啟動 4 個核心
                    ap_idle    <= 1'b0;
                    ap_ready   <= 1'b0;
                end
                ST_RUNNING: begin
                    core_start <= 4'b0000; // 觸發後拉低
                    ap_idle    <= 1'b0;
                    ap_ready   <= 1'b0;
                end
                ST_DONE: begin
                    ap_done    <= 1'b1;
                    ap_idle    <= 1'b1;
                    ap_ready   <= 1'b1;
                end
            endcase
        end
    end

    // =========================================================================
    // 4. 四核實例化 (配合林珺悅負責的 conv 運算核心與加速模組)
    // =========================================================================
    genvar c;
    generate
        for (c = 0; c < 4; c = c + 1) begin : gen_sobel_cores
            sobel_core_wrapper #(
                .IMG_WIDTH(256),
                .SUB_HEIGHT(64), // 每核處理 64 列
                .CORE_ID(c)
            ) u_sobel_core (
                .clk        (clk),
                .rst_n      (rst_n),
                .start      (core_start[c]),
                .done       (core_done[c]),
                .idle       (core_idle[c]),

                // 讀取 BRAM0 介面
                .raddr      (core_raddr[c]),
                .rdata      (core_rdata[c]),

                // 鄰近核心交界資料交換 (Halo row data exchange)
                .neighbor_rdata_prev ( (c > 0) ? core_rdata[c-1] : {PIXEL_DATA_WIDTH{1'b0}} ),
                .neighbor_rdata_next ( (c < 3) ? core_rdata[c+1] : {PIXEL_DATA_WIDTH{1'b0}} ),

                // 寫入 BRAM1 介面
                .w_en       (core_w_en[c]),
                .waddr      (core_waddr[c]),
                .wdata      (core_wdata[c])
            );
        end
    endgenerate

endmodule
