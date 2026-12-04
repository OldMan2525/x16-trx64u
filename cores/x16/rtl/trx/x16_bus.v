// x16_bus: CPU bus <-> memory request port + I/O strobes, on clk_m. See PLAN.md section 0 memory map.
// ce (to x16_cpu) is cpu_ce_nco, delayed until the cycle's data is ready. addr/we/dout of the CPU are stable between ce pulses,
// so a memory cycle starts at the NCO tick: mem_req (level) -> mem_ack (1 clk, mem_rdata valid with it) -> ce one clock later with
// din = latched data. IO reads: io_rd strobe in the tick clock, ce next clock (device rdata must be valid and stable then).
// IO writes: io_wr strobe in the ce clock. Slipped NCO ticks (arriving while a cycle is pending) are counted in dev_cyc.
// Bank regs: $0000 RAM bank (8 bit, masked to the size chosen by ram_size (latched in reset: 0 = 64 banks/512K, 1 = 128/1M, 2,3 = 256/2M; banks above it wrap like a real X16)), $0001 ROM bank (5 bit); registers only, not RAM.
`timescale 1ns/1ps
module x16_bus (
  input  wire        clk,
  input  wire        reset,
  input  wire [1:0]  ram_size,     // CTRL b6:5, clk_m domain (quasi-static); sampled while reset is high
  input  wire        cpu_ce_nco,
  input  wire        mem_ready,    // 1 = memory/cache usable (hold 0 until init done after reset)
  output wire        ce,           // to x16_cpu
  input  wire [15:0] addr,
  input  wire [7:0]  dout,
  output wire [7:0]  din,
  input  wire        we,
  input  wire        cyc,
  input  wire        vpb_n,        // 0 = vector pull: the X16 glue forces ROM bank 0 (ROM banks > 0 have $AA in their vector bytes)
  // I/O
  output wire [4:0]  io_addr,
  output wire [7:0]  io_wdata,
  output wire        io_wr,
  output wire        io_rd,
  output wire        via1_cs, via2_cs, vera_cs, ym_cs,
  input  wire [7:0]  via1_rdata, via2_rdata, vera_rdata, ym_rdata,
  // memory request side
  output reg         mem_req,
  output wire        mem_we,
  output wire [23:0] mem_addr,
  output wire [7:0]  mem_wdata,
  input  wire [7:0]  mem_rdata,
  input  wire        mem_ack,
  output reg  [31:0] dev_cyc
);
reg [7:0] ramb = 8'd0;
reg [4:0] romb = 5'd0;
reg [4:0] romb_sh = 5'd0;   // last value written to $0001 (what zp $01 reads back); romb itself is cleared by a vector pull (VPB)
reg pend = 1'b0, go = 1'b0, ce_r = 1'b0;
reg [7:0] rd_q = 8'h9F;

wire a_reg = (addr[15:1] == 15'd0);
wire a_io  = (addr[15:8] == 8'h9F);
wire a_mem = !a_reg & !a_io;
wire is_mem = cyc & a_mem & !(we & addr[15] & addr[14]);   // ROM writes: ignored, no memory cycle
wire is_io  = cyc & a_io;
wire tick = cpu_ce_nco | pend;
wire idle = !mem_req & !go & !ce_r;
wire ce_n = !ce_r & (go | (tick & !mem_req & !is_mem));   // ce is registered (no comb loop through the CPU)
assign ce = ce_r | reset;                                    // the CPU needs enables during reset to take it
wire mem_start = tick & idle & is_mem & mem_ready;
assign io_rd = ce_n & !go & is_io & !we;                   // strobe in the clock before ce: device answers within 1 clock
assign io_wr = ce_r & we & is_io;
assign io_addr = addr[4:0];
assign io_wdata = dout;
assign via1_cs = is_io & (addr[7:4] == 4'h0);
assign via2_cs = is_io & (addr[7:4] == 4'h1);
assign vera_cs = is_io & (addr[7:5] == 3'b001);
assign ym_cs   = is_io & (addr[7:1] == 7'b0100000);

reg [1:0] rsz = 2'd0;
wire [7:0] RMASK = rsz == 2'd0 ? 8'h3F : rsz == 2'd1 ? 8'h7F : 8'hFF;
wire [7:0] rb = ramb & RMASK;
assign mem_we = we;
assign mem_wdata = dout;
wire [23:0] bram_addr = 24'h100000 + {3'd0, rb, 13'd0} + {11'd0, addr[12:0]};
assign mem_addr = (addr[15:14] == 2'b11) ? {5'd0, vpb_n ? romb : 5'd0, addr[13:0]} :     // ROM 0x000000 + romb*16K
                  (addr[15:13] == 3'b101) ? bram_addr :                    // banked RAM 0x100000 + ramb*8K
                  {8'h08, addr};                                           // low RAM 0x080000

assign din = a_reg ? (addr[0] ? {3'b000, romb_sh} : ramb) :
             a_io  ? (via1_cs ? via1_rdata : via2_cs ? via2_rdata : vera_cs ? vera_rdata : ym_cs ? ym_rdata : 8'h9F) :
             rd_q;

always @(posedge clk) begin
  if (reset) begin
    rsz <= ram_size; ramb <= 8'd0; romb <= 5'd0; romb_sh <= 5'd0; pend <= 1'b0; go <= 1'b0; ce_r <= 1'b0; mem_req <= 1'b0; dev_cyc <= 32'd0;
  end else begin
    if (cpu_ce_nco & (pend | ce_r)) dev_cyc <= dev_cyc + 1'b1;
    ce_r <= ce_n;
    pend <= tick & !ce_n & !ce_r;
    if (ce_n) go <= 1'b0;
    if (mem_start) mem_req <= 1'b1;
    if (mem_req & mem_ack) begin mem_req <= 1'b0; go <= 1'b1; rd_q <= mem_rdata; end
    if (ce_r & cyc & !vpb_n) romb <= 5'd0;   // X16 glue: a vector pull leaves the hardware ROM bank at 0 (old value stays readable at $01)
    if (ce_r & we & cyc & a_reg) begin
      if (addr[0]) begin romb <= dout[4:0]; romb_sh <= dout[4:0]; end else ramb <= dout;
    end
  end
end
endmodule
