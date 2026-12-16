`timescale 1ns / 1ps

module conv_speed_up_pipeline_v3 #(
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

// state
localparam IDLE             = 3'd0;
localparam READ_2_PIXELS    = 3'd1;
localparam READ_1_PIXELS    = 3'd2;
localparam WAIT_LAST_PIXEL  = 3'd3;
localparam DONE             = 3'd6;
localparam READ_ONE_ROW     = 3'd7;

integer i;

reg [2:0] state, next_state;

reg [7:0] kernel1 [8:0];             // vertical Sobel kernel
reg [7:0] kernel2 [8:0];             // horizontal Sobel kernel

reg [$clog2(IMG_WIDTH)-1:0]  x;      // current x position
reg [$clog2(IMG_HEIGHT)-1:0] y;      // current y position

reg [$clog2(IMG_WIDTH)-1:0]  next_x; // next x position
reg [$clog2(IMG_HEIGHT)-1:0] next_y; // next y position

reg [3:0] counter;                   // counter to control reading pixels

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

wire window_finished;
assign window_finished = ( (state == READ_2_PIXELS) && (counter == 3) ) || ( (state == READ_1_PIXELS) && (counter == 2) ); // whiw pixelsch means finish reading new pixels

wire last_write;

assign last_write = (bram1_we == 4'b1111) && (bram1_addr == (IMG_WIDTH * IMG_HEIGHT - 1) * 4);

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
            next_state = start ? READ_ONE_ROW : IDLE;
       
       READ_ONE_ROW:                           // the time buffer  get the  (IMG_WIDTH - 1)th data
            next_state = (load_one_row_counter === IMG_WIDTH + 1) ?  READ_2_PIXELS : READ_ONE_ROW;
            
       READ_2_PIXELS, READ_1_PIXELS: begin
            if (window_finished) begin
                if (x == IMG_WIDTH - 1 && y == IMG_HEIGHT - 1)
                    next_state = WAIT_LAST_PIXEL;
                else if (x == IMG_WIDTH - 1)
                    next_state = READ_2_PIXELS;
                else
                    next_state = READ_1_PIXELS;
            end
        end
        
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

// next_x, next_y
always @(*) begin
    next_x = (x == IMG_WIDTH - 1) ? 0 : x + 1;
    next_y = (x == IMG_WIDTH - 1) ? y + 1 : y;
end

// x, y
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        x <= 0;
        y <= 0;
    end else if (state == IDLE && start) begin
        x <= 0;
        y <= 0;
    end else if (window_finished) begin      // originally (state == WRITE) but now window_finished
        x <= next_x;
        y <= next_y;
    end
end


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

// counter
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) 
        counter <= 4'd0;
    else if (window_finished)
        counter <= 4'd0;   
    else if (state == READ_2_PIXELS || state == READ_1_PIXELS) 
        counter <= counter + 4'd1;
    else 
        counter <= 4'd0;
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        for (i = 0; i < 9; i = i + 1) begin
            buffer[i] <= 8'd0;
        end
    end
    else if (state == READ_ONE_ROW) begin
        if (load_one_row_counter >= 2 && load_one_row_counter < IMG_WIDTH + 2) begin
            a_buffer[load_one_row_counter - 2] <= bram0_dout[7:0];
        end
    end
    else if (state == READ_2_PIXELS) begin 
        case (counter)
        
            4'd0: begin
                 buffer[0] <= 8'd0;
                 buffer[1] <= (y == 0) ? 8'd0 : ( (a_top_b_mid) ? a_buffer[x] : b_buffer[x]);
                 buffer[2] <= (x == IMG_WIDTH - 1 || y == 0)? 8'd0 : ( (a_top_b_mid) ? a_buffer[x + 1] : b_buffer[x + 1]);  
                 buffer[3] <= 8'd0;
                 buffer[4] <= ( (a_top_b_mid) ? b_buffer[x] : a_buffer[x]);
                 buffer[5] <= (x == IMG_WIDTH - 1) ? 8'd0 : ( (a_top_b_mid) ? b_buffer[x + 1] : a_buffer[x + 1]);
                 buffer[6] <= 8'd0;
            end
                           
            4'd2: begin 
                buffer[7] <= (y == IMG_HEIGHT - 1) ? 8'd0 : bram0_dout[7:0];
                if (y != IMG_HEIGHT - 1) begin
                    if (a_top_b_mid) a_buffer[x] <= bram0_dout[7:0];
                    else             b_buffer[x] <= bram0_dout[7:0]; 
                end
            end  
            
            4'd3: begin 
                buffer[8] <= (y == IMG_HEIGHT - 1) ? 8'd0 : bram0_dout[7:0];
                if (y != IMG_HEIGHT - 1) begin
                    if (a_top_b_mid) a_buffer[x + 1] <= bram0_dout[7:0];
                    else             b_buffer[x + 1] <= bram0_dout[7:0]; 
                end
            end  
       
        endcase
    end else if (state == READ_1_PIXELS) begin
        case (counter)
            
            4'd0: begin
                 buffer[0] <= buffer[1];
                 buffer[1] <= buffer[2];
                 
                 buffer[3] <= buffer[4];
                 buffer[4] <= buffer[5];
                 
                 buffer[6] <= buffer[7];
                 buffer[7] <= buffer[8];
                 
                 buffer[2] <= ((x == IMG_WIDTH - 1) || (y == 0)) ? 8'd0 : ((a_top_b_mid) ? a_buffer[x + 1]: b_buffer[x + 1]);
                 
                 buffer[5] <= ((x == IMG_WIDTH - 1)) ? 8'd0 : ((a_top_b_mid) ? b_buffer[x + 1]: a_buffer[x + 1]);
            end
            4'd2: begin 
                buffer[8] <= ((y == IMG_HEIGHT - 1) || (x == IMG_WIDTH - 1)) ? 8'd0 : bram0_dout[7:0];
                if ((y != IMG_HEIGHT - 1) && (x != IMG_WIDTH - 1)) begin
                    if (a_top_b_mid) a_buffer[x + 1] <= bram0_dout[7:0];
                    else             b_buffer[x + 1] <= bram0_dout[7:0]; 
                end
            end  
             
        endcase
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
assign bram0_en = (state == READ_ONE_ROW || state == READ_2_PIXELS || state == READ_1_PIXELS) ? 1'b1 : 1'b0;
assign done = (state == DONE) ? 1'b1 : 1'b0;

endmodule
