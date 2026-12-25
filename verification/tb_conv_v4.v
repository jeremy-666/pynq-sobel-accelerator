module tb_conv_v4;

    parameter WIDTH = 256;
    parameter HEIGHT = 256;
    parameter PIXELS = WIDTH * HEIGHT;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    wire done;

    wire [31:0] bram0_addr;
    reg  [31:0] bram0_dout = 0;
    wire bram0_en;

    wire [31:0] bram1_addr;
    wire [31:0] bram1_din;
    wire [3:0] bram1_we;

    reg [31:0] input_mem [0:PIXELS-1];
    reg [31:0] output_mem [0:PIXELS-1];

    reg written [0:PIXELS-1];

    integer i;
    integer write_count = 0;
    integer cycle_count = 0;

    string input_file;
    string output_file;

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

            bram0_dout <= input_mem[bram0_addr / 4];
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

    initial begin

        if (!$value$plusargs("INPUT=%s", input_file))
            input_file =
                "verification/testcases/case1_uniform.hex";

        if (!$value$plusargs("OUTPUT=%s", output_file))
            output_file =
                "verification/results/case1_uniform_v4.hex";

        // Initialize memories
        for (i = 0; i < PIXELS; i = i + 1) begin
            output_mem[i] = 32'hXXXXXXXX;
            written[i] = 0;
        end

        $readmemh(input_file, input_mem);

        $display("Input: %s", input_file);
        $display("Starting V4 pipeline simulation");

        // Reset
        repeat (5) @(negedge clk);
        rst_n = 1;

        // Start pulse
        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        // Wait for completion
        wait (done === 1'b1);

        // Allow final BRAM write to finish
        repeat (2) @(negedge clk);

        if (write_count != PIXELS)
            $fatal(1, "Incorrect pixel write count");

        for (i = 0; i < PIXELS; i = i + 1) begin
            if (written[i] !== 1'b1)
                $fatal(1, "Missing pixel: %0d", i);

            if (^output_mem[i] === 1'bx)
                $fatal(1, "Unknown output: %0d", i);
        end

        $writememh(output_file, output_mem);

        $display("Written pixels: %0d", write_count);
        $display("Elapsed cycles: %0d", cycle_count);
        $display("Output: %s", output_file);
        $display("SIMULATION COMPLETED");

        $finish;
    end

    // Simulation timeout
    initial begin
        #20000000;
        $fatal(1, "Simulation timeout");
    end

endmodule
