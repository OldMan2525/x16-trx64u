// Replacement for the Lattice IP "sprite_ram": 256 x 32, byte enables, 1-clock registered read.
module sprite_ram(
    input  wire        rst_i, wr_clk_i, rd_clk_i, wr_clk_en_i, rd_en_i, rd_clk_en_i, wr_en_i,
    input  wire [31:0] wr_data_i,
    input  wire  [3:0] ben_i,
    input  wire  [7:0] wr_addr_i, rd_addr_i,
    output reg  [31:0] rd_data_o);
    reg [31:0] mem [0:255];
    integer k; initial for (k = 0; k < 256; k = k + 1) mem[k] = 32'd0;
    always @(posedge wr_clk_i) if (wr_en_i) begin
        if (ben_i[0]) mem[wr_addr_i][7:0]   <= wr_data_i[7:0];
        if (ben_i[1]) mem[wr_addr_i][15:8]  <= wr_data_i[15:8];
        if (ben_i[2]) mem[wr_addr_i][23:16] <= wr_data_i[23:16];
        if (ben_i[3]) mem[wr_addr_i][31:24] <= wr_data_i[31:24];
    end
    always @(posedge rd_clk_i) rd_data_o <= mem[rd_addr_i];
endmodule
