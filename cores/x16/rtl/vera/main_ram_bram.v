// 128 KB VRAM as inferred block RAM. Replaces src/vera/main_ram.v (iCE40 SPRAM).
// Module name kept as main_ram so vram_if.v (pristine) instantiates it unchanged.
// Port behaviour as upstream: 32-bit wide, 32K words, 1-clock read latency (data
// 4 banks of 8192x32 (32 KB each) = 128 KB = 32 RAMB36 (each bank 8 RAMB36 at 32-bit width, or 16 RAMB18).
module main_ram(
    input  wire        clk,
    input  wire [14:0] bus_addr,
    input  wire [31:0] bus_wrdata,
    input  wire  [3:0] bus_wrbytesel,
    output wire [31:0] bus_rddata,
    input  wire        bus_write);

    wire [31:0] q [0:3];
    reg  [1:0]  sel_r;
    always @(posedge clk) sel_r <= bus_addr[14:13];
    assign bus_rddata = q[sel_r];

    genvar i;
    generate for (i = 0; i < 4; i = i + 1) begin : bank
        // 8192 x 32 with byte enables (RAMB36 SDP/TDP byte-write template)
        (* ram_style = "block" *) reg [31:0] mem [0:8191];
        reg [31:0] rd_r;
        wire we = bus_write && (bus_addr[14:13] == i);
        always @(posedge clk) begin
            if (we) begin
                if (bus_wrbytesel[0]) mem[bus_addr[12:0]][7:0]   <= bus_wrdata[7:0];
                if (bus_wrbytesel[1]) mem[bus_addr[12:0]][15:8]  <= bus_wrdata[15:8];
                if (bus_wrbytesel[2]) mem[bus_addr[12:0]][23:16] <= bus_wrdata[23:16];
                if (bus_wrbytesel[3]) mem[bus_addr[12:0]][31:24] <= bus_wrdata[31:24];
            end
            rd_r <= mem[bus_addr[12:0]];
        end
        assign q[i] = rd_r;
        integer k;
        initial for (k = 0; k < 8192; k = k + 1) mem[k] = 32'd0;
    end endgenerate
endmodule
