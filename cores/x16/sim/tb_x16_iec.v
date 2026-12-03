`timescale 1ns/1ps
// Bench: VIA1 port B IEC glue (x16_iec + the real via6522, written / read like the CPU does: kernal/cbm/serial.s). Checks pin map, polarity (out: 1 pulls low;
// in: 1 = high), DDRB gating (output only drives while DDR bit = 1), reads of ORB for output bits, input bits, reset, and that nothing else on VIA1 (DDRA/ORA) moves the lines.
module tb_x16_iec;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1, ce = 0, stb = 0, we = 0; reg [3:0] ad = 0; reg [7:0] wd = 0; wire [7:0] rd, pbo, pbi;
    reg clk_dev = 1, data_dev = 1;                       // a device pulling lines low: 0 = pulling
    wire atn_o, clk_o, data_o;
    wire bus_clk = clk_o & clk_dev, bus_data = data_o & data_dev;   // wired AND, own pull included (iec_bus)
    wire [7:0] pao;
    via6522 via (.data_out(rd), .data_in(wd), .addr(ad), .strobe(stb), .we(we), .irq(), .porta_out(pao), .porta_in(8'hFF), .portb_out(pbo), .portb_in(pbi),
        .ca1_in(1'b1), .ca2_out(), .ca2_in(1'b1), .cb1_out(), .cb1_in(1'b1), .cb2_out(), .cb2_in(1'b1), .slow_clock(ce), .clk(clk), .reset(rst));
    x16_iec iec (.clk(clk), .rst(rst), .ddrb_wr(stb & we & (ad == 4'h2)), .wdata(wd), .pb_out(pbo), .pb_in(pbi),
        .iec_atn_o(atn_o), .iec_clk_o(clk_o), .iec_data_o(data_o), .iec_clk_i(bus_clk), .iec_data_i(bus_data));
    integer errs = 0; reg [7:0] r;
    task cpu_wr(input [3:0] a, input [7:0] d); begin
        @(negedge clk); ad = a; wd = d; we = 1; stb = 1; ce = 1; @(negedge clk); stb = 0; we = 0; ce = 0; repeat (3) @(negedge clk); end endtask
    task cpu_rd(input [3:0] a); begin
        @(negedge clk); ad = a; we = 0; stb = 1; ce = 1; @(negedge clk); r = rd; stb = 0; ce = 0; repeat (3) @(negedge clk); end endtask
    task expect_o(input [2:0] e, input [127:0] what); begin   // e = {atn,clk,data} released levels
        if ({atn_o, clk_o, data_o} !== e) begin errs = errs + 1; $display("FAIL %0s: lines %b exp %b", what, {atn_o, clk_o, data_o}, e); end end endtask
    task expect_r(input [7:0] m, input [7:0] v, input [127:0] what); begin
        if ((r & m) !== v) begin errs = errs + 1; $display("FAIL %0s: read %h mask %h exp %h", what, r, m, v); end end endtask
    initial begin
        #200 rst = 0; repeat (4) @(negedge clk);
        expect_o(3'b111, "after reset");
        cpu_wr(4'h0, 8'h38);                                 // ORB = ATN,CLK,DATA = 1 but DDRB still 0: input mode, nothing pulls
        expect_o(3'b111, "ORB 1 with DDRB 0");
        cpu_wr(4'h2, 8'h38);                                 // serial_init: DDRB = %00111000
        expect_o(3'b000, "DDRB set, ORB=38: all pulled low");
        cpu_wr(4'h0, 8'h00);                                 // serial_init: ATN, DATA, CLK released
        expect_o(3'b111, "ORB 00");
        cpu_wr(4'h0, 8'h08); expect_o(3'b011, "ATN low only");
        cpu_wr(4'h0, 8'h10); expect_o(3'b101, "CLK low only");
        cpu_wr(4'h0, 8'h20); expect_o(3'b110, "DATA low only");
        cpu_wr(4'h0, 8'hC7); expect_o(3'b111, "other bits do not drive");
        cpu_wr(4'h0, 8'h10); cpu_wr(4'h2, 8'h28); expect_o(3'b111, "DDRB without CLK: CLK released");
        // inputs: bit6 CLK in, bit7 DATA in, 1 = high
        cpu_wr(4'h2, 8'h38); cpu_wr(4'h0, 8'h00);
        cpu_rd(4'h0); expect_r(8'hC0, 8'hC0, "idle bus reads PB7,PB6 = 1");
        clk_dev = 0; cpu_rd(4'h0); expect_r(8'hC0, 8'h80, "device pulls CLK: PB6 = 0"); clk_dev = 1;
        data_dev = 0; cpu_rd(4'h0); expect_r(8'hC0, 8'h40, "device pulls DATA: PB7 = 0"); data_dev = 1;
        // our own pull is seen on the bus line (wired AND) as the real iec_bus does
        cpu_wr(4'h0, 8'h10); cpu_rd(4'h0); expect_r(8'hC0, 8'h80, "own CLK pull reads PB6 = 0");
        cpu_wr(4'h0, 8'h20); cpu_rd(4'h0); expect_r(8'hC0, 8'h40, "own DATA pull reads PB7 = 0");
        // output bits read back from ORB (DDRB = 1), input bits from the pins
        cpu_wr(4'h0, 8'h38); cpu_rd(4'h0); expect_r(8'h3F, 8'h3F, "ORB 38 read back, PB0-2 pins high"); cpu_wr(4'h0, 8'h10); cpu_rd(4'h0); expect_r(8'h38, 8'h10, "ORB 10 read back");
        // port A (I2C / pad: DDRA, ORA) must not disturb the lines
        cpu_wr(4'h0, 8'h00); expect_o(3'b111, "released");
        cpu_wr(4'h3, 8'hFF); cpu_wr(4'h1, 8'h00); expect_o(3'b111, "DDRA / ORA writes leave IEC alone");
        // DDRB back to 0 (input): lines released even though ORB is 1
        cpu_wr(4'h0, 8'h38); expect_o(3'b000, "pulled again"); cpu_wr(4'h2, 8'h00); expect_o(3'b111, "DDRB 0 releases");
        // reset
        cpu_wr(4'h2, 8'h38); expect_o(3'b000, "pulled"); rst = 1; repeat (3) @(negedge clk); rst = 0; repeat (3) @(negedge clk); expect_o(3'b111, "reset releases");
        if (errs == 0) $display("PASS tb_x16_iec"); else $display("FAIL tb_x16_iec errs=%0d", errs);
        $finish;
    end
endmodule
