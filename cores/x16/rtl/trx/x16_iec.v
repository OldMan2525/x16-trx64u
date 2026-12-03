// x16_iec: the IEC serial bus on VIA1 port B (x16-rom kernal/cbm/serial.s, inc/io.inc: d1prb = $9F00, d1ddrb = $9F02), clk_m.
//   PB3 ATN out, PB4 CLK out, PB5 DATA out: a 1 pulls the line low (inverters / open collector on the board, like the C64's CIA2). An output bit only pulls while
//   its DDRB bit is 1 (the VIA does not export DDRB, so it is shadowed here from the CPU's writes to register 2).
//   PB6 CLK in, PB7 DATA in: 1 = line high (not inverted; serial.s waits 'clock high' on bit 6, 'data must be hi' on bit 7). The X16 does not read ATN; PB0-2 idle high.
//   iec_*_o: 1 = released (open collector high), 0 = pulling low. iec_*_i: the bus line (wired AND, own pull included), 1 = high.
module x16_iec (
    input  wire       clk, rst,
    input  wire       ddrb_wr,                  // CPU write to VIA1 register 2 (DDRB) this cycle
    input  wire [7:0] wdata,
    input  wire [7:0] pb_out,                   // VIA1 port B output register (portb_out)
    output wire [7:0] pb_in,                    // to VIA1 portb_in
    output wire       iec_atn_o, iec_clk_o, iec_data_o,
    input  wire       iec_clk_i, iec_data_i
);
    reg [7:0] ddrb = 8'd0;
    always @(posedge clk) if (rst) ddrb <= 8'd0; else if (ddrb_wr) ddrb <= wdata;
    assign iec_atn_o  = !(ddrb[3] & pb_out[3]);
    assign iec_clk_o  = !(ddrb[4] & pb_out[4]);
    assign iec_data_o = !(ddrb[5] & pb_out[5]);
    assign pb_in = {iec_data_i, iec_clk_i, 6'h3F};
endmodule
