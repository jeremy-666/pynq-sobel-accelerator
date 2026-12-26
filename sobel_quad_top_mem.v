`timescale 1ns / 1ps

// Four-quadrant memory top. Core order: 0 TL, 1 TR, 2 BL, 3 BR.
// External addresses remain FULL-IMAGE PIXEL INDICES in raster order.
// Default: index = y*256+x, range 0..65535. These are NOT AXI byte addresses.
// A 32-bit-word AXI adapter must use (byte_offset >> 2) and the low data byte.
// No AXI/CDMA protocol implementation is included in this module.
//
// A write to BRAM0 is replicated into every tile that needs that pixel,
// including halo overlap. Each input bank stores 129x129 pixels by default.
// Each V4 computes the full tile; only its 128x128 useful region is written
// to its output bank. External BRAM1 reads reconstruct the original raster.
// Host software must supply ONE full image, not four concatenated tiles.
//
// Both external read ports have ONE synchronous read cycle of latency.
// Host writes are accepted only while ap_idle=1 (and rst_n=1).
// ap_done is sticky until the next accepted start; ap_ready marks acceptance
// availability. A held ap_start must go low before a new job can be accepted.
// Memories are not reset. Write the full input image before each computation.
module sobel_quad_top_mem #(
    parameter IMG_WIDTH = 256,
    parameter IMG_HEIGHT = 256,
    parameter PIXEL_DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 16
)(
    input  wire                        clk,
    input  wire                        rst_n,
    input  wire                        ap_start,
    output reg                         ap_done,
    output wire                        ap_idle,
    output wire                        ap_ready,

    input  wire                        ext_bram0_we,
    input  wire [ADDR_WIDTH-1:0]       ext_bram0_addr,
    input  wire [PIXEL_DATA_WIDTH-1:0] ext_bram0_din,
    output wire [PIXEL_DATA_WIDTH-1:0] ext_bram0_dout,

    input  wire                        ext_bram1_we,
    input  wire [ADDR_WIDTH-1:0]       ext_bram1_addr,
    input  wire [PIXEL_DATA_WIDTH-1:0] ext_bram1_din,
    output wire [PIXEL_DATA_WIDTH-1:0] ext_bram1_dout
);
    localparam HALF_W = IMG_WIDTH / 2;
    localparam HALF_H = IMG_HEIGHT / 2;
    localparam TILE_W = HALF_W + 1;
    localparam TILE_H = HALF_H + 1;
    localparam TILE_PIXELS = TILE_W * TILE_H;
    localparam OUT_PIXELS = HALF_W * HALF_H;
    localparam TILE_AW = $clog2(TILE_PIXELS);
    localparam OUT_AW = $clog2(OUT_PIXELS);

    // Existing V4 has 8-bit pixels and 256-entry row buffers.
    // synthesis translate_off
    initial begin
        if (IMG_WIDTH < 4 || IMG_HEIGHT < 4 ||
            IMG_WIDTH % 2 != 0 || IMG_HEIGHT % 2 != 0 ||
            TILE_W > 256 || TILE_H > 256 || PIXEL_DATA_WIDTH != 8 ||
            ADDR_WIDTH < $clog2(IMG_WIDTH*IMG_HEIGHT) || ADDR_WIDTH > 32)
            $fatal(1, "Unsupported geometry, pixel width or external address width");
    end
    // synthesis translate_on

    localparam ST_IDLE = 2'd0, ST_START = 2'd1,
               ST_RUN = 2'd2, ST_RELEASE = 2'd3;
    reg [1:0] state;
    wire [3:0] core_done;
    // Remember each completion; no requirement that four done pulses overlap.
    reg [3:0] done_seen;
    wire core_start = (state == ST_START);
    assign ap_idle = (state == ST_IDLE) || (state == ST_RELEASE);
    assign ap_ready = (state == ST_IDLE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= ST_IDLE;
            ap_done <= 1'b0;
            done_seen <= 4'b0000;
        end else begin
            case (state)
                ST_IDLE: if (ap_start) begin
                    state <= ST_START;
                    ap_done <= 1'b0;
                    done_seen <= 4'b0000;
                end
                ST_START: state <= ST_RUN;
                ST_RUN: begin
                    done_seen <= done_seen | core_done;
                    if (&(done_seen | core_done)) begin
                        ap_done <= 1'b1;
                        state <= ST_RELEASE;
                    end
                end
                ST_RELEASE: if (!ap_start) state <= ST_IDLE;
                default: begin
                    state <= ST_IDLE;
                    ap_done <= 1'b0;
                    done_seen <= 4'b0000;
                end
            endcase
        end
    end

    wire [31:0] ext0_index = {{(32-ADDR_WIDTH){1'b0}}, ext_bram0_addr};
    wire [31:0] ext1_index = {{(32-ADDR_WIDTH){1'b0}}, ext_bram1_addr};
    wire ext0_valid = (ext0_index < IMG_WIDTH*IMG_HEIGHT);
    wire ext1_valid = (ext1_index < IMG_WIDTH*IMG_HEIGHT);
    wire [31:0] ext0_x = ext0_index % IMG_WIDTH;
    wire [31:0] ext0_y = ext0_index / IMG_WIDTH;
    wire [31:0] ext1_x = ext1_index % IMG_WIDTH;
    wire [31:0] ext1_y = ext1_index / IMG_WIDTH;
    wire [1:0] bank0 = {ext0_y >= HALF_H, ext0_x >= HALF_W};
    wire [1:0] bank1 = {ext1_y >= HALF_H, ext1_x >= HALF_W};

    // Memory output and its bank selector must describe the SAME sampled edge.
    reg [1:0] bank0_d1, bank1_d1;
    reg ext0_valid_d1, ext1_valid_d1;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bank0_d1 <= 0;
            bank1_d1 <= 0;
            ext0_valid_d1 <= 0;
            ext1_valid_d1 <= 0;
        end else begin
            bank0_d1 <= bank0;
            bank1_d1 <= bank1;
            ext0_valid_d1 <= ext0_valid;
            ext1_valid_d1 <= ext1_valid;
        end
    end

    wire [PIXEL_DATA_WIDTH-1:0] input_host_data [0:3];
    wire [PIXEL_DATA_WIDTH-1:0] output_host_data [0:3];
    assign ext_bram0_dout = ext0_valid_d1 ? input_host_data[bank0_d1] : 8'd0;
    assign ext_bram1_dout = ext1_valid_d1 ? output_host_data[bank1_d1] : 8'd0;

    genvar c;
    generate for (c = 0; c < 4; c = c + 1) begin : gen_bank
        // Right/bottom tiles begin one pixel before the quadrant boundary.
        localparam ORIGIN_X = ((c % 2) == 1) ? HALF_W-1 : 0;
        localparam ORIGIN_Y = ((c / 2) == 1) ? HALF_H-1 : 0;
        // Skip the leading halo on right/bottom outputs; left/top keep index 0.
        localparam KEEP_X = ((c % 2) == 1) ? 1 : 0;
        localparam KEEP_Y = ((c / 2) == 1) ? 1 : 0;
        localparam OUT_X = ((c % 2) == 1) ? HALF_W : 0;
        localparam OUT_Y = ((c / 2) == 1) ? HALF_H : 0;

        // Unsigned subtraction wraps below the origin, so the range test
        // rejects coordinates on either side without a signed comparison.
        wire input_hit = ext0_valid &&
            (ext0_x-ORIGIN_X) < TILE_W &&
            (ext0_y-ORIGIN_Y) < TILE_H;
        wire [31:0] host_in_index = input_hit ?
            (ext0_y-ORIGIN_Y)*TILE_W + ext0_x-ORIGIN_X : 32'd0;
        wire [31:0] host_out_index = (ext1_valid && bank1 == c) ?
            (ext1_y-OUT_Y)*HALF_W + ext1_x-OUT_X : 32'd0;

        wire [TILE_AW-1:0] core_raddr, core_waddr;
        wire [7:0] core_rdata, core_wdata;
        wire core_w_en;
        wire [31:0] write_index = {{(32-TILE_AW){1'b0}}, core_waddr};
        wire [31:0] write_x = write_index % TILE_W;
        wire [31:0] write_y = write_index / TILE_W;
        wire keep_output = (write_index < TILE_PIXELS) &&
            (write_x-KEEP_X) < HALF_W &&
            (write_y-KEEP_Y) < HALF_H;
        wire [31:0] cropped_index = keep_output ?
            (write_y-KEEP_Y)*HALF_W + write_x-KEEP_X : 32'd0;
        // Unused/dummy V4 addresses may occur outside valid reads.
        wire [TILE_AW-1:0] safe_raddr = (core_raddr < TILE_PIXELS) ?
            core_raddr : {TILE_AW{1'b0}};

        bram_dual_port #(
            .DATA_WIDTH(8), .ADDR_WIDTH(TILE_AW), .DEPTH(TILE_PIXELS)
        ) bram0_inst (
            .clk(clk),
            .wea(rst_n && ap_idle && ext_bram0_we && input_hit),
            .addra(host_in_index[TILE_AW-1:0]), .dina(ext_bram0_din),
            .douta(input_host_data[c]),
            .web(1'b0), .addrb(safe_raddr), .dinb(8'd0), .doutb(core_rdata)
        );

        bram_dual_port #(
            .DATA_WIDTH(8), .ADDR_WIDTH(OUT_AW), .DEPTH(OUT_PIXELS)
        ) bram1_inst (
            .clk(clk),
            .wea(rst_n && state == ST_RUN && core_w_en && keep_output),
            .addra(cropped_index[OUT_AW-1:0]), .dina(core_wdata), .douta(),
            .web(rst_n && ap_idle && ext_bram1_we && ext1_valid && bank1 == c),
            .addrb(host_out_index[OUT_AW-1:0]), .dinb(ext_bram1_din),
            .doutb(output_host_data[c])
        );

        sobel_core_wrapper #(
            .IMG_WIDTH(TILE_W), .SUB_HEIGHT(TILE_H), .CORE_ID(c),
            .DATA_WIDTH(8), .ADDR_WIDTH(TILE_AW)
        ) u_sobel_core (
            .clk(clk), .rst_n(rst_n), .start(core_start),
            .done(core_done[c]), .idle(),
            .raddr(core_raddr), .rdata(core_rdata), .r_en(),
            // Halo is in local BRAM0; no neighbour-data wiring is needed.
            .neighbor_rdata_prev(8'd0), .neighbor_rdata_next(8'd0),
            .w_en(core_w_en), .waddr(core_waddr), .wdata(core_wdata)
        );
    end endgenerate
endmodule
