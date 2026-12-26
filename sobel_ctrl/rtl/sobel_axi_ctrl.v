// ============================================================================
// sobel_axi_ctrl : Sobel 加速器的 AXI4-Lite 控制介面
//
// 位址  名稱     位元       讀寫  說明
// 0x00  CTRL     [0]        W     寫 1 啟動一次 (自動清除，讀回永遠是 0)
//                [1]        R/W   軟體 reset，1 = 核心保持在 reset
//                [3:2]      R/W   版本選擇 0=模板 1=加速 2=面積
// 0x04  STATUS   [0]        R     done，全部啟用的核心都完成 (維持到下次 start)
//                [1]        R     busy，運算中
//                [7:4]      R     各核心的 done
// 0x08  CYCLES   [31:0]     R     從 start 到全部完成的 clock 數
// 0x0C  CORE_EN  [3:0]      R/W   啟用哪些核心，reset 後 = 0001
// 0x10  ID       [31:0]     R     固定 0x50BE0001，用來確認 IP 有接通
// ============================================================================
`timescale 1ns / 1ps

module sobel_axi_ctrl #(
    // 0: core_start 只維持 1 個 clock
    // 1: core_start 維持到該核心 done 為止 (給需要準位 start 的核心)
    parameter integer START_HOLD = 0
)(
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 s_axi_aclk CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi, ASSOCIATED_RESET s_axi_aresetn" *)
    input  wire        s_axi_aclk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 s_axi_aresetn RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire        s_axi_aresetn,

    // ---- AXI4-Lite slave ----
    input  wire [4:0]  s_axi_awaddr,
    input  wire [2:0]  s_axi_awprot,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output wire [1:0]  s_axi_bresp,
    output reg         s_axi_bvalid,
    input  wire        s_axi_bready,
    input  wire [4:0]  s_axi_araddr,
    input  wire [2:0]  s_axi_arprot,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,
    output reg  [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output reg         s_axi_rvalid,
    input  wire        s_axi_rready,

    // ---- 接到 conv 核心 / 四核頂層 ----
    output reg         core_rst_n,   // active-low，硬體 reset 或軟體 reset 時為 0
    output wire [3:0]  core_start,   // 每個核心一條
    output reg  [1:0]  core_mode,    // 版本選擇，運算中不會改變
    input  wire [3:0]  core_done     // 每個核心一條，脈衝或準位都可以
);

    localparam [2:0] A_CTRL = 3'd0, A_STATUS = 3'd1, A_CYCLES = 3'd2,
                     A_CORE_EN = 3'd3, A_ID = 3'd4;
    localparam [31:0] ID_VALUE = 32'h50BE_0001;

    assign s_axi_bresp = 2'b00;
    assign s_axi_rresp = 2'b00;

    // ------------------------------------------------------------------
    // 寫入通道：位址和資料可能不同時到，各自先收下，兩個都到了才寫
    // ------------------------------------------------------------------
    reg        aw_full, w_full;
    reg [2:0]  aw_idx;
    reg [31:0] w_data;
    reg [3:0]  w_strb;

    assign s_axi_awready = ~aw_full;
    assign s_axi_wready  = ~w_full;

    wire wr_en = aw_full & w_full & (~s_axi_bvalid | s_axi_bready);

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            aw_full      <= 1'b0;
            w_full       <= 1'b0;
            aw_idx       <= 3'd0;
            w_data       <= 32'd0;
            w_strb       <= 4'd0;
            s_axi_bvalid <= 1'b0;
        end
        else begin
            if (s_axi_awvalid & s_axi_awready) begin
                aw_full <= 1'b1;
                aw_idx  <= s_axi_awaddr[4:2];
            end
            else if (wr_en)
                aw_full <= 1'b0;

            if (s_axi_wvalid & s_axi_wready) begin
                w_full <= 1'b1;
                w_data <= s_axi_wdata;
                w_strb <= s_axi_wstrb;
            end
            else if (wr_en)
                w_full <= 1'b0;

            if (wr_en)
                s_axi_bvalid <= 1'b1;
            else if (s_axi_bready)
                s_axi_bvalid <= 1'b0;
        end
    end

    // 用到的欄位都在最低的 byte，所以只看 wstrb[0]
    wire wr_ctrl    = wr_en & w_strb[0] & (aw_idx == A_CTRL);
    wire wr_core_en = wr_en & w_strb[0] & (aw_idx == A_CORE_EN);

    // ------------------------------------------------------------------
    // 設定暫存器
    // ------------------------------------------------------------------
    reg       soft_rst;
    reg [1:0] mode_reg;
    reg [3:0] core_en_reg;

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            soft_rst    <= 1'b0;
            mode_reg    <= 2'd0;
            core_en_reg <= 4'b0001;
        end
        else begin
            if (wr_ctrl) begin
                soft_rst <= w_data[1];
                mode_reg <= w_data[3:2];
            end
            if (wr_core_en)
                core_en_reg <= w_data[3:0];
        end
    end

    // ------------------------------------------------------------------
    // 啟動、完成、計時
    // ------------------------------------------------------------------
    reg        busy, done;
    reg        start_pulse;
    reg [3:0]  active_en;     // start 當下啟用的核心
    reg [3:0]  done_sticky;   // 記住每個核心的 done
    reg [3:0]  core_done_d;   // 上一拍的 core_done
    reg [31:0] cycles;

    // 忙碌中、reset 中、或沒有啟用任何核心時，忽略 start
    wire start_req = wr_ctrl & w_data[0] & ~w_data[1]
                     & ~soft_rst & ~busy & (|core_en_reg);

    // 只看上升緣，才不會把「上一次運算留下的 done 準位」當成這次的
    wire [3:0] done_now = done_sticky | (core_done & ~core_done_d & active_en);
    wire       all_done = (done_now == active_en);

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn || soft_rst) begin
            core_rst_n  <= 1'b0;
            core_mode   <= 2'd0;
            core_done_d <= 4'd0;
            start_pulse <= 1'b0;
            busy        <= 1'b0;
            done        <= 1'b0;
            active_en   <= 4'd0;
            done_sticky <= 4'd0;
            cycles      <= 32'd0;
        end
        else begin
            core_rst_n  <= 1'b1;
            core_done_d <= core_done;
            start_pulse <= start_req;

            if (start_req) begin
                busy        <= 1'b1;
                done        <= 1'b0;
                active_en   <= core_en_reg;
                core_mode   <= w_data[3:2];
                done_sticky <= 4'd0;
                cycles      <= 32'd0;
            end
            else if (busy) begin
                done_sticky <= done_now;
                if (all_done) begin
                    busy <= 1'b0;
                    done <= 1'b1;
                end
                else
                    cycles <= cycles + 32'd1;
            end
        end
    end

    assign core_start = (START_HOLD != 0) ? (active_en & ~done_sticky & {4{busy}})
                                          : (active_en & {4{start_pulse}});

    // ------------------------------------------------------------------
    // 讀取通道
    // ------------------------------------------------------------------
    assign s_axi_arready = ~s_axi_rvalid;

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            s_axi_rvalid <= 1'b0;
            s_axi_rdata  <= 32'd0;
        end
        else if (s_axi_arvalid & s_axi_arready) begin
            s_axi_rvalid <= 1'b1;
            case (s_axi_araddr[4:2])
                A_CTRL:    s_axi_rdata <= {28'd0, mode_reg, soft_rst, 1'b0};
                A_STATUS:  s_axi_rdata <= {24'd0, done_sticky, 2'b00, busy, done};
                A_CYCLES:  s_axi_rdata <= cycles;
                A_CORE_EN: s_axi_rdata <= {28'd0, core_en_reg};
                A_ID:      s_axi_rdata <= ID_VALUE;
                default:   s_axi_rdata <= 32'd0;
            endcase
        end
        else if (s_axi_rready)
            s_axi_rvalid <= 1'b0;
    end

endmodule
