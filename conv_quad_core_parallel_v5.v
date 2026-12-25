`timescale 1ns / 1ps

`timescale 1ns / 1ps

module conv_four_core_v5 #(
    parameter IMG_WIDTH  = 129,
    parameter IMG_HEIGHT = 129
)(
    input  wire clk,
    input  wire rst_n,
    input  wire start,
    output wire done,

    // =========================================================
    // Core 0：左上
    // =========================================================
    output wire [31:0] bram0_0_addr,
    input  wire [31:0] bram0_0_dout,
    output wire        bram0_0_en,

    output wire [31:0] bram1_0_addr,
    output wire [31:0] bram1_0_din,
    output wire [3:0]  bram1_0_we,

    // =========================================================
    // Core 1：右上
    // =========================================================
    output wire [31:0] bram0_1_addr,
    input  wire [31:0] bram0_1_dout,
    output wire        bram0_1_en,

    output wire [31:0] bram1_1_addr,
    output wire [31:0] bram1_1_din,
    output wire [3:0]  bram1_1_we,

    // =========================================================
    // Core 2：左下
    // =========================================================
    output wire [31:0] bram0_2_addr,
    input  wire [31:0] bram0_2_dout,
    output wire        bram0_2_en,

    output wire [31:0] bram1_2_addr,
    output wire [31:0] bram1_2_din,
    output wire [3:0]  bram1_2_we,

    // =========================================================
    // Core 3：右下
    // =========================================================
    output wire [31:0] bram0_3_addr,
    input  wire [31:0] bram0_3_dout,
    output wire        bram0_3_en,

    output wire [31:0] bram1_3_addr,
    output wire [31:0] bram1_3_din,
    output wire [3:0]  bram1_3_we
);

    // 各核心的完成訊號
    wire [3:0] core_done;

    // 四個核心都完成，整體才完成
    assign done = &core_done;

    // =========================================================
    // Core 0
    // =========================================================
    conv_speed_up_pipeline_in_read_pixel_v4 #(
        .IMG_WIDTH  (IMG_WIDTH),
        .IMG_HEIGHT (IMG_HEIGHT)
    ) u_conv0 (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (start),
        .done       (core_done[0]),

        .bram0_addr (bram0_0_addr),
        .bram0_dout (bram0_0_dout),
        .bram0_en   (bram0_0_en),

        .bram1_addr (bram1_0_addr),
        .bram1_din  (bram1_0_din),
        .bram1_we   (bram1_0_we)
    );

    // =========================================================
    // Core 1
    // =========================================================
    conv_speed_up_pipeline_in_read_pixel_v4 #(
        .IMG_WIDTH  (IMG_WIDTH),
        .IMG_HEIGHT (IMG_HEIGHT)
    ) u_conv1 (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (start),
        .done       (core_done[1]),

        .bram0_addr (bram0_1_addr),
        .bram0_dout (bram0_1_dout),
        .bram0_en   (bram0_1_en),

        .bram1_addr (bram1_1_addr),
        .bram1_din  (bram1_1_din),
        .bram1_we   (bram1_1_we)
    );

    // =========================================================
    // Core 2
    // =========================================================
    conv_speed_up_pipeline_in_read_pixel_v4 #(
        .IMG_WIDTH  (IMG_WIDTH),
        .IMG_HEIGHT (IMG_HEIGHT)
    ) u_conv2 (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (start),
        .done       (core_done[2]),

        .bram0_addr (bram0_2_addr),
        .bram0_dout (bram0_2_dout),
        .bram0_en   (bram0_2_en),

        .bram1_addr (bram1_2_addr),
        .bram1_din  (bram1_2_din),
        .bram1_we   (bram1_2_we)
    );

    // =========================================================
    // Core 3
    // =========================================================
    conv_speed_up_pipeline_in_read_pixel_v4 #(
        .IMG_WIDTH  (IMG_WIDTH),
        .IMG_HEIGHT (IMG_HEIGHT)
    ) u_conv3 (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (start),
        .done       (core_done[3]),

        .bram0_addr (bram0_3_addr),
        .bram0_dout (bram0_3_dout),
        .bram0_en   (bram0_3_en),

        .bram1_addr (bram1_3_addr),
        .bram1_din  (bram1_3_din),
        .bram1_we   (bram1_3_we)
    );

endmodule

