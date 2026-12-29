// x16_cpu: one bus wrapper around the 65C02 (cpu_65c02) and the 65C816 (s816_cpu); cpu_sel latched while reset is high.
// A CPU cycle advances only when ce=1; din must be valid in the cycle the address is presented (async memory).
`timescale 1ns/1ps
module x16_cpu (
  input  wire        clk,
  input  wire        ce,
  input  wire        reset,
  input  wire        cpu_sel,     // 0 = 65C02, 1 = 65C816 (sampled during reset)
  input  wire        irq_n,
  input  wire        nmi_n,
  output wire [15:0] addr,
  output wire [7:0]  dout,
  input  wire [7:0]  din,
  output wire        we,
  output wire        cyc,         // 1 = real bus cycle (0: 816 internal cycles; 65C02 waiting in WAI, indexed address before its page carry)
  output wire        sync,        // opcode fetch (816: VPA&VDA)
  output wire        e_flag,      // 816 emulation flag (1 for the 65C02)
  output wire        vpb_n        // 0 = vector pull (the VPB pin; a program's own read of $FFFA-$FFFF is none)
);
reg sel_q = 1'b0;
always @(posedge clk) if (reset) sel_q <= cpu_sel;

wire rst02 = reset |  sel_q;
wire rst16 = reset | !sel_q;

// The Arlet core expects synchronous-memory timing (DI = data of the address of the previous cycle),
// so the async byte is registered at each enabled cycle.
reg [7:0] di02;
wire idle02, vec02, wai02;                   // wai02: stopped by WAI, the ticks go by without a bus cycle
wire ce02 = ce & !wai02;
always @(posedge clk) if (ce02) di02 <= din;
wire [15:0] ab02; wire [7:0] do02; wire we02, sync02;
cpu_65c02 u02 (.clk(clk), .reset(rst02), .AB(ab02), .DI(di02), .DO(do02), .WE(we02),
               .IRQ(!irq_n), .NMI(!nmi_n), .RDY(ce02), .SYNC(sync02), .IDLE(idle02), .VEC(vec02), .WAITING(wai02));

wire [23:0] a16; wire [7:0] do16; wire rwn16, vpa16, vda16, e16, rdyo16, mlb16, vpb16;
s816_cpu u16 (.clk(clk), .rst_n(!rst16), .ce(ce & sel_q), .rdy_in(1'b1), .nmi_n(nmi_n), .irq_n(irq_n),
              .abort_n(1'b1), .d_in(din), .d_out(do16), .a_out(a16), .we(rwn16), .rdy_out(rdyo16),
              .e_out(e16), .vpa(vpa16), .vda(vda16), .mlb(mlb16), .vpb(vpb16));

assign addr   = sel_q ? a16[15:0] : ab02;
assign dout   = sel_q ? do16 : do02;
assign we     = sel_q ? (!rwn16 & (vda16 | vpa16)) : we02;
assign cyc    = sel_q ? (vda16 | vpa16) : !(idle02 | wai02);
assign sync   = sel_q ? (vda16 & vpa16) : sync02;
assign vpb_n  = sel_q ? vpb16 : !vec02;
assign e_flag = sel_q ? e16 : 1'b1;
endmodule
