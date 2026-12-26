`timescale 1ns/1ps

// 完整四核 + BRAM 的自動驗證；此檔只加入 Simulation Sources。
// Simulation Top: testbench_sobel_quad_top
// 搭配修正版 sobel_quad_top_mem.v、sobel_core_wrapper.v，
// 以及原本 bram_dual_port.v、conv_speed_up_pipeline_in_read_pixel_v4.v。
// 不需要 FPGA、Python、DMA 或測資檔；本測試不模擬 AXI/CDMA 協定。
// 預設 5 種影像各連跑 2 次，期間不 reset，共比對 655,360 個輸出像素。
// 外部接腳送入完整影像；每拍輪流切換四個 bank 讀回，檢查同步選擇時序。
// 內部階層只用於監看輸出寫入，輸入/讀回全走公開的外部接腳。
// 任一比對/握手/寫入數錯誤以 $fatal 停止；全部通過才印 ALL PASS。

module testbench_sobel_quad_top;
    // W/H：完整原圖尺寸。預設測試 256x256，四核各計算 129x129。
    parameter W=256, H=256;
    localparam N=W*H, AW=$clog2(N), QN=N/4;
    reg clk=0;
    always #5 clk=~clk;
    reg rst_n=0, start=0, we0=0, we1=0;
    reg [AW-1:0] a0=0,a1=0;
    reg [7:0] d0=0,d1=0;
    wire [7:0] q0,q1;
    wire done,idle,ready;
    reg [7:0] image[0:N-1],golden[0:N-1];
    // seen：記錄各輸出 bank 已寫過的位置，抓重複寫入。
    // writes：各 bank 實際寫入次數，done 前應恰好填滿 QN 個像素。
    reg seen[0:3][0:QN-1];
    integer writes[0:3];
    // checking：只在這次運算期間開啟寫入監看，不計入外部預填。
    reg checking=0;
    sobel_quad_top_mem #(.IMG_WIDTH(W),.IMG_HEIGHT(H),.ADDR_WIDTH(AW)) dut (
        .clk(clk),.rst_n(rst_n),.ap_start(start),.ap_done(done),.ap_idle(idle),.ap_ready(ready),
        .ext_bram0_we(we0),.ext_bram0_addr(a0),.ext_bram0_din(d0),.ext_bram0_dout(q0),
        .ext_bram1_we(we1),.ext_bram1_addr(a1),.ext_bram1_din(d1),.ext_bram1_dout(q1)
    );
    genvar c;
    generate for(c=0;c<4;c=c+1) begin : monitors
        always @(posedge clk) if(checking && dut.gen_bank[c].bram1_inst.wea) begin
            if(dut.gen_bank[c].bram1_inst.addra>=QN) $fatal(1,"output address range");
            if(seen[c][dut.gen_bank[c].bram1_inst.addra]) $fatal(1,"duplicate output");
            seen[c][dut.gen_bank[c].bram1_inst.addra]=1;
            writes[c]=writes[c]+1;
        end
    end endgenerate
    function automatic integer pix(input integer y,x);
        if(y<0 || y>=H || x<0 || x>=W) pix=0;
        else pix={24'd0,image[y*W+x]};
    endfunction
    // golden：直接從完整影像計算的參考結果，不使用 DUT 的分塊演算法。
    // run=0：start 拉高一拍；run=1：start 維持到完成後再放開。
    // cycles 僅作等待逾時保護，不作軟硬體整體效能量測。
    integer p,run,i,x,y,gx,gy,mag,cycles,b,idx,localidx,frames=0;
    reg [31:0] rng=32'h12345678;
    // 全域保護：避免修改設計後模擬永遠跑不完。時間單位為 ns。
    initial begin
        #100000000;
        $fatal(1,"Global simulation timeout");
    end
    initial begin
        repeat(3) @(negedge clk);
        rst_n=1;
        for(p=0;p<5;p=p+1) begin
            for(i=0;i<N;i=i+1) begin
                rng=rng^(rng<<13); rng=rng^(rng>>17); rng=rng^(rng<<5);
                // 五組測資：均勻、低對比漸層、固定種子亂數、
                // 中央水平/垂直接縫、四塊交會處的單點。
                case(p)
                    0: image[i]=128;
                    1: image[i]=((i/W)*3+(i%W)*5)%64;
                    2: image[i]=rng[7:0];
                    3: image[i]=((i%W)>=W/2 || (i/W)>=H/2)?255:0;
                    4: image[i]=((i%W)==W/2-1 && (i/W)==H/2-1)?255:0;
                endcase
            end
            for(y=0;y<H;y=y+1) for(x=0;x<W;x=x+1) begin
                gx=pix(y-1,x-1)+2*pix(y,x-1)+pix(y+1,x-1)
                   -pix(y-1,x+1)-2*pix(y,x+1)-pix(y+1,x+1);
                gy=pix(y-1,x-1)+2*pix(y-1,x)+pix(y-1,x+1)
                   -pix(y+1,x-1)-2*pix(y+1,x)-pix(y+1,x+1);
                mag=(gx<0?-gx:gx)+(gy<0?-gy:gy);
                golden[y*W+x]=(mag>255)?8'd255:mag[7:0];
            end
            for(run=0;run<2;run=run+1) begin
                // Public full-image interface only; no hierarchical preload.
                if(idle !== 1'b1 || ready !== 1'b1) $fatal(1,"not ready to preload");
                for(i=0;i<N;i=i+1) begin
                    @(negedge clk);
                    we0=1; a0=i[AW-1:0]; d0=image[i];
                    we1=1; a1=i[AW-1:0]; d1=8'hA5;
                end
                @(negedge clk); we0=0;we1=0;
                for(b=0;b<4;b=b+1) begin
                    writes[b]=0;
                    for(i=0;i<QN;i=i+1) seen[b][i]=0;
                end
                checking=1; start=1;
                @(negedge clk);
                if(idle !== 1'b0 || ready !== 1'b0 || done !== 1'b0) $fatal(1,"start handshake");
                if(run==0) start=0;
                // Writes while busy must not corrupt input/output memories.
                we0=1;we1=1;a0=0;a1=0;d0=8'hEE;d1=8'hEE;
                @(negedge clk);we0=0;we1=0;
                cycles=0;
                while(!done && cycles<N*4+2000) begin
                    @(negedge clk);cycles=cycles+1;
                end
                if(done !== 1'b1 || idle !== 1'b1) $fatal(1,"completion timeout");
                checking=0;
                for(b=0;b<4;b=b+1)
                    if(writes[b]!=QN) $fatal(1,"bank %0d writes %0d != %0d",b,writes[b],QN);
                repeat(4) begin
                    @(negedge clk);
                    if(done !== 1'b1 || idle !== 1'b1) $fatal(1,"sticky done / held start");
                    if(run==1 && ready !== 1'b0) $fatal(1,"held start rearmed");
                end
                start=0;
                // Switch bank on every read. Read data belongs to the address
                // sampled at the preceding posedge, not the next address.
                for(i=0;i<N;i=i+1) begin
                    b=i%4; localidx=i/4;
                    idx=((b/2)*(H/2)+localidx/(W/2))*W+(b%2)*(W/2)+localidx%(W/2);
                    @(negedge clk);a0=idx[AW-1:0];a1=idx[AW-1:0];
                    @(posedge clk);#1;
                    if(q0!==image[idx]) $fatal(1,"input readback at %0d got %0d expected %0d",idx,q0,image[idx]);
                    if(q1!==golden[idx]) $fatal(1,"output at %0d (%0d,%0d) got %0d expected %0d",idx,idx%W,idx/W,q1,golden[idx]);
                end
                @(negedge clk);
                if(ready !== 1'b1 || done !== 1'b1) $fatal(1,"rearm or sticky done");
                frames=frames+1;
                $display("PASS %0dx%0d pattern=%0d run=%0d pixels=%0d",W,H,p,run,N);
            end
        end
        $display("ALL PASS %0d frames %0d output pixels; input readback also checked",frames,frames*N);
        $finish;
    end
endmodule
