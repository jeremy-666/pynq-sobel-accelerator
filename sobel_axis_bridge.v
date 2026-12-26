`timescale 1ns / 1ps

// AXI DMA 串流 -> 四核 BRAM -> AXI DMA 串流。
// 搭配修正版 sobel_quad_top_mem.v、sobel_core_wrapper.v，以及原本 V4/BRAM。
//
// 一張圖是一個 packet：256*256 個 32-bit beats，低 8-bit 是灰階，
// TKEEP 每拍 4'b1111，只在最後一拍 TLAST=1。以完整原圖 raster 順序傳輸，
// 不在 Python 分塊。輸出高 24-bit 補零，同樣一張圖一個 packet。
//
// 控制接線：sobel_axi_ctrl.core_start/core_mode/core_done 整組直接連接。
// rst_n 接控制器 core_rst_n，時鐘與控制器、DMA stream、四核使用同一時鐘。
// CORE_EN 必須設 0001：slot0 代表整組四核串流工作，其餘 slot 不使用。
// core_mode 目前不切換版本；運算固定四核 V4。
//
// core_start[0] 先開放收圖；收到完整正確 packet 才啟動四核。
// 最後一筆輸出成功握手後才設 core_done[0]，維持到下次 start。
// 開始新工作前 core_start[0] 必須先回到 0，支援 pulse/held start。
//
// frame_error：0=無錯，1=TKEEP 錯誤，2=TLAST 提早，3=最後一拍缺 TLAST。
// 格式錯誤會停止收送且不回報成功；必須透過 rst_n reset 橋接與四核。
// 目前 frame_error 可接 ILA；控制器不含錯誤暫存器，host 會 timeout 後中止。
module sobel_axis_bridge #(
    parameter IMG_WIDTH = 256,
    parameter IMG_HEIGHT = 256,
    parameter ADDR_WIDTH = 16
)(
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 clk CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axis:m_axis, ASSOCIATED_RESET rst_n" *)
    input wire clk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 rst_n RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input wire rst_n,

    input wire [3:0] core_start,
    input wire [1:0] core_mode,
    output wire [3:0] core_done,
    output wire busy,
    output reg [2:0] frame_error,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 s_axis TDATA" *)
    input wire [31:0] s_axis_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 s_axis TKEEP" *)
    input wire [3:0] s_axis_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 s_axis TLAST" *)
    input wire s_axis_tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 s_axis TVALID" *)
    input wire s_axis_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 s_axis TREADY" *)
    output wire s_axis_tready,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 m_axis TDATA" *)
    output wire [31:0] m_axis_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 m_axis TKEEP" *)
    output wire [3:0] m_axis_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 m_axis TLAST" *)
    output wire m_axis_tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 m_axis TVALID" *)
    output wire m_axis_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 m_axis TREADY" *)
    input wire m_axis_tready
);
    localparam [31:0] LAST_PIXEL = IMG_WIDTH*IMG_HEIGHT-1;
    localparam [2:0] ST_IDLE = 3'd0, ST_RX = 3'd1, ST_LAUNCH = 3'd2,
        ST_COMPUTE = 3'd3, ST_TX = 3'd4, ST_DONE = 3'd5, ST_ERROR = 3'd6;
    reg [2:0] state;
    reg job_done;
    assign core_done = {3'b000, job_done};
    assign busy = rst_n && (state != ST_IDLE) && (state != ST_DONE);

    // rx_addr：下一個輸入像素要存入 BRAM0 的「整張圖像素索引」。
    reg [ADDR_WIDTH-1:0] rx_addr;
    wire rx_last = ({{(32-ADDR_WIDTH){1'b0}}, rx_addr} == LAST_PIXEL);
    wire quad_idle, quad_done;
    assign s_axis_tready = rst_n && (state == ST_RX) && quad_idle;
    wire rx_fire = s_axis_tvalid && s_axis_tready;
    wire rx_good = (s_axis_tkeep == 4'hF) && (s_axis_tlast == rx_last);

    // rd_addr：下一筆要向 BRAM1 提出的像素索引。
    // rd_all_issued：最後一個讀取已送出，避免索引歸零後重讀。
    reg [ADDR_WIDTH-1:0] rd_addr;
    reg rd_all_issued;
    wire rd_last = ({{(32-ADDR_WIDTH){1'b0}}, rd_addr} == LAST_PIXEL);
    wire [7:0] bram1_data;

    // 兩格 FIFO 暫存 BRAM 回傳結果，承接 AXI-Stream 的 TREADY 停頓。
    // read_pending：上一拍有送出有效 BRAM 讀取，這拍才能接收回傳資料。
    // pending_last：跟著該筆讀取延遲的「這是最後一格」標記。
    reg read_pending, pending_last;
    reg [31:0] fifo_data [0:1];
    reg fifo_last [0:1];
    reg fifo_head, fifo_tail;
    reg [1:0] fifo_count;
    assign m_axis_tvalid = rst_n && (state == ST_TX) && (fifo_count != 0);
    assign m_axis_tdata = (fifo_count != 0) ? fifo_data[fifo_head] : 32'd0;
    assign m_axis_tlast = (fifo_count != 0) ? fifo_last[fifo_head] : 1'b0;
    assign m_axis_tkeep = 4'hF;
    wire pop = m_axis_tvalid && m_axis_tready;
    wire push = (state == ST_TX) && read_pending;

    // reserved 包含「已回傳進 FIFO」及「正在 BRAM 途中的資料」。
    // 先保留回傳的位置，不能只看 FIFO 當下是否滿了。
    wire [2:0] reserved = {1'b0, fifo_count} + {2'b00, read_pending};
    wire read_issue = (state == ST_TX) && !rd_all_issued &&
                      ((reserved < 3'd2) || pop);

    sobel_quad_top_mem #(
        .IMG_WIDTH(IMG_WIDTH), .IMG_HEIGHT(IMG_HEIGHT),
        .PIXEL_DATA_WIDTH(8), .ADDR_WIDTH(ADDR_WIDTH)
    ) u_quad (
        .clk(clk), .rst_n(rst_n),
        .ap_start(state == ST_LAUNCH), .ap_done(quad_done),
        .ap_idle(quad_idle), .ap_ready(),
        .ext_bram0_we(rx_fire && rx_good),
        .ext_bram0_addr(rx_addr), .ext_bram0_din(s_axis_tdata[7:0]),
        .ext_bram0_dout(),
        .ext_bram1_we(1'b0), .ext_bram1_addr(rd_addr),
        .ext_bram1_din(8'd0), .ext_bram1_dout(bram1_data)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= ST_IDLE;
            job_done <= 1'b0;
            frame_error <= 3'd0;
            rx_addr <= 0;
            rd_addr <= 0;
            rd_all_issued <= 1'b0;
            read_pending <= 1'b0;
            pending_last <= 1'b0;
            fifo_head <= 1'b0;
            fifo_tail <= 1'b0;
            fifo_count <= 0;
        end else begin
            read_pending <= read_issue;
            if (read_issue) begin
                pending_last <= rd_last;
                if (rd_last)
                    rd_all_issued <= 1'b1;
                else
                    rd_addr <= rd_addr + 1'b1;
            end
            if (push) begin
                fifo_data[fifo_tail] <= {24'd0, bram1_data};
                fifo_last[fifo_tail] <= pending_last;
                fifo_tail <= ~fifo_tail;
            end
            if (pop)
                fifo_head <= ~fifo_head;
            case ({push, pop})
                2'b10: fifo_count <= fifo_count + 1'b1;
                2'b01: fifo_count <= fifo_count - 1'b1;
                default: ;
            endcase

            case (state)
                ST_IDLE: if (core_start[0]) begin
                    state <= ST_RX;
                    job_done <= 1'b0;
                    frame_error <= 3'd0;
                    rx_addr <= 0;
                    rd_addr <= 0;
                    rd_all_issued <= 1'b0;
                    read_pending <= 1'b0;
                    pending_last <= 1'b0;
                    fifo_head <= 1'b0;
                    fifo_tail <= 1'b0;
                    fifo_count <= 0;
                end
                ST_RX: if (rx_fire) begin
                    if (!rx_good) begin
                        state <= ST_ERROR;
                        if (s_axis_tkeep != 4'hF)
                            frame_error <= 3'd1;
                        else if (s_axis_tlast)
                            frame_error <= 3'd2;
                        else
                            frame_error <= 3'd3;
                    end else if (rx_last)
                        state <= ST_LAUNCH;
                    else
                        rx_addr <= rx_addr + 1'b1;
                end
                ST_LAUNCH: state <= ST_COMPUTE;
                ST_COMPUTE: if (quad_done) state <= ST_TX;
                ST_TX: if (pop && m_axis_tlast) begin
                    state <= ST_DONE;
                    job_done <= 1'b1;
                end
                ST_DONE: if (!core_start[0]) state <= ST_IDLE;
                ST_ERROR: ; // 必須 reset；不把錯誤 packet 回報為成功。
                default: begin
                    state <= ST_ERROR;
                    job_done <= 1'b0;
                    frame_error <= 3'd7;
                end
            endcase
        end
    end

    // synthesis translate_off
    always @(posedge clk) if (rst_n) begin
        if (reserved > 3'd2 || (push && fifo_count == 2 && !pop))
            $fatal(1, "AXI output FIFO reservation overflow");
    end
    // synthesis translate_on
endmodule
