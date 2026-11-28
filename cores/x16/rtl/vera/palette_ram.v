// Replacement for the Lattice IP "palette_ram": 256 x 16, byte enables, 1-clock registered read.
// INIT_FILE: $readmemh image (pass the path of src/vera/palette_ram.mem).
module palette_ram #(parameter INIT_FILE = "palette_ram.mem") (
    input  wire        rst_i, wr_clk_i, rd_clk_i, wr_clk_en_i, rd_en_i, rd_clk_en_i, wr_en_i,
    input  wire [15:0] wr_data_i,
    input  wire  [1:0] ben_i,
    input  wire  [7:0] wr_addr_i, rd_addr_i,
    output reg  [15:0] rd_data_o);
    reg [15:0] mem [0:255];
    initial $readmemh(INIT_FILE, mem);
    always @(posedge wr_clk_i) if (wr_en_i) begin
        if (ben_i[0]) mem[wr_addr_i][7:0]  <= wr_data_i[7:0];
        if (ben_i[1]) mem[wr_addr_i][15:8] <= wr_data_i[15:8];
    end
    always @(posedge rd_clk_i) rd_data_o <= mem[rd_addr_i];
endmodule
