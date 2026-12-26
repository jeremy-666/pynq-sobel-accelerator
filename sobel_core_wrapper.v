`timescale 1ns / 1ps

// =============================================================================
// Module: sobel_core_wrapper
// Thin BRAM adapter around the existing V4 Sobel core.
//
// raddr / waddr are PIXEL INDICES, not byte addresses.
// V4 uses one 32-bit word per pixel and therefore produces byte addresses:
//     pixel_index = byte_address >> 2
//
// The input memory must return data one clock after sampling raddr.
// r_en identifies the valid read cycle. A continuously enabled synchronous
// memory is also supported; V4 ignores data outside its valid pipeline.
//
// Halo pixels must already be included in the input tile. This wrapper does
// not fetch pixels from a neighbouring core. The two legacy neighbour inputs
// remain in the port list only so existing named-port instances still compile.
//
// Existing default parameters are retained for interface compatibility.
// For the agreed quadrant layout, instantiate with IMG_WIDTH=129,
// SUB_HEIGHT=129 and ADDR_WIDTH=15. The memory layer still needs updating.
// =============================================================================
module sobel_core_wrapper #(
    parameter IMG_WIDTH  = 256,
    parameter SUB_HEIGHT = 64,
    parameter CORE_ID    = 0,
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 14
)(
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  start,
    output wire                  done,
    output wire                  idle,

    output wire [ADDR_WIDTH-1:0] raddr,
    input  wire [DATA_WIDTH-1:0] rdata,

    // Deprecated: halo pixels must be supplied by the input memory layout.
    input  wire [DATA_WIDTH-1:0] neighbor_rdata_prev,
    input  wire [DATA_WIDTH-1:0] neighbor_rdata_next,

    output wire                  w_en,
    output wire [ADDR_WIDTH-1:0] waddr,
    output wire [DATA_WIDTH-1:0] wdata,

    // Added read enable; old named-port instances may leave it unconnected.
    output wire                  r_en
);

    wire [31:0] core_bram0_addr;
    wire [31:0] core_bram1_addr;
    wire [31:0] core_bram1_din;
    wire [3:0]  core_bram1_we;

    // Width conversion also zero-extends the default 8-bit pixel to 32 bits.
    wire [31:0] core_bram0_dout = {{(32-DATA_WIDTH){1'b0}}, rdata};

    // Only the active transaction is tracked here. V4 owns all pixel counters,
    // window generation, arithmetic, valid/address propagation and completion.
    reg running;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            running <= 1'b0;
        else if (done)
            running <= 1'b0;
        else if (start && !running)
            running <= 1'b1;
    end

    assign idle  = !running;
    assign raddr = core_bram0_addr[ADDR_WIDTH+1:2];
    assign waddr = core_bram1_addr[ADDR_WIDTH+1:2];
    assign w_en  = (core_bram1_we == 4'b1111);
    assign wdata = core_bram1_din[DATA_WIDTH-1:0];

    conv_speed_up_pipeline_in_read_pixel_v4 #(
        .IMG_WIDTH  (IMG_WIDTH),
        .IMG_HEIGHT (SUB_HEIGHT)
    ) u_conv (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (start),
        .done       (done),
        .bram0_addr (core_bram0_addr),
        .bram0_dout (core_bram0_dout),
        .bram0_en   (r_en),
        .bram1_addr (core_bram1_addr),
        .bram1_din  (core_bram1_din),
        .bram1_we   (core_bram1_we)
    );

endmodule
