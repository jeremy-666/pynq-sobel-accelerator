// 測試用假核心：收到 start 後，數 DELAY 個 clock 就回報 done。
// 真正的 conv 核心完成前，用它來測控制介面。
`timescale 1ns / 1ps

module dummy_core #(
    parameter integer DELAY      = 100,  // start 到 done 的 clock 數 (>= 1)
    parameter integer DONE_LEVEL = 0     // 0: done 亮一拍  1: done 維持到下次 start
)(
    input  wire clk,
    input  wire rst_n,
    input  wire start,
    output reg  done
);
    reg [31:0] cnt;
    reg        run;
    always @(posedge clk) begin
        if (!rst_n) begin
            cnt  <= 32'd0;
            run  <= 1'b0;
            done <= 1'b0;
        end
        else if (start & ~run) begin
            cnt  <= 32'd1;
            run  <= (DELAY > 1);
            done <= (DELAY <= 1);
        end
        else if (run) begin
            cnt <= cnt + 32'd1;
            if (cnt == DELAY - 1) begin
                run  <= 1'b0;
                done <= 1'b1;
            end
        end
        else if (DONE_LEVEL == 0)
            done <= 1'b0;
    end
endmodule

module dummy_core4 #(
    parameter integer D0 = 1000,
    parameter integer D1 = 2000,
    parameter integer D2 = 3000,
    parameter integer D3 = 4000,
    parameter integer DONE_LEVEL = 0
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire [3:0] start,
    input  wire [1:0] mode,     // 假核心用不到，留著讓接線和真核心一樣
    output wire [3:0] done
);
    dummy_core #(.DELAY(D0), .DONE_LEVEL(DONE_LEVEL)) c0 (clk, rst_n, start[0], done[0]);
    dummy_core #(.DELAY(D1), .DONE_LEVEL(DONE_LEVEL)) c1 (clk, rst_n, start[1], done[1]);
    dummy_core #(.DELAY(D2), .DONE_LEVEL(DONE_LEVEL)) c2 (clk, rst_n, start[2], done[2]);
    dummy_core #(.DELAY(D3), .DONE_LEVEL(DONE_LEVEL)) c3 (clk, rst_n, start[3], done[3]);
endmodule
