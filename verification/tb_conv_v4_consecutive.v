`timescale 1ns / 1ps

module tb_conv_v4_consecutive;

    parameter WIDTH = 256;
    parameter HEIGHT = 256;
    parameter PIXELS = WIDTH * HEIGHT;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    wire done;

    wire [31:0] bram0_addr;
    reg [31:0] bram0_dout = 0;
    wire bram0_en;

    wire [31:0] bram1_addr;
    wire [31:0] bram1_din;
    wire [3:0] bram1_we;

    reg [31:0] input_mem [0:PIXELS-1];
    reg [31:0] output_mem [0:PIXELS-1];

    reg written [0:PIXELS-1];

    integer write_count = 0;
    integer cycle_count = 0;

    // Device Under Test
    conv_speed_up_pipeline_in_read_pixel_v4 #(
        .IMG_WIDTH(WIDTH),
        .IMG_HEIGHT(HEIGHT)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .done(done),
        .bram0_addr(bram0_addr),
        .bram0_dout(bram0_dout),
        .bram0_en(bram0_en),
        .bram1_addr(bram1_addr),
        .bram1_din(bram1_din),
        .bram1_we(bram1_we)
    );

    // 100 MHz clock
    always #5 clk = ~clk;

    // BRAM0: synchronous read
    always @(posedge clk) begin
        if (bram0_en) begin

            if (bram0_addr[1:0] != 0 ||
                bram0_addr / 4 >= PIXELS)
                $fatal(1, "Invalid read address");

            bram0_dout <=
                input_mem[bram0_addr / 4];
        end
    end

    // BRAM1: synchronous write
    always @(posedge clk) begin
        if (rst_n && bram1_we != 0) begin

            if (bram1_we !== 4'b1111)
                $fatal(1, "Invalid write enable");

            if (bram1_addr[1:0] != 0 ||
                bram1_addr / 4 >= PIXELS)
                $fatal(1, "Invalid write address");

            if (written[bram1_addr / 4])
                $fatal(1, "Duplicate pixel write");

            output_mem[bram1_addr / 4]
                <= bram1_din;

            written[bram1_addr / 4] <= 1;

            write_count <= write_count + 1;
        end
    end

    // Cycle counter
    always @(posedge clk) begin
        if (rst_n)
            cycle_count <= cycle_count + 1;
    end

    // Process one image without resetting DUT
    task run_case(
        input string input_file,
        input string output_file
    );

        integer j;
        integer start_cycle;

        begin

            @(negedge clk);

            if (done !== 1'b0)
                $fatal(1, "DUT not ready");

            // Clear testbench output memory
            write_count = 0;

            for (j = 0; j < PIXELS; j = j + 1)
            begin
                output_mem[j] = 32'hXXXXXXXX;
                written[j] = 0;
            end

            // Load next image
            $readmemh(input_file, input_mem);

            $display("--------------------------------");
            $display("Input: %s", input_file);

            // Start pulse
            start_cycle = cycle_count;
            start = 1;

            @(negedge clk);
            start = 0;

            // Wait for processing to finish
            wait (done === 1'b1);

            // Wait for final memory write
            repeat (2) @(negedge clk);

            if (write_count != PIXELS)
                $fatal(1, "Incorrect write count");

            for (j = 0; j < PIXELS; j = j + 1)
            begin

                if (written[j] !== 1'b1)
                    $fatal(1, "Missing pixel: %0d", j);

                if (^output_mem[j] === 1'bx)
                    $fatal(1, "Unknown pixel: %0d", j);

            end

            // Save simulation output
            $writememh(output_file, output_mem);

            $display("Written pixels: %0d",
                     write_count);

            $display("Elapsed cycles: %0d",
                     cycle_count - start_cycle);

            $display("Output: %s", output_file);

            $display("FRAME COMPLETED");

        end

    endtask

    initial begin

        // Reset only once
        repeat (5) @(negedge clk);
        rst_n = 1;

        $display("CONSECUTIVE START TEST");
        $display("Reset performed only once");

        // First image
        run_case(
            "verification/testcases/case1_uniform.hex",
            "verification/results/case1_v4_consecutive.hex"
        );

        // Second image: no reset
        run_case(
            "verification/testcases/case2_edge.hex",
            "verification/results/case2_v4_consecutive.hex"
        );

        // Third image: no reset
        run_case(
            "verification/testcases/case3_random.hex",
            "verification/results/case3_v4_consecutive.hex"
        );

        $display("--------------------------------");
        $display("ALL THREE FRAMES COMPLETED");
        $display("CONSECUTIVE SIMULATION COMPLETED");

        $finish;

    end

    // Simulation timeout
    initial begin
        #30000000;
        $fatal(1, "Consecutive simulation timeout");
    end

endmodule
