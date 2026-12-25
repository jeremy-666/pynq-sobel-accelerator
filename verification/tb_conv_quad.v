`timescale 1ns / 1ps

module tb_conv_quad;

    parameter WIDTH = 129;
    parameter HEIGHT = 129;
    parameter PIXELS = WIDTH * HEIGHT;
    parameter CORES = 4;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    wire [CORES-1:0] done;
    wire [CORES-1:0] finished;

    integer cycle_count = 0;

    string case_name;

    // 100 MHz Clock
    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (rst_n)
            cycle_count <= cycle_count + 1;
    end

    // Generate four independent cores
    genvar g;

    generate

        for (g = 0; g < CORES; g = g + 1)
        begin : core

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
            integer i;

            reg done_latched = 0;

            string input_file;
            string output_file;

            assign finished[g] = done_latched;

            // V4 Sobel core
            conv_speed_up_pipeline_in_read_pixel_v4 #(
                .IMG_WIDTH(WIDTH),
                .IMG_HEIGHT(HEIGHT)
            ) dut (
                .clk(clk),
                .rst_n(rst_n),
                .start(start),
                .done(done[g]),

                .bram0_addr(bram0_addr),
                .bram0_dout(bram0_dout),
                .bram0_en(bram0_en),

                .bram1_addr(bram1_addr),
                .bram1_din(bram1_din),
                .bram1_we(bram1_we)
            );

            // Independent input BRAM
            always @(posedge clk) begin

                if (bram0_en) begin

                    if (bram0_addr[1:0] != 0 ||
                        bram0_addr / 4 >= PIXELS)

                        $fatal(
                            1,
                            "Core %0d: Invalid read address",
                            g
                        );

                    bram0_dout <=
                        input_mem[bram0_addr / 4];

                end

            end

            // Independent output BRAM
            always @(posedge clk) begin

                if (rst_n && bram1_we != 0) begin

                    if (bram1_we !== 4'b1111)

                        $fatal(
                            1,
                            "Core %0d: Invalid write enable",
                            g
                        );

                    if (bram1_addr[1:0] != 0 ||
                        bram1_addr / 4 >= PIXELS)

                        $fatal(
                            1,
                            "Core %0d: Invalid write address",
                            g
                        );

                    if (written[bram1_addr / 4])

                        $fatal(
                            1,
                            "Core %0d: Duplicate pixel write",
                            g
                        );

                    output_mem[bram1_addr / 4]
                        <= bram1_din;

                    written[bram1_addr / 4] <= 1;

                    write_count <= write_count + 1;

                end

            end

            initial begin

                // Wait until case name is initialized
                #1;

                input_file = $sformatf(
                    "verification/quad_testcases/%s_core%0d.hex",
                    case_name, g
                );

                output_file = $sformatf(
                    "verification/results/%s_quad_core%0d.hex",
                    case_name, g
                );

                for (i = 0; i < PIXELS; i = i + 1)
                begin

                    output_mem[i] = 32'hXXXXXXXX;
                    written[i] = 0;

                end

                $readmemh(input_file, input_mem);

                $display(
                    "Core %0d input: %s",
                    g, input_file
                );

                // Wait for this core to finish
                wait (done[g] === 1'b1);

                repeat (2) @(negedge clk);

                if (write_count != PIXELS)

                    $fatal(
                        1,
                        "Core %0d: Incorrect write count: %0d",
                        g, write_count
                    );

                for (i = 0; i < PIXELS; i = i + 1)
                begin

                    if (written[i] !== 1'b1)

                        $fatal(
                            1,
                            "Core %0d: Missing pixel %0d",
                            g, i
                        );

                    if (^output_mem[i] === 1'bx)

                        $fatal(
                            1,
                            "Core %0d: Unknown pixel %0d",
                            g, i
                        );

                end

                $writememh(output_file, output_mem);

                $display(
                    "Core %0d written pixels: %0d",
                    g, write_count
                );

                $display(
                    "Core %0d completed",
                    g
                );

                done_latched = 1;

            end

        end

    endgenerate

    // Main simulation control
    initial begin

        if (!$value$plusargs("CASE=%s", case_name))
            case_name = "case1_uniform";

        $display("================================");
        $display("QUAD CORE SOBEL SIMULATION");
        $display("Test case: %s", case_name);
        $display("Number of cores: %0d", CORES);
        $display("Tile size: %0d x %0d", WIDTH, HEIGHT);

        repeat (5) @(negedge clk);

        rst_n = 1;

        @(negedge clk);

        // Start all four cores simultaneously
        start = 1;

        @(negedge clk);

        start = 0;

        // Wait until all four cores complete
        wait (&finished);

        $display("================================");
        $display("ALL FOUR CORES COMPLETED");

        $display(
            "Total written pixels: %0d",
            PIXELS * CORES
        );

        $display(
            "Elapsed cycles: %0d",
            cycle_count
        );

        $display("QUAD SIMULATION COMPLETED");

        $finish;

    end

    // Timeout
    initial begin

        #20000000;

        $fatal(1, "Quad simulation timeout");

    end

endmodule