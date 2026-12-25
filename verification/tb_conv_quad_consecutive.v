`timescale 1ns / 1ps

module tb_conv_quad_consecutive;

    parameter WIDTH = 129;
    parameter HEIGHT = 129;
    parameter PIXELS = WIDTH * HEIGHT;
    parameter CORES = 4;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    reg load_frame = 0;

    wire [CORES-1:0] done;
    wire [CORES-1:0] finished;

    integer cycle_count = 0;
    integer start_cycle;

    string case_name;

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (rst_n)
            cycle_count <= cycle_count + 1;
    end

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

            // Input BRAM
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

            // Output BRAM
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

            // Load and verify each frame
            initial begin

                forever begin

                    @(posedge load_frame);

                    done_latched = 0;
                    write_count = 0;

                    input_file = $sformatf(
                        "verification/quad_testcases/%s_core%0d.hex",
                        case_name, g
                    );

                    output_file = $sformatf(
                        "verification/results/%s_quad_consecutive_core%0d.hex",
                        case_name, g
                    );

                    for (i = 0; i < PIXELS; i = i + 1)
                    begin

                        output_mem[i] = 32'hXXXXXXXX;
                        written[i] = 0;

                    end

                    $readmemh(input_file, input_mem);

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

                    $writememh(
                        output_file,
                        output_mem
                    );

                    $display(
                        "Core %0d written pixels: %0d",
                        g, write_count
                    );

                    done_latched = 1;

                end

            end

        end

    endgenerate

    // Execute one frame without resetting DUTs
    task run_case(input string name);

        begin

            @(negedge clk);

            if (done !== 4'b0000)
                $fatal(1, "Cores not ready");

            case_name = name;

            $display("--------------------------------");
            $display("Test case: %s", case_name);

            load_frame = 1;

            @(negedge clk);

            load_frame = 0;

            start_cycle = cycle_count;

            start = 1;

            @(negedge clk);

            start = 0;

            wait (&finished);

            $display(
                "Total written pixels: %0d",
                PIXELS * CORES
            );

            $display(
                "Elapsed cycles: %0d",
                cycle_count - start_cycle
            );

            $display("ALL FOUR CORES COMPLETED");
            $display("FRAME COMPLETED");

        end

    endtask

    initial begin

        $display("================================");
        $display("QUAD CONSECUTIVE START TEST");
        $display("Reset performed only once");

        repeat (5) @(negedge clk);

        rst_n = 1;

        run_case("case1_uniform");
        run_case("case2_edge");
        run_case("case3_random");

        $display("================================");
        $display("ALL THREE FRAMES COMPLETED");
        $display("QUAD CONSECUTIVE SIMULATION COMPLETED");

        $finish;

    end

    initial begin

        #30000000;

        $fatal(
            1,
            "Quad consecutive simulation timeout"
        );

    end

endmodule