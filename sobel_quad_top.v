`timescale 1ns / 1ps
// 四核頂層：256x256 切成 4 條 64 列，交界多讀 1 列。
// 對外像兩塊 BRAM（位址和單核版相同），直接接兩個 AXI BRAM Controller。
module sobel_quad_top (
    input             clk,
    input             rst_n,
    input             start,
    output            done,       // 四核都完成
    output     [3:0]  core_done,  // 給 perf_counter (N=4)
    // 輸入圖寫入埠（取代 BRAM0）
    input             in_en,
    input      [3:0]  in_we,
    input      [31:0] in_addr,
    input      [31:0] in_din,
    // 結果讀出埠（取代 BRAM1）
    input             out_en,
    input      [31:0] out_addr,
    output     [31:0] out_dout
);
    wire [15:0] wr_word = in_addr[17:2];
    wire [8:0]  wr_row  = {1'b0, wr_word[15:8]};
    wire [15:0] rd_word = out_addr[17:2];
    wire [7:0]  q [0:3];
    reg  [1:0]  sel;

    always @(posedge clk)
        if (out_en) sel <= rd_word[15:14];

    assign out_dout = {24'd0, q[sel]};
    assign done     = &core_done;

    genvar k;
    generate
        for (k = 0; k < 4; k = k + 1) begin : g
            localparam FIRST = (k == 0) ? 0   : 64*k - 1;    // 含上方交界列
            localparam LAST  = (k == 3) ? 255 : 64*k + 64;   // 含下方交界列
            localparam H     = LAST - FIRST + 1;             // 65, 66, 66, 65
            localparam [15:0] BASE = FIRST * 256;

            reg [7:0] imem [0:H*256-1];
            reg [7:0] omem [0:16383];
            reg [7:0] iq, oq;

            wire [31:0] a0, a1, d1;
            wire [3:0]  we1;
            wire        en0;
            wire [15:0] wr_local = wr_word - BASE;
            wire [15:0] res_word = a1[17:2] + BASE;          // 結果在整張圖的位置

            // 輸入：交界列會同時寫進兩顆核心
            always @(posedge clk)
                if (in_en && (&in_we) && wr_row >= FIRST && wr_row <= LAST)
                    imem[wr_local] <= in_din[7:0];

            always @(posedge clk)
                if (en0) iq <= imem[a0[17:2]];

            // 輸出：只保留自己負責的 64 列
            always @(posedge clk)
                if ((&we1) && res_word[15:14] == k)
                    omem[res_word[13:0]] <= d1[7:0];

            always @(posedge clk)
                if (out_en) oq <= omem[rd_word[13:0]];

            assign q[k] = oq;

            conv_speed_up_pipeline_in_read_pixel_v4 #(
                .IMG_WIDTH(256), .IMG_HEIGHT(H)
            ) u_conv (
                .clk(clk), .rst_n(rst_n), .start(start), .done(core_done[k]),
                .bram0_addr(a0), .bram0_dout({24'd0, iq}), .bram0_en(en0),
                .bram1_addr(a1), .bram1_din(d1), .bram1_we(we1)
            );
        end
    endgenerate
endmodule
