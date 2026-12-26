// 自動比對的 testbench，最後印出 ALL PASS 或 FAIL 數量
`timescale 1ns / 1ps
module tb_sobel_axi_ctrl;
    parameter HOLD  = 0;   // START_HOLD
    parameter LEVEL = 0;   // 假核心的 DONE_LEVEL

    reg clk = 0, rstn = 0;
    always #5 clk = ~clk;

    reg  [4:0] awaddr = 0, araddr = 0;
    reg  [31:0] wdata = 0;
    reg  [3:0] wstrb = 4'hF;
    reg  awvalid = 0, wvalid = 0, bready = 0, arvalid = 0, rready = 0;
    wire awready, wready, bvalid, arready, rvalid;
    wire [1:0] bresp, rresp, mode;
    wire [31:0] rdata;
    wire core_rst_n;
    wire [3:0] start, done;

    sobel_axi_ctrl #(.START_HOLD(HOLD)) dut (
        .s_axi_aclk(clk), .s_axi_aresetn(rstn),
        .s_axi_awaddr(awaddr), .s_axi_awprot(3'd0), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(wstrb), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arprot(3'd0), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
        .core_rst_n(core_rst_n), .core_start(start), .core_mode(mode), .core_done(done));

    dummy_core4 #(.D0(20), .D1(35), .D2(50), .D3(80), .DONE_LEVEL(LEVEL))
        cores (.clk(clk), .rst_n(core_rst_n), .start(start), .mode(mode), .done(done));

    integer fails = 0, checks = 0;
    integer n0 = 0, n1 = 0, n2 = 0, n3 = 0;   // 各 core_start 為 1 的 clock 數
    always @(posedge clk) begin
        n0 = n0 + start[0]; n1 = n1 + start[1]; n2 = n2 + start[2]; n3 = n3 + start[3];
    end

    task check(input [31:0] got, input [31:0] exp, input [8*44-1:0] name);
        begin
            checks = checks + 1;
            if (got !== exp) begin
                fails = fails + 1;
                $display("FAIL %0s: got %h, expected %h", name, got, exp);
            end
            else $display("ok   %0s", name);
        end
    endtask

    // aw_dly / w_dly：位址和資料各延遲幾拍；b_dly：晚幾拍才收回應
    task axi_wr(input [4:0] a, input [31:0] d, input integer aw_dly, input integer w_dly, input integer b_dly);
        begin
            fork
                begin
                    repeat (aw_dly) @(posedge clk);
                    #1 awaddr = a; awvalid = 1;
                    @(posedge clk); while (!awready) @(posedge clk);
                    #1 awvalid = 0;
                end
                begin
                    repeat (w_dly) @(posedge clk);
                    #1 wdata = d; wvalid = 1;
                    @(posedge clk); while (!wready) @(posedge clk);
                    #1 wvalid = 0;
                end
            join
            while (!bvalid) @(posedge clk);
            repeat (b_dly) @(posedge clk);
            if (!bvalid) begin fails = fails + 1; $display("FAIL bvalid dropped"); end
            #1 bready = 1; @(posedge clk); #1 bready = 0;
        end
    endtask
    task wr(input [4:0] a, input [31:0] d); axi_wr(a, d, 0, 0, 0); endtask

    reg [31:0] r;
    task rd(input [4:0] a, input integer r_dly);
        begin
            #1 araddr = a; arvalid = 1;
            @(posedge clk); while (!arready) @(posedge clk);
            #1 arvalid = 0;
            while (!rvalid) @(posedge clk);
            repeat (r_dly) @(posedge clk);
            #1 r = rdata; rready = 1; @(posedge clk); #1 rready = 0;
        end
    endtask
    task wait_done;
        integer k;
        begin
            k = 0; r = 0;
            while (!r[0] && k < 200) begin rd(5'h04, 0); k = k + 1; end
            if (k >= 200) begin fails = fails + 1; $display("FAIL timeout waiting done"); end
        end
    endtask
    task clr; begin n0 = 0; n1 = 0; n2 = 0; n3 = 0; end endtask

    initial begin
        repeat (5) @(posedge clk); #1 rstn = 1; repeat (3) @(posedge clk);

        rd(5'h10,0); check(r, 32'h50BE0001, "ID");
        rd(5'h00,0); check(r, 0, "CTRL after reset");
        rd(5'h04,0); check(r, 0, "STATUS after reset");
        rd(5'h0C,0); check(r, 1, "CORE_EN after reset");
        rd(5'h14,0); check(r, 0, "unused address reads 0");

        // 單核
        clr; wr(5'h00, 32'h1);
        rd(5'h04,0); check(r[1:0], 2'b10, "busy during run");
        wait_done;   check(r, 32'h11, "single core STATUS");
        check(n0, HOLD ? 21 : 1, "core0 start width");
        check(n1+n2+n3, 0, "other cores not started");
        rd(5'h08,0); check(r, 20, "single core CYCLES");
        repeat (100) @(posedge clk);
        rd(5'h04,0); check(r, 32'h11, "done stays set");
        rd(5'h08,0); check(r, 20, "CYCLES stops");
        rd(5'h00,0); check(r, 0, "start bit self-clears");

        // 再啟動一次
        clr; wr(5'h00, 32'h5);
        rd(5'h04,0); check(r, 32'h02, "restart clears old done");
        check(mode, 1, "mode reaches core");
        // 忙碌中再 start 並改設定，都不能影響這次運算
        wr(5'h0C, 32'hF); wr(5'h00, 32'h9);
        check(mode, 1, "mode stable while busy");
        wait_done;   check(r, 32'h11, "second run STATUS");
        check(n0, HOLD ? 21 : 1, "start while busy ignored");
        rd(5'h08,0); check(r, 20, "second run CYCLES");

        // 四核，完成時間不同
        clr; wr(5'h00, 32'h9);
        repeat (40) @(posedge clk);
        rd(5'h04,0); check(r, 32'h32, "partial done, still busy");
        wait_done;   check(r, 32'hF1, "four core STATUS");
        rd(5'h08,0); check(r, 80, "four core CYCLES = slowest");
        if (!HOLD) begin
            check(n0, 1, "start0 one clock"); check(n1, 1, "start1 one clock");
            check(n2, 1, "start2 one clock"); check(n3, 1, "start3 one clock");
        end

        // 只開 1、3 號核心
        wr(5'h0C, 32'hA); wr(5'h00, 32'h1); wait_done;
        check(r, 32'hA1, "cores 1,3 only");

        // 沒有啟用核心
        clr; wr(5'h0C, 0); wr(5'h00, 32'h1); repeat (5) @(posedge clk);
        check(n0+n1+n2+n3, 0, "start with CORE_EN=0 ignored");
        rd(5'h04,0); check(r[1], 0, "not busy with CORE_EN=0");

        // 運算到一半軟體 reset
        wr(5'h0C, 32'hF); wr(5'h00, 32'h1); repeat (10) @(posedge clk);
        wr(5'h00, 32'h2); repeat (2) @(posedge clk);
        check(core_rst_n, 0, "soft reset drives core_rst_n");
        rd(5'h04,0); check(r, 0, "soft reset clears STATUS");
        rd(5'h0C,0); check(r, 32'hF, "soft reset keeps CORE_EN");
        clr; wr(5'h00, 32'h3); repeat (3) @(posedge clk);
        check(n0, 0, "start during soft reset ignored");
        wr(5'h00, 0); repeat (2) @(posedge clk);
        check(core_rst_n, 1, "soft reset released");
        wr(5'h00, 32'h1); wait_done;
        rd(5'h08,0); check(r, 80, "run after soft reset");

        // AXI 握手順序與等待
        axi_wr(5'h0C, 32'h3, 0, 6, 0); rd(5'h0C,0); check(r, 3, "address before data");
        axi_wr(5'h0C, 32'h5, 6, 0, 0); rd(5'h0C,0); check(r, 5, "data before address");
        axi_wr(5'h0C, 32'h6, 0, 0, 8); rd(5'h0C,8); check(r, 6, "slow bready / rready");
        wstrb = 4'b1110; wr(5'h0C, 32'hF); wstrb = 4'hF;
        rd(5'h0C,0); check(r, 6, "wstrb[0]=0 does not write");
        wr(5'h04, 32'hFFFFFFFF); wr(5'h10, 0);
        rd(5'h10,0); check(r, 32'h50BE0001, "read-only registers");

        if (fails == 0) $display("ALL PASS (%0d checks, HOLD=%0d LEVEL=%0d)", checks, HOLD, LEVEL);
        else            $display("%0d FAILED of %0d", fails, checks);
        $finish;
    end
    initial begin #500000 $display("FAIL: simulation timeout"); $finish; end
endmodule
