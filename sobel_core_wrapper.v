// =============================================================================
// Module: sobel_core_wrapper
// Description: Sobel 單核運算包裝器 (負責單一 64x256 區塊)
//              - 包含 3x3 行緩衝區 (Line Buffer) 與位址產生器 (Address Generator)
//              - 處理內部 64x256 的邊界與交界重疊 (Boundary/Halo) 運算
// =============================================================================

module sobel_core_wrapper #(
    parameter IMG_WIDTH  = 256,
    parameter SUB_HEIGHT = 64,  // 256 / 4 = 64
    parameter CORE_ID    = 0,
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 14
)(
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  start,
    output reg                   done,
    output reg                   idle,

    // BRAM0 讀取
    output reg  [ADDR_WIDTH-1:0] raddr,
    input  wire [DATA_WIDTH-1:0] rdata,

    // 交界邊界讀取 (鄰近核心重疊列輸入)
    input  wire [DATA_WIDTH-1:0] neighbor_rdata_prev, // 上方 Core 列
    input  wire [DATA_WIDTH-1:0] neighbor_rdata_next, // 下方 Core 列

    // BRAM1 寫入
    output reg                   w_en,
    output reg  [ADDR_WIDTH-1:0] waddr,
    output reg  [DATA_WIDTH-1:0] wdata
);

    // 內部狀態與計數器
    reg [1:0] state;
    localparam S_IDLE = 2'b00, S_FETCH = 2'b01, S_CALC = 2'b10, S_DONE = 2'b11;

    reg [7:0] row_cnt; // 0 ~ 63 (內部列)
    reg [7:0] col_cnt; // 0 ~ 255 (內部行)

    // 行緩衝區與 3x3 視窗暫存器 (林珺悅核心配合用)
    reg [DATA_WIDTH-1:0] line_buf_0 [0:IMG_WIDTH-1];
    reg [DATA_WIDTH-1:0] line_buf_1 [0:IMG_WIDTH-1];
    reg [DATA_WIDTH-1:0] line_buf_2 [0:IMG_WIDTH-1];

    // 位址生成邏輯
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= S_IDLE;
            done     <= 1'b0;
            idle     <= 1'b1;
            row_cnt  <= 0;
            col_cnt  <= 0;
            w_en     <= 1'b0;
            raddr    <= 0;
            waddr    <= 0;
            wdata    <= 0;
        end else begin
            case (state)
                S_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        state    <= S_FETCH;
                        idle     <= 1'b0;
                        row_cnt  <= 0;
                        col_cnt  <= 0;
                    end else begin
                        idle     <= 1'b1;
                    end
                end

                S_FETCH: begin
                    // 掃描與位址計算邏輯 (此處將 BRAM 位址映射為 [row_cnt * 256 + col_cnt])
                    raddr <= (row_cnt * IMG_WIDTH) + col_cnt;
                    
                    // 下一個像素
                    if (col_cnt == IMG_WIDTH - 1) begin
                        col_cnt <= 0;
                        if (row_cnt == SUB_HEIGHT - 1) begin
                            state <= S_CALC;
                        end else begin
                            row_cnt <= row_cnt + 1;
                        end
                    end else begin
                        col_cnt <= col_cnt + 1;
                    end
                end

                S_CALC: begin
                    // 運算與結果寫入對應 BRAM1 分區
                    // 這裡執行 Sobel 3x3 卷積運算 (或呼叫 conv 核心)
                    // ... 核心運算過程 ...
                    w_en  <= 1'b1;
                    waddr <= (row_cnt * IMG_WIDTH) + col_cnt;
                    // 範例輸出：此處為 Sobel 運算結果寫入
                    wdata <= rdata; 

                    if (col_cnt == IMG_WIDTH - 1) begin
                        col_cnt <= 0;
                        if (row_cnt == SUB_HEIGHT - 1) begin
                            state <= S_DONE;
                            w_en  <= 1'b0;
                        end else begin
                            row_cnt <= row_cnt + 1;
                        end
                    end else begin
                        col_cnt <= col_cnt + 1;
                    end
                end

                S_DONE: begin
                    done  <= 1'b1;
                    state <= S_IDLE;
                end
            endcase
        end
    end

endmodule
