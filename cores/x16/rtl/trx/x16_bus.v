// x16_bus: CPU bus <-> memory request port + I/O strobes, on clk_m. See PLAN.md section 0 memory map.
// Every CPU cycle ends in ONE of four ways (ce to x16_cpu = ce_f | ce_r | ce_m | reset; the CPU core takes din in the ce clock):
//   ce_f  FAST, same clock as the NCO tick (1 clk_m): bank registers $0000/$0001, ZERO PAGE + STACK RAM $0002-$01FF (distributed RAM in this
//         module, 512 x 8, async read, exclusively here: the DDR2 copy of $0000-$01FF is unused), ROM writes (ignored), non-bus 816 cycles,
//         READ HITS in L0 (NL line buffers of 16 bytes, registers, tag = physical line address mem_addr[23:4], filled whole from x16_cache),
//         WRITES to cacheable memory when the write buffer is free (posted: byte captured here and sent to x16_cache in the background; an L0
//         line that holds the address is updated at once).
//   ce_m  READ MISS in L0: mem_req -> x16_cache, ce in the clock of mem_ack with din = mem_rdata (cache hit 3 clk_m), the line goes into L0.
//   ce_r  I/O: io_rd strobe in the tick clock, ce next clock (device rdata valid then); io_wr in the ce clock. Exactly one strobe per access
//         whatever the NCO rate (the tick is consumed by the strobe clock; the ce clock accepts no start).
// Ticks that cannot be used at once (a DDR2 miss, a device wait) are owed (`owe`, up to OWE_MAX) and made up afterwards by memory and internal cycles, so the average is the chosen
// clock (issues #9, #11: with one tick remembered the 8 MHz setting ran at about 7.5 MHz). An I/O access ($9Fxx) is never made up early: `lead` counts the CPU cycles done since the
// last I/O access started minus the ticks since then; an access that is the k-th cycle after the last one starts at the k-th tick after it at the earliest (one tick more when the
// last one started between two ticks). While ticks are owed, an access at least 4 cycles after the last one (STA abs after STA abs) may start one tick early: 9 clk_m instead of 12 at
// 8 MHz, the least that v0.3.7 had too. Consecutive-cycle accesses (INC $9Fxx) are never early. So VERA, YM2151 and the bit-banged I2C and IEC keep their spacing. Ticks beyond OWE_MAX are lost and counted in dev_cyc.
// L0 coherence: CPU writes update it; x16_cache `inval` (window write, i.e. the app) clears it; the SD mover never touches CPU-visible memory.
// Bank regs: $0000 RAM bank (8 bit, masked to the size chosen by ram_size (latched in reset: 0 = 64 banks/512K, 1 = 128/1M, 2,3 = 256/2M; banks above it wrap like a real X16)), $0001 ROM bank (5 bit); registers only, not RAM.
`timescale 1ns/1ps
module x16_bus #(
  parameter integer NL = 4,         // L0 line buffers (1..4)
  parameter integer L0_EN = 1,      // 0: L0 off (every cacheable read goes to x16_cache; measurement only)
  parameter integer ZP_EN = 1,      // 0: $0002-$01FF are ordinary cached DDR2 RAM (measurement only)
  parameter integer OWE_MAX = 63,   // 1..127: owed ticks kept (63 = 7.9 us at 8 MHz); 1 = only the pending tick, as up to v0.3.7
  parameter integer VPACE = 12      // with vpace_en: a CPU access to VERA ($9F20-$9F3F) waits until VPACE (<= 31) clk_m have passed since the previous one (12 = the spacing of a real
                                    // 8 MHz X16, STA abs = 4 x 125 ns). Board experiment, see PLAN.md "VERA access pacing".
) (
  input  wire        clk,
  input  wire        reset,
  input  wire        vpace_en,     // 1 = VERA pacing on (x16_regs OPT b0, clk_m domain, quasi-static); 0 = off: no change to any cycle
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
  output wire        via1_cs, via2_cs, vera_cs, ym_cs, jd_cs,
  input  wire [7:0]  via1_rdata, via2_rdata, vera_rdata, ym_rdata, jd_rdata,
  // memory request side (x16_cache `mem_*`)
  output reg         mem_req,
  output wire        mem_we,
  output wire [23:0] mem_addr,
  output wire [7:0]  mem_wdata,
  input  wire [7:0]  mem_rdata,
  input  wire [127:0] mem_line,    // the 16 byte line of the read being acknowledged (valid with mem_ack)
  input  wire        mem_ack,
  input  wire        inval,        // pulse: someone else wrote memory (window): drop all L0 lines
  // app window access to zero page + stack RAM (x16_win z_*): req level, ack in the same clock (combinational) the first clock the CPU does not write
  // zero page itself; the write takes the zpm write port then, the read data is the current byte (own read copy, never disturbs the CPU's read)
  input  wire        zw_req,
  input  wire        zw_we,
  input  wire [8:0]  zw_addr,
  input  wire [7:0]  zw_wdata,
  output wire [7:0]  zw_rdata,
  output wire        zw_ack,
  output reg  [31:0] dev_cyc
);
reg [7:0] ramb = 8'd0;
reg [4:0] romb = 5'd0;
reg [4:0] romb_sh = 5'd0;   // last value written to $0001 (what zp $01 reads back); romb itself is cleared by a vector pull (VPB)
reg [6:0] owe = 7'd0; wire pend = (owe != 7'd0);
reg signed [8:0] lead = 9'sd0;                       // CPU cycles since the start of the last I/O access minus NCO ticks since then, -128 .. 127
reg [1:0] ncyc = 2'd3;                                // CPU cycles taken since the last I/O access started, saturating at 3
reg ce_r = 1'b0, mem_isw = 1'b0;
reg [23:0] wb_addr = 24'd0; reg [7:0] wb_data = 8'd0;

wire a_reg = (addr[15:1] == 15'd0);
wire a_io  = (addr[15:8] == 8'h9F);
wire a_zp  = (ZP_EN != 0) & (addr[15:9] == 7'd0) & !a_reg;                 // $0002-$01FF
wire a_mem = !a_reg & !a_io;
wire is_romw = cyc & a_mem & we & addr[15] & addr[14];      // ROM writes: ignored, no memory cycle
wire is_zp  = cyc & a_zp;
wire is_cmem = cyc & a_mem & !a_zp & !is_romw;              // cacheable memory (through L0 / x16_cache)
wire is_io  = cyc & a_io;
wire tick = cpu_ce_nco | pend;

reg [1:0] rsz = 2'd0;
wire [7:0] RMASK = rsz == 2'd0 ? 8'h3F : rsz == 2'd1 ? 8'h7F : 8'hFF;
wire [7:0] rb = ramb & RMASK;
wire [23:0] bram_addr = 24'h100000 + {3'd0, rb, 13'd0} + {11'd0, addr[12:0]};
wire [23:0] ma = (addr[15:14] == 2'b11) ? {5'd0, vpb_n ? romb : 5'd0, addr[13:0]} :     // ROM 0x000000 + romb*16K
                 (addr[15:13] == 3'b101) ? bram_addr :                    // banked RAM 0x100000 + ramb*8K
                 {8'h08, addr};                                           // low RAM 0x080000
assign mem_we = mem_isw | we;                       // a read request is only made with we = 0
assign mem_wdata = mem_isw ? wb_data : dout;
assign mem_addr = mem_isw ? wb_addr : ma;

// ---- zero page + stack RAM (distributed RAM, async read)
(* ram_style = "distributed" *) reg [7:0] zpm [0:511];
integer zi;
initial for (zi = 0; zi < 512; zi = zi + 1) zpm[zi] = 8'd0;
wire [7:0] zp_q = zpm[addr[8:0]];
(* ram_style = "distributed" *) reg [7:0] zpm2 [0:511];     // second read copy for the app window (same writes)
initial for (zi = 0; zi < 512; zi = zi + 1) zpm2[zi] = 8'd0;
wire cpu_zw;                                              // the CPU writes zero page in this clock (assigned below, after ce_f)
assign zw_ack = zw_req & (ZP_EN == 0 || !cpu_zw);          // ZP_EN = 0 (measurement only): acked and ignored
assign zw_rdata = zpm2[zw_addr];
wire app_zw = zw_ack & zw_we & (ZP_EN != 0);

// ---- L0 line buffers
reg [NL-1:0]     l0v = {NL{1'b0}};
reg [NL*20-1:0]  l0t = {(NL*20){1'b0}};
reg [NL*128-1:0] l0d = {(NL*128){1'b0}};
reg [1:0]        l0rr = 2'd0;
wire [19:0] key = ma[23:4];
wire [NL-1:0] l0h;
wire [NL*8-1:0] l0b;
genvar gi;
generate for (gi = 0; gi < NL; gi = gi + 1) begin : g_l0
  assign l0h[gi] = l0v[gi] & (l0t[gi*20 +: 20] == key);
  assign l0b[gi*8 +: 8] = l0d[gi*128 + 8 * addr[3:0] +: 8] & {8{l0h[gi]}};
end endgenerate
reg [7:0] l0_byte;
integer bi;
always @(*) begin l0_byte = 8'd0; for (bi = 0; bi < NL; bi = bi + 1) l0_byte = l0_byte | l0b[bi*8 +: 8]; end
wire l0_hit = (L0_EN != 0) & (|l0h);

// ---- cycle control
wire rd_flight = mem_req & !mem_isw;
wire nop_fast  = !cyc | is_romw | a_reg;
wire rd_fast   = is_cmem & !we & l0_hit & mem_ready;
wire wr_fast   = is_cmem & we & !mem_req & mem_ready;
wire fast_ok   = nop_fast | is_zp | rd_fast | wr_fast;
wire ce_f      = tick & !ce_r & !rd_flight & fast_ok;
assign cpu_zw  = ce_f & we & is_zp;
wire ce_m      = rd_flight & mem_ack;
reg [4:0] vcnt = 5'd0;                               // VPACE only: clk_m left until the next VERA access may start
wire vwait     = vpace_en & (addr[7:5] == 3'b001) & (vcnt != 5'd0);
wire io_soon   = (ncyc == 2'd3) & pend & (lead == 9'sd0);    // one tick early, only to make up owed ticks
wire io_due    = lead[8] | (cpu_ce_nco & (lead == 9'sd0)) | io_soon | (cpu_ce_nco & (ncyc == 2'd3) & pend & (lead == 9'sd1));   // the tick of this access has come (lead < 0: the CPU is behind the clock since the last I/O access)
wire io_start  = tick & !ce_r & is_io & io_due & !vwait;
wire mem_start = tick & !ce_r & !mem_req & is_cmem & !we & !l0_hit & mem_ready;
wire wr_start  = ce_f & is_cmem & we;
wire taken     = ce_f | io_start | mem_start;
wire ce_any    = ce_f | ce_r | ce_m;
assign ce = ce_any | reset;                          // the CPU needs enables during reset to take it
assign io_rd = io_start & !we;
assign io_wr = ce_r & we & is_io;
assign io_addr = addr[4:0];
assign io_wdata = dout;
assign via1_cs = is_io & (addr[7:4] == 4'h0);
assign via2_cs = is_io & (addr[7:4] == 4'h1);
assign vera_cs = is_io & (addr[7:5] == 3'b001);
assign ym_cs   = is_io & (addr[7:1] == 7'b0100000);
assign jd_cs   = is_io & (addr[7:2] == 6'b010111);        // $9F5C-$9F5F: the JiffyDOS byte engine (x16_jiffy)

assign din = a_reg ? (addr[0] ? {3'b000, romb_sh} : ramb) :
             a_io  ? (via1_cs ? via1_rdata : via2_cs ? via2_rdata : vera_cs ? vera_rdata : ym_cs ? ym_rdata : jd_cs ? jd_rdata : 8'h9F) :
             a_zp  ? zp_q :
             l0_hit ? l0_byte : mem_rdata;

integer wi;
always @(posedge clk) begin
  if (cpu_zw) begin zpm[addr[8:0]] <= dout; zpm2[addr[8:0]] <= dout; end
  else if (app_zw) begin zpm[zw_addr] <= zw_wdata; zpm2[zw_addr] <= zw_wdata; end
  if (reset) begin
    rsz <= ram_size; ramb <= 8'd0; romb <= 5'd0; romb_sh <= 5'd0; owe <= 7'd0; lead <= -9'sd1; ncyc <= 2'd3; ce_r <= 1'b0; mem_req <= 1'b0; mem_isw <= 1'b0; dev_cyc <= 32'd0; vcnt <= 5'd0;
    l0v <= {NL{1'b0}}; l0rr <= 2'd0;
  end else begin
    if (cpu_ce_nco & !taken & (owe == OWE_MAX[6:0])) dev_cyc <= dev_cyc + 1'b1;
    ce_r <= io_start;
    if (vpace_en | (vcnt != 5'd0)) vcnt <= (vpace_en & io_start & (addr[7:5] == 3'b001)) ? VPACE[4:0] : (vcnt != 5'd0) ? vcnt - 5'd1 : vcnt;
    if (cpu_ce_nco & !taken) begin if (owe != OWE_MAX[6:0]) owe <= owe + 7'd1; end
    else if (!cpu_ce_nco & taken) owe <= owe - 7'd1;
    if (io_start) ncyc <= 2'd0; else if (taken & (ncyc != 2'd3)) ncyc <= ncyc + 2'd1;
    if (io_start) lead <= cpu_ce_nco ? 9'sd0 : 9'sd1;
    else if (cpu_ce_nco & !taken) begin if (lead != -9'sd128) lead <= lead - 9'sd1; end
    else if (!cpu_ce_nco & taken) begin if (lead != 9'sd127) lead <= lead + 9'sd1; end
    if (mem_start) begin mem_req <= 1'b1; mem_isw <= 1'b0; end
    if (wr_start)  begin mem_req <= 1'b1; mem_isw <= 1'b1; wb_addr <= ma; wb_data <= dout; end
    if (mem_req & mem_ack) mem_req <= 1'b0;
    if (inval) l0v <= {NL{1'b0}};
    // L0: write through a hit line; fill with the line of a finished read
    if (wr_start) for (wi = 0; wi < NL; wi = wi + 1) if (l0h[wi]) l0d[wi*128 + 8 * addr[3:0] +: 8] <= dout;
    if (ce_m) begin
      l0v[l0rr] <= 1'b1; l0t[l0rr*20 +: 20] <= key; l0d[l0rr*128 +: 128] <= mem_line; l0rr <= (l0rr == NL - 1) ? 2'd0 : l0rr + 2'd1;
    end
    if (ce_any & cyc & !vpb_n) romb <= 5'd0;   // X16 glue: a vector pull leaves the hardware ROM bank at 0 (old value stays readable at $01)
    if (ce_any & we & cyc & a_reg) begin
      if (addr[0]) begin romb <= dout[4:0]; romb_sh <= dout[4:0]; end else ramb <= dout;
    end
  end
end
endmodule