module conv_speed_up_pipeline_in_read_pixel_v4 #(
    parameter IMG_WIDTH  = 256,
    parameter IMG_HEIGHT = 256
)(
    input clk,
    input rst_n,

    input  start,
    output done,

    // BRAM0 Ports
    output reg [31:0] bram0_addr,
    input      [31:0] bram0_dout,
    output            bram0_en,

    // BRAM1 Ports
    output reg [31:0] bram1_addr,
    output reg [31:0] bram1_din,
    output reg [3:0]  bram1_we
);

localparam IDLE           = 4'd0;
localparam READ_ONE_ROW   = 4'd1;
localparam ROW_START      = 4'd2;
localparam READ_ROW       = 4'd3;
localparam WAIT_ROW_DATA  = 4'd4;
localparam ROW_END        = 4'd5;
localparam PAD_BOTTOM_ROW = 4'd6;
localparam WAIT_LAST_PIXEL = 4'd7;
localparam DONE           = 4'd8;

assign req_valid = (state == READ_ROW);

reg [3:0] state, next_state;

integer i;

reg [7:0] kernel1 [8:0];             // vertical Sobel kernel
reg [7:0] kernel2 [8:0];             // horizontal Sobel kernel

reg [$clog2(IMG_WIDTH)-1:0]  x;      // current x position
reg [$clog2(IMG_HEIGHT)-1:0] y;      // current y position

reg [7:0] buffer [0:8];              // pixel buffer

reg signed [15:0] mul1 [8:0];        // MUL result of vertical Sobel filter
reg signed [15:0] mul2 [8:0];        // MUL result of horizontal Sobel filter
reg signed [15:0] acc1;              // accumulated result of vertical Sobel filter
reg signed [15:0] acc2;              // accumulated result of horizontal Sobel filter

reg [15:0] mag;                      // magnitude
reg [7:0]  mag_clipped;              // clipped magnitude

///////////////////////////////////////////////////////
reg [7 : 0] a_buffer [255 : 0];
reg [7 : 0] b_buffer [255 : 0];
wire a_top_b_mid;       
reg [9 : 0] load_one_row_counter; // atleast 256 * 2 + 2 
///////////////////////////////////////////////////////
reg        window_valid;
reg [31:0] window_addr;
reg        mul_valid;
reg [31:0] mul_addr;
reg        acc_valid;
reg [31:0] acc_addr;

reg [$clog2(IMG_WIDTH)-1:0]  req_x;
reg [$clog2(IMG_HEIGHT)-1:0] req_y;

wire req_valid;

reg req_valid_delay1;
reg req_valid_delay2;

reg [$clog2(IMG_WIDTH)-1:0]  req_x_delay1, req_x_delay2;
reg [$clog2(IMG_HEIGHT)-1:0] req_y_delay1, req_y_delay2;

wire window_finished;
assign window_finished =  (column_valid && (column_x != 0)) || (state == ROW_END);   //////////////////////////////////////////////////////////////////////

wire last_write;

