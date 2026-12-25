// =============================================================================
// Module: bram_dual_port
// Description: 真雙埠 BRAM 模組 (True Dual-Port BRAM)
//              支援 PS/CDMA 端讀寫與 FPGA Core 端平行存取
// =============================================================================

module bram_dual_port #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 14,
    parameter DEPTH = 16384
)(
    input  wire                    clk,
    // Port A
    input  wire                    wea,
    input  wire [ADDR_WIDTH-1:0]   addra,
    input  wire [DATA_WIDTH-1:0]   dina,
    output reg  [DATA_WIDTH-1:0]   douta,
    // Port B
    input  wire                    web,
    input  wire [ADDR_WIDTH-1:0]   addrb,
    input  wire [DATA_WIDTH-1:0]   dinb,
    output reg  [DATA_WIDTH-1:0]   doutb
);

    // 宣告內部記憶體陣列 (Block RAM)
    (* ram_style = "block" *) reg [DATA_WIDTH-1:0] ram [0:DEPTH-1];

    // Port A
    always @(posedge clk) begin
        if (wea) begin
            ram[addra] <= dina;
        end
        douta <= ram[addra];
    end

    // Port B
    always @(posedge clk) begin
        if (web) begin
            ram[addrb] <= dinb;
        end
        doutb <= ram[addrb];
    end

endmodule
