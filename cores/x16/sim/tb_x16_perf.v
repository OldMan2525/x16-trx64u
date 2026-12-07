// tb_x16_perf: EFFECTIVE CPU MHz = completed CPU cycles (x16_bus ce while not in reset) per simulated second, on a BASIC-like loop run from the ROM region
// (zero page / stack / JSR-RTS / indirect-indexed + abs-indexed reads over 16 KB of low RAM / low RAM writes / VERA DATA0 write+read), through the real
// x16_clk + x16_cpu + x16_bus + x16_cache + x16_ddrx + DDR2 model. +cpu_sel=N. Prints one table line per speed code (0 = 8, 1 = 10, 2 = 20 MHz).
`timescale 1ns/1ps
module tb_x16_perf;
parameter NLP = 4, L0P = 1, ZPP = 1, VPP = 0;
reg clk = 0, ui = 0; always #20 clk = ~clk; always #6.667 ui = ~ui;
reg reset = 1, cpu_sel = 0; reg [1:0] speed = 0;
integer k;
initial if ($value$plusargs("cpu_sel=%d", k)) cpu_sel = k;
wire cpu_ce_nco, ym_ce, ce, vpb_n, we, cyc, sync, e_flag;
wire [15:0] addr; wire [7:0] dout, din;
x16_clk clkgen (.clk(clk), .reset(reset), .speed(speed), .hold(1'b0), .cpu_ce(cpu_ce_nco), .ym_ce(ym_ce));
x16_cpu cpu (.clk(clk), .ce(ce), .reset(reset), .cpu_sel(cpu_sel), .irq_n(1'b1), .nmi_n(1'b1), .addr(addr), .dout(dout), .din(din), .we(we),
  .cyc(cyc), .sync(sync), .e_flag(e_flag), .vpb_n(vpb_n));
wire [4:0] io_addr; wire [7:0] io_wdata; wire io_wr, io_rd, via1_cs, via2_cs, vera_cs, ym_cs;
reg [7:0] d0 = 0; integer nd0r = 0, nd0w = 0;
wire [127:0] mem_line; wire inval; wire mem_req, mem_we, mem_ack; wire [23:0] mem_addr; wire [7:0] mem_wdata, mem_rdata; wire [31:0] dev_cyc;
x16_bus #(.NL(NLP), .L0_EN(L0P), .ZP_EN(ZPP)) bus (.clk(clk), .reset(reset), .vpace_en(VPP != 0), .ram_size(2'd0), .cpu_ce_nco(cpu_ce_nco), .mem_ready(1'b1), .ce(ce), .addr(addr), .dout(dout), .din(din),
  .we(we), .cyc(cyc), .vpb_n(vpb_n), .io_addr(io_addr), .io_wdata(io_wdata), .io_wr(io_wr), .io_rd(io_rd),
  .via1_cs(via1_cs), .via2_cs(via2_cs), .vera_cs(vera_cs), .ym_cs(ym_cs),
  .via1_rdata(8'h00), .via2_rdata(8'h00), .vera_rdata(d0), .ym_rdata(8'h00),
  .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_rdata(mem_rdata), .mem_line(mem_line), .mem_ack(mem_ack), .inval(inval), .zw_req(1'b0), .zw_we(1'b0), .zw_addr(9'd0), .zw_wdata(8'd0), .zw_rdata(), .zw_ack(), .dev_cyc(dev_cyc));
always @(posedge clk) begin
  if (io_rd & vera_cs & io_addr == 5'h03) begin d0 <= d0 + 1; nd0r = nd0r + 1; end
  if (io_wr & vera_cs & io_addr == 5'h03) nd0w = nd0w + 1;
end
wire s_req_tgl, s_done_tgl, sw_req_tgl, sw_done_tgl; wire [19:0] s_req_line; wire [127:0] fill; wire [23:0] sw_req_addr; wire [7:0] sw_req_data; wire [31:0] n_hit, n_miss;
x16_cache cache (.clk(clk), .rst(reset), .flush(1'b0), .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_rdata(mem_rdata), .mem_line(mem_line), .inval(inval), .mem_ack(mem_ack),
  .w_req(1'b0), .w_we(1'b0), .w_addr(24'd0), .w_wdata(8'd0), .w_rdata(), .w_ack(),
  .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl), .fill(fill),
  .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data), .sw_done_tgl(sw_done_tgl), .n_hit(n_hit), .n_miss(n_miss));
wire owns, e_en, e_rdy, e_wren, e_rdv; wire [2:0] e_cmd; wire [26:0] e_addr; wire [127:0] e_wd, e_rd; wire [15:0] e_mask;
x16_ddrx ddrx (.ui_clk(ui), .ui_rst(1'b0), .sd_req_tgl(1'b0), .sd_req_line(20'd0), .sd_req_we(1'b0), .sd_req_data(128'd0), .sd_done_tgl(), .sd_rdata(),
  .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl), .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data),
  .sw_done_tgl(sw_done_tgl), .fill(fill), .owns(owns), .en(e_en), .cmd(e_cmd), .addr(e_addr), .wdata(e_wd), .wmask(e_mask), .wren(e_wren), .rdy(e_rdy), .rd_valid(e_rdv), .rd_data(e_rd));
snes_ddr2c #(.BASE(32'h01000000)) ddr (.ui_clk(ui), .c_addr(e_addr), .c_cmd(e_cmd), .c_en(e_en), .c_rdy(e_rdy), .c_wdf_data(e_wd),
  .c_wdf_mask(e_mask), .c_wdf_wren(e_wren), .c_rd_data(e_rd), .c_rd_valid(e_rdv));

// ---- program (ROM bank 0 at $C000; $C000.. main loop, $C400 subroutine)
integer pc;
task poke(input [23:0] a, input [7:0] b); ddr.mem[a >> 4][8 * a[3:0] +: 8] = b; endtask
task e(input [7:0] b); begin poke(pc, b); pc = pc + 1; end endtask
task e3(input [7:0] o, input [15:0] a); begin e(o); e(a[7:0]); e(a[15:8]); end endtask
task e2(input [7:0] o, input [7:0] v); begin e(o); e(v); end endtask
integer i, l_br;
task build; begin
  for (i = 0; i < 4096; i = i + 1) ddr.mem[(24'h080000 >> 4) + i] = 128'd0;
  for (i = 0; i < 1024; i = i + 1) ddr.mem[i] = {16{8'hEA}};
  poke(16'h3FFC, 8'h00); poke(16'h3FFD, 8'hC0);
  for (i = 0; i < 16384 + 1024; i = i + 1) poke(24'h080000 + 16'h0400 + i, (i * 37) ^ (i >> 5));
  pc = 16'h0000;
  e2(8'hA2, 8'hFF); e(8'h9A); e2(8'hA2, 8'h00);   // LDX #$FF; TXS; LDX #0
  e2(8'hA9, 8'h04); e2(8'h85, 8'h41); e2(8'h64, 8'h40);           // $41 = 4, $40 = 0 (STZ)
  // loop:
  e2(8'hE6, 8'h20);                  // INC $20
  e2(8'hA5, 8'h20); e(8'h18); e2(8'h65, 8'h21); e2(8'h85, 8'h21);  // LDA $20; CLC; ADC $21; STA $21
  e(8'h48);                          // PHA
  e3(8'h20, 16'hC400);               // JSR sub
  e(8'h68);                          // PLA
  e2(8'hA0, 8'h00); e2(8'hB1, 8'h40); e2(8'h85, 8'h23);           // LDY #0; LDA ($40),Y; STA $23
  e2(8'hA5, 8'h40); e(8'h18); e2(8'h69, 8'h25); e2(8'h85, 8'h40); // LDA $40; CLC; ADC #37; STA $40
  e2(8'h90, 8'h02); e2(8'hE6, 8'h41);                              // BCC +2; INC $41
  e2(8'hA5, 8'h41); e2(8'hC9, 8'h44); e2(8'h90, 8'h04); e2(8'hA9, 8'h04); e2(8'h85, 8'h41); // wrap $41 at $44
  e3(8'hBD, 16'h0400);               // LDA $0400,X
  e(8'hE8);                          // INX
  e3(8'h9D, 16'h0300);               // STA $0300,X
  e3(8'hBD, 16'h1400);               // LDA $1400,X (second 8 KB window)
  e3(8'hBD, 16'h1A00);               // LDA $1A00,X
  e(8'h8A); e2(8'h29, 8'h0F);        // TXA; AND #$0F
  e2(8'hD0, 8'h06);                  // BNE skip (+6)
  e3(8'h8D, 16'h9F23); e3(8'hAD, 16'h9F23);                       // STA $9F23; LDA $9F23 (VERA DATA0)
  e3(8'h4C, 16'hC00D);               // JMP loop ($C000 + 13)
  // sub at $C400: LDA $22; EOR #$55; STA $22; JSR sub2; RTS
  pc = 16'h0400;
  e2(8'hA5, 8'h22); e2(8'h49, 8'h55); e2(8'h85, 8'h22); e3(8'h20, 16'hC440); e(8'h60);
  pc = 16'h0440; e2(8'hE6, 8'h30); e2(8'hA6, 8'h30); e(8'h60);   // sub2: INC $30; LDX $30; RTS  (X changes: fine, spreads the walk)
end endtask

integer c0, c1, t0, t1, h0, m0; real mhz; integer n_ce = 0;
always @(posedge clk) if (ce & !reset) n_ce = n_ce + 1;
task measure(input [1:0] sp, input [8*8-1:0] name);
begin
  speed = sp; reset = 1; repeat (10) @(posedge clk); reset = 0;
  repeat (25000) @(posedge clk);                  // warm up 1 ms
  c0 = n_ce; t0 = $time; h0 = n_hit; m0 = n_miss; nd0r = 0; nd0w = 0;
  repeat (125000) @(posedge clk);                 // 5 ms
  c1 = n_ce; t1 = $time;
  mhz = (c1 - c0) * 1000.0 / (t1 - t0);
  $display("PERF %0s: effective %0.2f MHz  (cycles %0d in %0d us; cache hits %0d misses %0d; dev_cyc(slipped) %0d; DATA0 rd %0d wr %0d)",
    name, mhz, c1 - c0, (t1 - t0) / 1000, n_hit - h0, n_miss - m0, dev_cyc, nd0r, nd0w);
end endtask
initial begin
  #1; build;
  repeat (4) @(posedge clk);
  measure(2'd0, " 8 MHz"); measure(2'd1, "10 MHz"); measure(2'd2, "20 MHz");
  $finish;
end
endmodule
