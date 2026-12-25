`timescale 1ns / 1ps

module testbench_sobel_quad_top;

    reg clk;
    reg rst_n;
    reg ap_start;
    wire ap_done;
    wire ap_idle;
    wire ap_ready;

    reg ext_bram0_we;
    reg [15:0] ext_bram0_addr;
    reg [7:0] ext_bram0_din;
    wire [7:0] ext_bram0_dout;

    reg ext_bram1_we;
    reg [15:0] ext_bram1_addr;
    reg [7:0] ext_bram1_din;
    wire [7:0] ext_bram1_dout;

    // 實例化頂層模組
    sobel_quad_top_mem #(
        .IMG_WIDTH(256),
        .IMG_HEIGHT(256),
        .PIXEL_DATA_WIDTH(8),
        .ADDR_WIDTH(16)
    ) uut (
        .clk(clk),
        .rst_n(rst_n),
        .ap_start(ap_start),
        .ap_done(ap_done),
        .ap_idle(ap_idle),
        .ap_ready(ap_ready),
        .ext_bram0_we(ext_bram0_we),
        .ext_bram0_addr(ext_bram0_addr),
        .ext_bram0_din(ext_bram0_din),
        .ext_bram0_dout(ext_bram0_dout),
        .ext_bram1_we(ext_bram1_we),
        .ext_bram1_addr(ext_bram1_addr),
        .ext_bram1_din(ext_bram1_din),
        .ext_bram1_dout(ext_bram1_dout)
    );

    // 時鐘產生 (100MHz)
    always #5 clk = ~clk;

    initial begin
        clk = 0;
        rst_n = 0;
        ap_start = 0;
        ext_bram0_we = 0;
        ext_bram0_addr = 0;
        ext_bram0_din = 0;
        ext_bram1_we = 0;
        ext_bram1_addr = 0;
        ext_bram1_din = 0;

        #20 rst_n = 1;
        #10;

        // 模擬 CDMA 寫入影像資料至 BRAM0 (測試部分像素)
        $display("[TB] Writing dummy image data to BRAM0...");
        ext_bram0_we = 1;
        ext_bram0_addr = 16'h0000; ext_bram0_din = 8'hA0; #10; // Core 0 區域
        ext_bram0_addr = 16'h4000; ext_bram0_din = 8'hB0; #10; // Core 1 區域
        ext_bram0_addr = 16'h8000; ext_bram0_din = 8'hC0; #10; // Core 2 區域
        ext_bram0_addr = 16'hC000; ext_bram0_din = 8'hD0; #10; // Core 3 區域
        ext_bram0_we = 0;
        #20;

        // 模擬 AXI-Lite 發送啟動訊號
        $display("[TB] Triggering ap_start...");
        ap_start = 1;
        #10;
        ap_start = 0;

        // 等待 ap_done 完成訊號
        wait(ap_done == 1'b1);
        $display("[TB] Quad-core execution DONE successfully!");
        
        #50;
        $finish;
    end

endmodule
