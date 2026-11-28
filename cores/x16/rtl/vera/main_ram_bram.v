// 128 KB VRAM as inferred block RAM. Replaces src/vera/main_ram.v (iCE40 SPRAM).
// Module name kept as main_ram so vram_if.v (pristine) instantiates it unchanged.
// 32-bit wide, 32K words, nibble write enables (8 x 4 bit), 1-clock read latency.
// Eight 32K x 4 slices (one per nibble lane) so each lane has its own write enable.
module main_ram(
    input  wire        clk,
    input  wire [14:0] bus_addr,
    input  wire [31:0] bus_wrdata,
    input  wire  [7:0] bus_wrnibblesel,
    output wire [31:0] bus_rddata,
    input  wire        bus_write);

    genvar i;
    generate for (i = 0; i < 8; i = i + 1) begin : lane
        (* ram_style = "block" *) reg [3:0] mem [0:32767];
        reg [3:0] rd_r;
        always @(posedge clk) begin
            if (bus_write && bus_wrnibblesel[i]) mem[bus_addr] <= bus_wrdata[4*i +: 4];
            rd_r <= mem[bus_addr];
        end
        assign bus_rddata[4*i +: 4] = rd_r;
        integer k;
        initial for (k = 0; k < 32768; k = k + 1) mem[k] = 4'd0;
    end endgenerate
endmodule