assign last_write = (bram1_we == 4'b1111) && (bram1_addr == (IMG_WIDTH * IMG_HEIGHT - 1) * 4);

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        req_valid_delay1 <= 1'b0;
        req_valid_delay2 <= 1'b0;

        req_x_delay1 <= 0;
        req_x_delay2 <= 0;
        req_y_delay1 <= 0;
        req_y_delay2 <= 0;
    end else begin
        // request valid
        req_valid_delay1 <= req_valid;
        req_valid_delay2 <= req_valid_delay1;
        
        // request position    
        req_x_delay1 <= req_x;
        req_x_delay2 <= req_x_delay1;
        req_y_delay1 <= req_y;
        req_y_delay2 <= req_y_delay1;
    end
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        req_x <= 0;
        req_y <= 0;
    end else if (state == ROW_START) begin
        req_x <= 0;
        
        if (y < IMG_HEIGHT - 1)
            req_y <= y + 1'b1;
        else
            req_y <= 0;  // 最後一列走補零，不發 BRAM 請求
            
    end else if (req_valid || state == PAD_BOTTOM_ROW) begin
        if (req_x < IMG_WIDTH - 1)
            req_x <= req_x + 1'b1;
    end
end

initial begin
    kernel1[0] =  8'sd1;
    kernel1[1] =  0;
    kernel1[2] =  -8'sd1;
    kernel1[3] =  8'sd2;
    kernel1[4] =  0;
    kernel1[5] =  -8'sd2;
    kernel1[6] =  8'sd1;
    kernel1[7] =  0;
    kernel1[8] =  -8'sd1;

    kernel2[0] =  8'sd1;
    kernel2[1] =  8'sd2;
    kernel2[2] =  8'sd1;
    kernel2[3] =  0;
    kernel2[4] =  0;
    kernel2[5] =  0;
    kernel2[6] =  -8'sd1;
    kernel2[7] =  -8'sd2;
    kernel2[8] =  -8'sd1;
end

assign a_top_b_mid = y % 2 == 1; //really good ///////////////rrrrrrrrrrrrrrrrrrrr remember to explain

// 保存這份視窗的標記
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        window_valid <= 1'b0;
        window_addr  <= 32'd0;
    end else begin
        window_valid <= window_finished;

        if (window_finished)
            window_addr <= (y * IMG_WIDTH + x) * 4;
    end
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        mul_valid <= 1'b0;
        mul_addr  <= 32'd0;
    end else begin
        mul_valid <= window_valid;

        if (window_valid)
            mul_addr <= window_addr;
    end
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        acc_valid <= 1'b0;
        acc_addr  <= 32'd0;
    end else begin
        acc_valid <= mul_valid;

        if (mul_valid)
            acc_addr <= mul_addr;
    end
end


always @(*) begin
    next_state = state;

    case (state)
        IDLE:
            if (start)
                next_state = READ_ONE_ROW;

        READ_ONE_ROW:
            if (load_one_row_counter == IMG_WIDTH + 1)
                next_state = ROW_START;

        ROW_START:
            if (y == IMG_HEIGHT - 1)
                next_state = PAD_BOTTOM_ROW;
            else
                next_state = READ_ROW;

        READ_ROW:
            // 這個邊緣送出最後一欄地址
            if (req_x == IMG_WIDTH - 1)
                next_state = WAIT_ROW_DATA;

        WAIT_ROW_DATA:
            // 這個邊緣接收最後一欄資料
            if (req_valid_delay2 &&
                req_x_delay2 == IMG_WIDTH - 1)
                next_state = ROW_END;

        PAD_BOTTOM_ROW:
            // 這個邊緣提供最後一個下方零像素
            if (req_x == IMG_WIDTH - 1)
                next_state = ROW_END;

        ROW_END:
            // 這個狀態會產生最右邊的補零視窗
            if (y == IMG_HEIGHT - 1)
                next_state = WAIT_LAST_PIXEL;
            else
                next_state = ROW_START;

        WAIT_LAST_PIXEL:
            if (last_write)
                next_state = DONE;

        DONE:
            next_state = start ? DONE : IDLE;

        default:
            next_state = IDLE;
    endcase
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        load_one_row_counter <= 0;
    end
    else if (state == READ_ONE_ROW) begin
        load_one_row_counter <= load_one_row_counter + 1;
    end
    else begin
        load_one_row_counter <= 0;
    end
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        state <= IDLE;
    else
        state <= next_state;
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        x <= 0;
        y <= 0;

    end else if (state == IDLE && start) begin
        x <= 0;
        y <= 0;

    end else if (state == ROW_START) begin
        x <= 0;

    end else if (state == ROW_END) begin
        x <= 0;

        if (y < IMG_HEIGHT - 1)
            y <= y + 1'b1;

    end else if (window_finished) begin
        x <= x + 1'b1;
    end
end

/*
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        bram0_addr <= 32'd0;
    end 
    else if (state == READ_ONE_ROW) begin
        bram0_addr <= load_one_row_counter * 4;
    end
    else if (state == READ_2_PIXELS) begin
        case (counter)
            4'd0: bram0_addr <= (y == IMG_HEIGHT  - 1) ? 0 :  ((y + 1) * IMG_WIDTH + x) * 4;                          // bottom
            4'd1: bram0_addr <= (x == IMG_WIDTH - 1 || y == IMG_HEIGHT  - 1) ? 0 : ((y + 1) * IMG_WIDTH + x + 1) * 4; //bottom right 
            
        endcase
    end else if (state == READ_1_PIXELS) begin
        case (counter)
            4'd0: bram0_addr <= (x == IMG_WIDTH - 1 || y == IMG_HEIGHT - 1) ? 0 : ((y + 1) * IMG_WIDTH + x + 1) * 4; // left bottom one
           
        endcase
    end else begin
        bram0_addr <= 32'd0;
    end
end
*/
/////////////////////////  new bram0 logic   ////////////////////////////////
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        bram0_addr <= 32'd0;
    end else if (state == READ_ONE_ROW) begin
        bram0_addr <= load_one_row_counter * 4;
    end else if (req_valid) begin
        bram0_addr <= (req_y * IMG_WIDTH + req_x) * 4;
    end
end



wire column_valid;
assign column_valid = req_valid_delay2 || (state == PAD_BOTTOM_ROW);

wire [$clog2(IMG_WIDTH)-1:0] column_x;
assign column_x = (state == PAD_BOTTOM_ROW) ? req_x : req_x_delay2;

////////////////////////////  buffer loading  /////////////////////////////////
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        for (i = 0; i < 9; i = i + 1)
            buffer[i] <= 8'd0;

    end else if (state == READ_ONE_ROW) begin
        // 預載第一列到 A
        if (load_one_row_counter >= 2 &&
            load_one_row_counter < IMG_WIDTH + 2) begin
            a_buffer[load_one_row_counter - 2]
                <= bram0_dout[7:0];
        end

    end else if (state == ROW_START) begin
        // 每列開始前清空視窗，建立左側補零
        for (i = 0; i < 9; i = i + 1)
            buffer[i] <= 8'd0;

    end else if (column_valid) begin
        // 舊六格左移
        buffer[0] <= buffer[1];
        buffer[1] <= buffer[2];

        buffer[3] <= buffer[4];
        buffer[4] <= buffer[5];

        buffer[6] <= buffer[7];
        buffer[7] <= buffer[8];

        // 右上：第一列補零，其他列從 A/B 取得
        buffer[2] <= (y == 0) ? 8'd0 :
                     (a_top_b_mid ? a_buffer[column_x]
                                  : b_buffer[column_x]);

        // 右中：從保存目前影像列的 A/B 取得
        buffer[5] <= a_top_b_mid ? b_buffer[column_x]
                                : a_buffer[column_x];

        // 右下：最後一列補零，其他列用新讀像素
        buffer[8] <= (state == PAD_BOTTOM_ROW)
                     ? 8'd0 : bram0_dout[7:0];

        // 真實回傳像素也存入列 buffer
        if (req_valid_delay2) begin
            if (a_top_b_mid)
                a_buffer[column_x] <= bram0_dout[7:0];
            else
                b_buffer[column_x] <= bram0_dout[7:0];
        end

    end else if (state == ROW_END) begin
        // 列尾再左移一次，右側整欄補零
        buffer[0] <= buffer[1];
        buffer[1] <= buffer[2];
        buffer[2] <= 8'd0;

        buffer[3] <= buffer[4];
        buffer[4] <= buffer[5];
        buffer[5] <= 8'd0;

        buffer[6] <= buffer[7];
        buffer[7] <= buffer[8];
        buffer[8] <= 8'd0;
    end
end

// mul1, mul2
always @(posedge clk) begin
    for (i = 0; i < 9; i = i + 1) begin
        mul1[i] <= $signed({ 1'b0, buffer[i] }) * $signed(kernel1[i]);
        mul2[i] <= $signed({ 1'b0, buffer[i] }) * $signed(kernel2[i]);
    end
end


// acc1, acc2
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        acc1 <= 16'd0;
        acc2 <= 16'd0;
    end else if (mul_valid) begin
        acc1 <= mul1[0] + mul1[1] + mul1[2]
                + mul1[3] + mul1[4] + mul1[5]
                + mul1[6] + mul1[7] + mul1[8];

        acc2 <= mul2[0] + mul2[1] + mul2[2]
                + mul2[3] + mul2[4] + mul2[5]
                + mul2[6] + mul2[7] + mul2[8];
    end else begin
        acc1 <= 16'd0;
        acc2 <= 16'd0;
    end
end

// Magnitude Calculation
always @(*) begin
    // abs(acc1) + abs(acc2)
    mag = ((acc1 < 0) ? -acc1 : acc1) + ((acc2 < 0) ? -acc2 : acc2);

    // Clip to 8 bits
    mag_clipped = (mag > 16'd255) ? 8'd255 : mag[7:0];
end

////////////////////////////////////////////////////////////////////////////////
// Output Logic
////////////////////////////////////////////////////////////////////////////////

// Todo : Complete the missing BRAM1 write enable and address assignments.
// bram1_we

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        bram1_we   <= 4'b0000;
        bram1_addr <= 32'd0;
        bram1_din  <= 32'd0;
    end else begin
        bram1_we <= acc_valid ? 4'b1111 : 4'b0000;

        if (acc_valid) begin
            bram1_addr <= acc_addr;
            bram1_din  <= {24'd0, mag_clipped};
        end
    end
end

// Todo : Complete the missing bram0_en and done assignments.
// bram0_en, done
assign bram0_en = (state == READ_ONE_ROW) || req_valid_delay1;
assign done = (state == DONE) ? 1'b1 : 1'b0;

endmodule
