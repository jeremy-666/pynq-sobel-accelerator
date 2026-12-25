`timescale 1ns / 1ps
// 自動回歸：3 組測資 x 連續啟動 2 次，單核、四核都和標準答案比對
module tb_regress;
    localparam NP = 256*256;
    reg clk = 0, rst_n = 0, start = 0;
    always #5 clk = ~clk;

    reg [7:0] img [0:NP-1], golden [0:NP-1], out1 [0:NP-1];

    // 單核
    wire done1, en0;
    wire [31:0] a0, a1, d1;
    wire [3:0]  we1;
    reg  [31:0] q0;
    conv_speed_up_pipeline_in_read_pixel_v4 u_single (
        .clk(clk), .rst_n(rst_n), .start(start), .done(done1),
        .bram0_addr(a0), .bram0_dout(q0), .bram0_en(en0),
        .bram1_addr(a1), .bram1_din(d1), .bram1_we(we1));
    always @(posedge clk) begin
        if (en0) q0 <= {24'd0, img[a0[17:2]]};
        if (we1 == 4'hF) out1[a1[17:2]] <= d1[7:0];
    end

    // 四核
    reg         in_en = 0, out_en = 0;
    reg  [3:0]  in_we = 0;
    reg  [31:0] in_addr = 0, in_din = 0, out_addr = 0;
    wire [31:0] out_dout;
    wire        done4;
    wire [3:0]  core_done;
    sobel_quad_top u_quad (
        .clk(clk), .rst_n(rst_n), .start(start), .done(done4), .core_done(core_done),
        .in_en(in_en), .in_we(in_we), .in_addr(in_addr), .in_din(in_din),
        .out_en(out_en), .out_addr(out_addr), .out_dout(out_dout));

    function integer pix(input integer r, input integer c);
        pix = (r < 0 || r > 255 || c < 0 || c > 255) ? 0 : img[r*256 + c];
    endfunction

    integer t, run, i, x, y, gx, gy, m, err1, err4, c1, c4, fails;

    initial begin
        fails = 0;
        repeat (5) @(negedge clk);
        rst_n = 1;
        for (t = 0; t < 3; t = t + 1) begin
            for (i = 0; i < NP; i = i + 1)
                case (t)
                    0: img[i] = $urandom % 256;                              // 隨機
                    1: img[i] = 8'd255;                                      // 全白：測外框
                    2: img[i] = (((i % 256)/8 + (i/256)/64) % 2) ? 255 : 0;  // 邊緣在分區交界
                endcase
            for (y = 0; y < 256; y = y + 1)
                for (x = 0; x < 256; x = x + 1) begin
                    gx = pix(y-1,x-1) - pix(y-1,x+1) + 2*pix(y,x-1) - 2*pix(y,x+1)
                       + pix(y+1,x-1) - pix(y+1,x+1);
                    gy = pix(y-1,x-1) + 2*pix(y-1,x) + pix(y-1,x+1)
                       - pix(y+1,x-1) - 2*pix(y+1,x) - pix(y+1,x+1);
                    m = (gx < 0 ? -gx : gx) + (gy < 0 ? -gy : gy);
                    golden[y*256 + x] = (m > 255) ? 255 : m;
                end

            for (i = 0; i < NP; i = i + 1) begin      // 模擬 CDMA 寫入四核
                @(negedge clk);
                in_en = 1; in_we = 4'hF; in_addr = i*4; in_din = img[i];
            end
            @(negedge clk) begin in_en = 0; in_we = 0; end

            for (run = 1; run <= 2; run = run + 1) begin
                for (i = 0; i < NP; i = i + 1) out1[i] = 8'hxx;
                c1 = 0; c4 = 0;
                @(negedge clk) start = 1;
                while (!(done1 && done4)) begin
                    @(negedge clk);
                    if (!done1) c1 = c1 + 1;
                    if (!done4) c4 = c4 + 1;
                end
                repeat (3) @(negedge clk);
                start = 0;

                err1 = 0; err4 = 0;
                out_en = 1;
                for (i = 0; i < NP; i = i + 1) begin
                    out_addr = i*4;
                    @(negedge clk);
                    if (out_dout[7:0] !== golden[i]) err4 = err4 + 1;
                    if (out1[i] !== golden[i]) err1 = err1 + 1;
                end
                out_en = 0;
                $display("test %0d run %0d: single err=%0d (%0d cycles), quad err=%0d (%0d cycles)",
                         t, run, err1, c1, err4, c4);
                if (err1 != 0 || err4 != 0) fails = fails + 1;
            end
        end
        if (fails == 0) $display("ALL PASS");
        else            $display("FAIL: %0d runs", fails);
        $finish;
    end

    initial begin
        #50_000_000;
        $display("TIMEOUT: done1=%b core_done=%b", done1, core_done);
        $finish;
    end
endmodule
