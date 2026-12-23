`timescale 1ns / 1ps
//計時器：量start上緣到各核心done上緣經過幾個clock
module perf_counter #(
    parameter N = 4                       // conv 核心數（單核版設 1）
)(
    input  wire            clk,
    input  wire            rst_n,         // 同步、低電位重置
    input  wire            start,         // 與conv共用的start
    input  wire [N-1:0]    done,          // 各核心的done
    output reg  [31:0]     total_cycles,  // 最後一個核心完成時的週期數
    output reg  [N*32-1:0] core_cycles,   // [31:0]是核心0，依此類推
    output reg             busy,
    output reg             valid          // 1 =結果可讀
);
    reg         start_d;
    reg [N-1:0] done_d, seen;
    reg [31:0]  cnt;
    integer     i;

    wire         start_rise = start & ~start_d;
    wire [N-1:0] done_rise  = done & ~done_d;   // 上一輪殘留的done=1不會誤判
    wire [31:0]  cnt_next   = cnt + 32'd1;

    always @(posedge clk) begin
        if (!rst_n) begin
            start_d <= 1'b0;
            done_d  <= {N{1'b0}};
            seen    <= {N{1'b0}};
            cnt     <= 32'd0;
            total_cycles <= 32'd0;
            core_cycles  <= {N*32{1'b0}};
            busy    <= 1'b0;
            valid   <= 1'b0;
        end else begin
            start_d <= start;
            done_d  <= done;

            if (!busy && start_rise) begin
                seen  <= {N{1'b0}};
                cnt   <= 32'd0;
                total_cycles <= 32'd0;
                core_cycles  <= {N*32{1'b0}};
                busy  <= 1'b1;
                valid <= 1'b0;
            end else if (busy) begin
                cnt <= cnt_next;
                for (i = 0; i < N; i = i + 1) begin
                    if (done_rise[i] && !seen[i]) begin
                        core_cycles[i*32 +: 32] <= cnt_next;
                        seen[i] <= 1'b1;
                    end
                end
                if (&(seen | done_rise)) begin
                    total_cycles <= cnt_next;
                    busy  <= 1'b0;
                    valid <= 1'b1;
                end
            end
        end
    end
endmodule
