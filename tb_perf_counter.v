`timescale 1ns / 1ps
module tb_perf_counter;
    reg clk = 0, rst_n = 0, start = 0;
    reg [3:0] done = 0;
    wire [31:0]  total;
    wire [127:0] cores;
    wire busy, valid;
    integer errors = 0, run;

    perf_counter #(.N(4)) dut (
        .clk(clk), .rst_n(rst_n), .start(start), .done(done),
        .total_cycles(total), .core_cycles(cores), .busy(busy), .valid(valid));

    always #5 clk = ~clk;   // 100 MHz

    task check(input [31:0] got, input [31:0] exp);
        if (got !== exp) begin
            errors = errors + 1;
            $display("FAIL: got %0d, expected %0d", got, exp);
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1;
        for (run = 0; run < 2; run = run + 1) begin   // 連跑兩次
            @(negedge clk) start = 1;
            @(negedge clk) begin start = 0; done = 0; end
            repeat (9) @(negedge clk);  done[0] = 1;  // 第10個週期
            repeat (5) @(negedge clk);  done[2] = 1;  // 15
            repeat (5) @(negedge clk);  done[1] = 1;  // 20
            repeat (5) @(negedge clk);  done[3] = 1;  // 25
            repeat (3) @(negedge clk);
            check(cores[31:0], 10);
            check(cores[63:32], 20);
            check(cores[95:64], 15);
            check(cores[127:96], 25);
            check(total, 25);
            check(valid, 1);
            check(busy, 0);
        end
        if (errors == 0) $display("PASS");
        $finish;
    end
endmodule
