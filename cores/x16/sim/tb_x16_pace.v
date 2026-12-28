// tb_x16_pace (issues #9, #11): the CPU keeps the chosen clock in spite of DDR2 misses, and an I/O access is never closer to the one before it than the CPU cycles between them take on
// a machine that never waits. Real CPU + x16_clk + x16_bus + x16_cache + x16_ddrx + DDR2 model; a seeded random program in ROM (VERA writes / reads / RMW, YM2151 pairs, zero page,
// reads over 32 KB of RAM = cache misses, RAM writes, implied opcodes). For every pair of I/O starts: gap in clk_m >= cycles between * the NCO period - 1 clock of NCO rounding, one cycle less from 4 cycles on.
// +cpu_sel=N +speed=N (0 = 8, 1 = 10 MHz) +seed=N. The program is a worst case (a miss every 2 to 3 us between I/O accesses); the effective clock must
// reach 95 % at 8 MHz and 88 % at 10 MHz (v0.3.7: 78 %); ordinary code is run_perf.sh (100 %).
`timescale 1ns/1ps
module tb_x16_pace;
parameter OWE = 63, CHECK = 1;
reg clk = 0, ui = 0; always #20 clk = ~clk; always #6.667 ui = ~ui;
reg reset = 1, cpu_sel = 0; reg [1:0] speed = 0; integer k, seed = 1, rs;
initial begin
  if ($value$plusargs("cpu_sel=%d", k)) cpu_sel = k;
  if ($value$plusargs("speed=%d", k)) speed = k;
  if ($value$plusargs("seed=%d", k)) seed = k;
end
wire nco, ym_ce, ce, vpb_n, we, cyc, sync, ef; wire [15:0] addr; wire [7:0] dout, din;
x16_clk clkgen (.clk(clk), .reset(reset), .speed(speed), .hold(1'b0), .cpu_ce(nco), .ym_ce(ym_ce));
x16_cpu cpu (.clk(clk), .ce(ce), .reset(reset), .cpu_sel(cpu_sel), .irq_n(1'b1), .nmi_n(1'b1), .addr(addr), .dout(dout), .din(din), .we(we), .cyc(cyc), .sync(sync), .e_flag(ef), .vpb_n(vpb_n));
wire io_wr, io_rd, mem_req, mem_we, mem_ack, inval; wire [23:0] mem_addr; wire [7:0] mem_wdata, mem_rdata; wire [127:0] mem_line; wire [31:0] dev_cyc;
x16_bus #(.OWE_MAX(OWE)) bus (.clk(clk), .reset(reset), .vpace_en(1'b0), .ram_size(2'd0), .cpu_ce_nco(nco), .mem_ready(1'b1), .ce(ce), .addr(addr), .dout(dout), .din(din), .we(we), .cyc(cyc),
  .vpb_n(vpb_n), .io_addr(), .io_wdata(), .io_wr(io_wr), .io_rd(io_rd), .via1_cs(), .via2_cs(), .vera_cs(), .ym_cs(), .jd_cs(), .via1_rdata(8'h00), .via2_rdata(8'h00), .vera_rdata(8'h55),
  .ym_rdata(8'h00), .jd_rdata(8'h00), .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_rdata(mem_rdata), .mem_line(mem_line), .mem_ack(mem_ack), .inval(inval),
  .zw_req(1'b0), .zw_we(1'b0), .zw_addr(9'd0), .zw_wdata(8'd0), .zw_rdata(), .zw_ack(), .dev_cyc(dev_cyc));
wire srt, sdt, swrt, swdt; wire [19:0] srl; wire [127:0] fill; wire [23:0] swa; wire [7:0] swd; wire [31:0] nh, nm;
x16_cache cache (.clk(clk), .rst(reset), .flush(1'b0), .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_rdata(mem_rdata), .mem_line(mem_line), .inval(inval),
  .mem_ack(mem_ack), .w_req(1'b0), .w_we(1'b0), .w_addr(24'd0), .w_wdata(8'd0), .w_rdata(), .w_ack(), .s_req_tgl(srt), .s_req_line(srl), .s_done_tgl(sdt), .fill(fill),
  .sw_req_tgl(swrt), .sw_req_addr(swa), .sw_req_data(swd), .sw_done_tgl(swdt), .n_hit(nh), .n_miss(nm));
wire owns, en, rdy, wren, rdv; wire [2:0] cmd; wire [26:0] ea; wire [127:0] wd, rd; wire [15:0] mask;
x16_ddrx ddrx (.ui_clk(ui), .ui_rst(1'b0), .sd_req_tgl(1'b0), .sd_req_line(20'd0), .sd_req_we(1'b0), .sd_req_data(128'd0), .sd_done_tgl(), .sd_rdata(), .s_req_tgl(srt), .s_req_line(srl),
  .s_done_tgl(sdt), .sw_req_tgl(swrt), .sw_req_addr(swa), .sw_req_data(swd), .sw_done_tgl(swdt), .fill(fill), .owns(owns), .en(en), .cmd(cmd), .addr(ea), .wdata(wd), .wmask(mask), .wren(wren),
  .rdy(rdy), .rd_valid(rdv), .rd_data(rd));
snes_ddr2c #(.BASE(32'h01000000)) ddr (.ui_clk(ui), .c_addr(ea), .c_cmd(cmd), .c_en(en), .c_rdy(rdy), .c_wdf_data(wd), .c_wdf_mask(mask), .c_wdf_wren(wren), .c_rd_data(rd), .c_rd_valid(rdv));
integer pc, i, n;
task poke(input [23:0] a, input [7:0] b); ddr.mem[a >> 4][8 * a[3:0] +: 8] = b; endtask
task e(input [7:0] b); begin poke(pc, b); pc = pc + 1; end endtask
task e2(input [7:0] o, input [7:0] v); begin e(o); e(v); end endtask
task e3(input [7:0] o, input [15:0] a); begin e(o); e(a[7:0]); e(a[15:8]); end endtask
function integer rnd(input integer m); integer t; begin t = $random(rs); if (t < 0) t = -t; rnd = t % m; end endfunction
reg [31:0] io_n = 0;
initial begin
  #1; rs = seed;
  for (i = 0; i < 2048; i = i + 1) ddr.mem[i] = {16{8'hEA}};
  for (i = 0; i < 4096; i = i + 1) ddr.mem[(24'h080000 >> 4) + i] = 128'd0;
  poke(16'h3FFC, 8'h00); poke(16'h3FFD, 8'hC0); pc = 0; e2(8'hA2, 8'hFF); e(8'h9A); e2(8'hA2, 8'h10); e2(8'hA9, 8'h33);
  while (pc < 16'h2F00) case (rnd(12))
    0, 1: for (i = 1 + rnd(8); i > 0; i = i - 1) e3(8'h8D, 16'h9F23);
    2: e3(8'hAD, 16'h9F23);
    3: e3(8'hEE, 16'h9F20);
    4: begin e3(8'h8D, 16'h9F40); for (i = 0; i < 9; i = i + 1) e(8'hEA); e3(8'h8D, 16'h9F41); end
    5: begin e2(8'hA5, 8'h20); e2(8'h85, 8'h21); end
    6, 7, 8: e3(8'hAD, 16'h1000 + rnd(32768));
    9: e3(8'h8D, 16'h1000 + rnd(32768));
    10: for (i = rnd(20); i > 0; i = i - 1) e(8'hE8);
    11: e3(8'h9C, 16'h9F24);
  endcase
  e3(8'h4C, 16'hC007);
end
real per, gap, need; integer t = 0, cycs = 0, tl = -1, cl = 0, bad = 0, nio = 0, meas = 0, c0; real mhz, nom; integer ming [1:8]; initial for (i = 1; i <= 8; i = i + 1) ming[i] = 9999;
always @(posedge clk) if (!reset) begin
  t = t + 1;
  if (bus.io_start) begin
    per = speed == 0 ? 3.125 : speed == 1 ? 2.5 : 1.25;
    if (tl >= 0) begin
      k = cycs - cl; gap = t - tl; need = (k >= 4 ? k - 1 : k) * per - 1.0; nio = nio + 1;       // k: cycles between the two accesses' starts
      if (k >= 1 && k <= 8 && t - tl < ming[k]) ming[k] = t - tl;
      if (gap < need) begin bad = bad + 1; if (bad < 6 && CHECK) $display("  I/O too close: %0d CPU cycles in %0d clk (t=%0d)", k, t - tl, t); end
    end
    tl = t; cl = cycs;
  end
  if (ce) cycs = cycs + 1;
end
initial begin
  repeat (600) @(posedge clk); reset = 0; repeat (2000) @(posedge clk); c0 = cycs;
  repeat (500000) @(posedge clk);
  mhz = (cycs - c0) / 20000.0; nom = speed == 0 ? 8.0 : speed == 1 ? 10.0 : 20.0;
  $display("cpu=%0d speed=%0d seed=%0d: %0.3f MHz of %0.1f, %0d misses, lost ticks %0d, %0d I/O pairs, too close %0d; least clk for 1..8 cycles: %0d %0d %0d %0d %0d %0d %0d %0d",
    cpu_sel, speed, seed, mhz, nom, nm, dev_cyc, nio, bad, ming[1], ming[2], ming[3], ming[4], ming[5], ming[6], ming[7], ming[8]);
  if (bad == 0 && (speed[1] || mhz > nom * (speed[0] ? 0.88 : 0.95)) && mhz < nom * 1.002 && nio > 1000) $display("pace PASS"); else $display("pace FAIL");
  $finish;
end
endmodule
