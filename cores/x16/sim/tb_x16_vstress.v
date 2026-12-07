// tb_x16_vstress: VERA access stress with the REAL CPU (65C02 / 65C816) + x16_clk + x16_bus + x16_cache + DDR2 model + vera_x16.
// A seeded random program in the style of mandelbr8's X16 code (STA/STY DATA0 pairs, re-addressing with ADDR_L/M/H then DATA0 at once,
// LDA DATA0 reads, RMW on DATA0, ADDR readbacks, DCSEL/ADDRSEL switches, both ADDR0 and ADDR1) runs from ROM at the chosen speed.
// An IDEAL VERA model in the bench (instant increment/fetch, driven by the io_rd/io_wr strobes the CPU generates) checks every
// DATA0/DATA1/ADDR/CTRL read (value returned to the CPU) and, at the end, all 128 KB of VRAM.
// Real hardware semantics: the model is exact when accesses are >= ~3 CPU cycles (375 ns at 8 MHz) apart; speed 0 must pass.
// plusargs: +rmw=1 (INC/ASL/DEC on DATA0: consecutive-cycle RMW, not valid on a real X16)  +cpu_sel=N  +speed=N (0 = 8, 1 = 10, 2 = fast)  +seed=N  +n=blocks  +verbose=1
`timescale 1ns/1ps
module tb_x16_vstress;
parameter VPACE_P = 0;     // 1 = x16_bus vpace_en (run_vstress.sh: PARAMS='-Ptb_x16_vstress.VPACE_P=1'); pacing of 12 clk
reg clk = 0, ui = 0; always #20 clk = ~clk; always #6.667 ui = ~ui;
reg reset = 1, cpu_sel = 0; reg [1:0] speed = 0;
integer k, seed = 1, nblk = 300, verbose = 0, rmw = 0, inram = 0, memops = 1, irqs = 1, vid = 1;
initial begin
  if ($value$plusargs("cpu_sel=%d", k)) cpu_sel = k;
  if ($value$plusargs("speed=%d", k)) speed = k;
  if ($value$plusargs("seed=%d", k)) seed = k;
  if ($value$plusargs("n=%d", k)) nblk = k;
  if ($value$plusargs("verbose=%d", k)) verbose = k;
  if ($value$plusargs("rmw=%d", k)) rmw = k;
  if ($value$plusargs("ram=%d", k)) inram = k;       // 1: program runs from low RAM $0800 (ROM only holds a JMP), self-modifying blocks enabled
  if ($value$plusargs("irq=%d", k)) irqs = k;        // 1 (default): random IRQs, handler saves/restores the VERA address state like the KERNAL
  if ($value$plusargs("vid=%d", k)) vid = k;         // 1 (default): layers on, so the renderers compete for VRAM
  if ($value$plusargs("memops=%d", k)) memops = k;   // 0: VERA blocks only
end
wire irq_n_c; reg inj = 0; wire cpu_ce_nco, ym_ce, ce, vpb_n, we, cyc, sync, e_flag;
wire [15:0] addr; wire [7:0] dout, din;
x16_clk clkgen (.clk(clk), .reset(reset), .speed(speed), .hold(1'b0), .cpu_ce(cpu_ce_nco), .ym_ce(ym_ce));
x16_cpu cpu (.clk(clk), .ce(ce), .reset(reset), .cpu_sel(cpu_sel), .irq_n(irq_n_c), .nmi_n(1'b1), .addr(addr), .dout(dout), .din(din), .we(we),
  .cyc(cyc), .sync(sync), .e_flag(e_flag), .vpb_n(vpb_n));
wire [4:0] io_addr; wire [7:0] io_wdata, vera_rd; wire io_wr, io_rd, via1_cs, via2_cs, vera_cs, ym_cs;
wire [127:0] mem_line; wire inval; wire mem_req, mem_we, mem_ack; wire [23:0] mem_addr; wire [7:0] mem_wdata, mem_rdata; wire [31:0] dev_cyc;
x16_bus bus (.clk(clk), .reset(reset), .vpace_en(VPACE_P != 0), .ram_size(2'd0), .cpu_ce_nco(cpu_ce_nco), .mem_ready(1'b1), .ce(ce), .addr(addr), .dout(dout), .din(din),
  .we(we), .cyc(cyc), .vpb_n(vpb_n), .io_addr(io_addr), .io_wdata(io_wdata), .io_wr(io_wr), .io_rd(io_rd),
  .via1_cs(via1_cs), .via2_cs(via2_cs), .vera_cs(vera_cs), .ym_cs(ym_cs),
  .via1_rdata(8'h00), .via2_rdata(8'h00), .vera_rdata(vera_rd), .ym_rdata(8'h00),
  .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_rdata(mem_rdata), .mem_line(mem_line), .mem_ack(mem_ack), .inval(inval), .zw_req(1'b0), .zw_we(1'b0), .zw_addr(9'd0), .zw_wdata(8'd0), .zw_rdata(), .zw_ack(), .dev_cyc(dev_cyc));
assign irq_n_c = !inj & vera_irq_n_w;
wire vera_irq_n_w;
wire [3:0] vr, vg, vb; wire hsync, vsync, de, line_start, frame_start, sck, mosi, ssel; wire signed [15:0] al, ar; wire astrobe;
vera_x16 #(.PALETTE_INIT("../rtl/src/vera/palette_ram.mem")) vera (.clk(clk), .rst_in(reset), .addr(io_addr), .wdata(io_wdata), .wr(io_wr & vera_cs), .rd(io_rd & vera_cs),
  .rdata(vera_rd), .irq_n(vera_irq_n_w), .r(vr), .g(vg), .b(vb), .hsync(hsync), .vsync(vsync), .de(de), .line_start(line_start), .frame_start(frame_start),
  .audio_l(al), .audio_r(ar), .audio_strobe(astrobe), .spi_sck(sck), .spi_mosi(mosi), .spi_miso(1'b1), .spi_ssel_n_sd(ssel));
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

// ---- IRQ injector: a level line, raised at random intervals, dropped when the CPU writes VERA ISR ($9F27) like the KERNAL's handler does
integer irs = 99, inj_t = 0;
always @(posedge clk) if (reset) begin inj <= 0; inj_t <= 3000; end else begin
  if (irqs && !inj) begin if (inj_t == 0) begin inj <= 1; end else inj_t <= inj_t - 1; end
  if (vera_cs & io_wr & io_addr == 5'h07) begin inj <= 0; inj_t <= 600 + ($random(irs) & 1023); end
end
// ---- program generator (ROM bank 0 at $C000 = DDR2 offset 0)
integer pc, i, base;
reg [7:0] romm [0:16383]; reg [7:0] rm [0:65535]; reg [7:0] bm [0:524287]; reg [7:0] mramb = 0;   // RAM model for the CPU-view monitor (low RAM, banked RAM)
task poke(input [23:0] a, input [7:0] b); ddr.mem[a >> 4][8 * a[3:0] +: 8] = b; endtask
task pokec(input [15:0] a, input [7:0] b); begin if (inram) begin poke(24'h080000 + a, b); rm[a] = b; end else begin poke(a - 16'hC000, b); romm[a - 16'hC000] = b; end end endtask
task e(input [7:0] b); begin pokec(base + pc, b); pc = pc + 1; end endtask
task e3(input [7:0] o, input [15:0] a); begin e(o); e(a[7:0]); e(a[15:8]); end endtask
task e2(input [7:0] o, input [7:0] v); begin e(o); e(v); end endtask
integer rs;                                   // random state
function integer rnd(input integer m); integer t; begin t = $random(rs); if (t < 0) t = -t; rnd = t % m; end endfunction
localparam [15:0] AL = 16'h9F20, AM = 16'h9F21, AH = 16'h9F22, D0 = 16'h9F23, D1 = 16'h9F24, CT = 16'h9F25;
task nops; integer j; begin for (j = rnd(3); j > 0; j = j - 1) e(8'hEA); end endtask
reg g_sel = 0;                                 // the ADDRSEL the program has selected
task ctrl(input [5:0] dc, input s); begin e2(8'hA9, {1'b0, dc, s}); e3(8'h8D, CT); g_sel = s; end endtask
// set ADDR of port p: random base (port 0 below $10000, port 1 above), increment code 0..7 (+0..+64)
task setaddr(input p, input [1:0] mode);       // mode 0: L M H, 1: L only, 2: M only, 3: H only (re-address partially)
  reg [16:0] b; reg [3:0] inc;
  begin
    b = p ? 17'h11000 + rnd(17'h9000) : 17'h01000 + rnd(17'h9000);
    inc = rnd(4) == 0 ? rnd(8) : 4'd1;
    if (g_sel != p) ctrl(rnd(2), p);
    if (mode == 0 || mode == 1) begin e2(8'hA9, b[7:0]); e3(8'h8D, AL); end
    if (mode == 0 || mode == 2) begin e2(8'hA9, b[15:8] ^ (mode == 2 ? 8'h00 : 8'h00)); e3(8'h8D, AM); end
    if (mode == 0 || mode == 3) begin e2(8'hA9, {inc, 3'b000, b[16]}); e3(8'h8D, AH); end
  end endtask
task data_op(input [15:0] a);                  // one access to a DATA port
  begin
    case (rnd(10))
      0, 1, 2: e3(8'h8D, a);                   // STA
      3, 4:    e3(8'h8C, a);                   // STY
      5:       e3(8'hAD, a);                   // LDA
      6:       e3(8'hAC, a);                   // LDY
      7:       e3(8'hAE, a);                   // LDX
      8:       e3(8'h9C, a);                   // STZ
      9:       e3(8'hCD, a);                   // CMP
    endcase
  end endtask
integer blk, j, since_set0 = 0, since_set1 = 0, nn, ty;
integer hp;
task eh(input [7:0] b); begin poke(hp, b); romm[hp] = b; hp = hp + 1; end endtask
task eh3(input [7:0] o, input [15:0] a); begin eh(o); eh(a[7:0]); eh(a[15:8]); end endtask
task eh2(input [7:0] o, input [7:0] v); begin eh(o); eh(v); end endtask
task handler; integer q; begin   // $FE40: KERNAL-like: save CTRL + both ADDR sets, ack, own VERA work at $E000, restore
  hp = 16'h3E40; poke(16'h3FFE, 8'h40); poke(16'h3FFF, 8'hFE); romm[16'h3FFE] = 8'h40; romm[16'h3FFF] = 8'hFE;
  eh(8'h48); eh3(8'hAD, CT); eh(8'h48);
  eh2(8'hA9, 8'h00); eh3(8'h8D, CT); eh3(8'hAD, AL); eh(8'h48); eh3(8'hAD, AM); eh(8'h48); eh3(8'hAD, AH); eh(8'h48);
  eh2(8'hA9, 8'h01); eh3(8'h8D, CT); eh3(8'hAD, AL); eh(8'h48); eh3(8'hAD, AM); eh(8'h48); eh3(8'hAD, AH); eh(8'h48);
  eh2(8'hA9, 8'h01); eh3(8'h8D, 16'h9F27);                                    // ack
  eh2(8'hA9, 8'h00); eh3(8'h8D, CT); eh3(8'h8D, AL); eh2(8'hA9, 8'hE0); eh3(8'h8D, AM); eh2(8'hA9, 8'h11); eh3(8'h8D, AH);
  eh2(8'hA9, 8'h77); eh3(8'h8D, D0); eh3(8'h8D, D0); eh3(8'hAD, D0);          // own use of port 0
  eh2(8'hA9, 8'h01); eh3(8'h8D, CT);
  eh(8'h68); eh3(8'h8D, AH); eh(8'h68); eh3(8'h8D, AM); eh(8'h68); eh3(8'h8D, AL);
  eh2(8'hA9, 8'h00); eh3(8'h8D, CT);
  eh(8'h68); eh3(8'h8D, AH); eh(8'h68); eh3(8'h8D, AM); eh(8'h68); eh3(8'h8D, AL);
  eh(8'h68); eh3(8'h8D, CT);
  eh(8'h68); eh(8'h40);
end endtask
task build; begin
  rs = seed;
  for (i = 0; i < 1024; i = i + 1) ddr.mem[i] = {16{8'hEA}};
  for (i = 0; i < 4096; i = i + 1) ddr.mem[(24'h080000 >> 4) + i] = 128'd0;
  handler;
  base = inram ? 16'h0800 : 16'hC000;
  if (inram) begin poke(16'h3FFC, 8'h00); poke(16'h3FFD, 8'hC0); poke(16'h0000, 8'h4C); poke(16'h0001, 8'h00); poke(16'h0002, 8'h08); end   // ROM: JMP $0800
  else begin poke(16'h3FFC, 8'h00); poke(16'h3FFD, 8'hC0); end
  romm[16'h3FFC] = 8'h00; romm[16'h3FFD] = 8'hC0; if (inram) begin romm[0] = 8'h4C; romm[1] = 8'h00; romm[2] = 8'h08; end
  pc = 0;
  e2(8'hA2, 8'hFF); e(8'h9A);                                  // LDX #$FF; TXS
  e2(8'hA9, 8'h5A); e2(8'hA0, 8'hC3);                          // A, Y data
  ctrl(0, 0); setaddr(0, 0); ctrl(0, 1); setaddr(1, 0); ctrl(0, 0);
  if (vid) begin   // mandelbr8's VERA setup: layer 0 text, layer 1 tiled 8bpp, scale 64 (320x...), video on
    e2(8'hA9, 8'h31); e3(8'h8D, 16'h9F29); e2(8'hA9, 8'h40); e3(8'h8D, 16'h9F2A); e3(8'h8D, 16'h9F2B);
    e2(8'hA9, 8'h18); e3(8'h8D, 16'h9F2D); e2(8'hA9, 8'hD8); e3(8'h8D, 16'h9F2E); e2(8'hA9, 8'hF8); e3(8'h8D, 16'h9F2F);
    e2(8'hA9, 8'h13); e3(8'h8D, 16'h9F34); e2(8'hA9, 8'hD8); e3(8'h8D, 16'h9F35); e2(8'hA9, 8'h00); e3(8'h8D, 16'h9F36);
  end
  if (irqs) begin e2(8'hA9, 8'h01); e3(8'h8D, 16'h9F26); e(8'h58); end    // IEN = vsync (the bench injects the IRQ itself), CLI
  for (blk = 0; blk < nblk; blk = blk + 1) begin
    if (pc > (inram ? 16'h1700 : 16'h3E00)) blk = nblk;
    else begin
      if (since_set0 > 3) begin if (g_sel) ctrl(0, 0); setaddr(0, 0); since_set0 = 0; end
      if (since_set1 > 3) begin if (!g_sel) ctrl(rnd(2), 1); setaddr(1, 0); since_set1 = 0; end
      since_set0 = since_set0 + 1; since_set1 = since_set1 + 1;
      ty = rnd(memops ? 20 : 12);
      case (ty)
        0: begin   // re-address then DATA0 at once (mandelbr8: STA ADDR_L/M/H, STA/LDA DATA0)
             if (g_sel) ctrl(0, 0); setaddr(0, rnd(4)); since_set0 = 0; nops; data_op(D0); data_op(D0); end
        1, 2: begin // long STA/STY pairs
             e2(8'hA9, rnd(256)); e2(8'hA0, rnd(256));
             for (j = 2 + rnd(14); j > 0; j = j - 1) begin e3(8'h8D, D0); e3(8'h8C, D0); end
             if (rnd(2)) begin e3(8'h9C, D0); e3(8'h9C, D0); end end
        3: begin   // back to back reads, some stored
             for (j = 1 + rnd(6); j > 0; j = j - 1) begin data_op(D0); if (rnd(2)) e2(8'h85, 8'h20 + rnd(8)); end end
        4: begin   // mandelbr8 line 2222: STA DATA0 / LDA ADDR_L / LDY DATA0 / STA ADDR_L / STA DATA0
             if (g_sel) ctrl(0, 0);
             e3(8'h8D, D0); e3(8'hAD, AL); e3(8'hAC, D0); e3(8'h8D, AL); e3(8'h8D, D0); since_set0 = 4; end
        5: begin   // RMW forms (INC/ASL/DEC abs: R, R, W on consecutive CPU cycles, a real X16 does not take these on DATA0 either): +rmw=1 for DATA0, else ADDR_L
             for (j = 1 + rnd(3); j > 0; j = j - 1) begin
               case (rnd(3)) 0: e3(8'hEE, rmw ? D0 : AL); 1: e3(8'h0E, rmw ? D0 : AL); 2: e3(8'hCE, rmw ? D0 : AL); endcase
             end end
        6: begin   // DCSEL / ADDRSEL switching, DC regs at DCSEL 1 (defaults, harmless), CTRL readback
             ctrl(1, 0); e2(8'hA9, 8'hA0); e3(8'h8D, 16'h9F2A); e3(8'hAD, CT);
             ctrl(rnd(3) == 0 ? 6'd0 : 6'd1, 1); e3(8'hAD, CT); ctrl(0, rnd(2)); e3(8'hAD, CT);
             e2(8'hA9, rnd(256)); end
        7: begin   // ADDR readbacks (after DATA accesses: the incremented address must be visible at once)
             e3(8'h8D, D0); e3(8'hAD, AL); e3(8'hAD, AM); e3(8'hAD, AH); e3(8'hAD, D0); e3(8'hAD, AL); end
        8: begin   // port 1: re-address and use DATA1 and DATA0 alternately
             if (!g_sel) ctrl(0, 1); setaddr(1, rnd(4)); since_set1 = 0; nops;
             for (j = 1 + rnd(8); j > 0; j = j - 1) begin data_op(rnd(2) ? D1 : D0); end end
        9: begin   // write ADDR then read DATA0 immediately and write it back (read-modify-write via re-addressing)
             if (g_sel) ctrl(0, 0);
             e2(8'hA9, 8'h20 + rnd(64)); e3(8'h8D, AM); e3(8'hAD, D0); e3(8'h8D, D0); e3(8'hAD, D0); e3(8'h8D, D0);
             since_set0 = 4; e2(8'hA9, rnd(256)); end
        10: begin  // DATA1 pairs
             if (!g_sel) ctrl(0, 1); setaddr(1, 0); since_set1 = 0;
             e2(8'hA9, rnd(256)); e2(8'hA0, rnd(256));
             for (j = 1 + rnd(10); j > 0; j = j - 1) begin e3(8'h8D, D1); e3(8'h8C, D1); end end
        11: begin  // palette / sprite attribute area written through DATA1 (side effect writers), then ordinary use
             if (!g_sel) ctrl(0, 1);
             e2(8'hA9, 8'h20 + rnd(8)); e3(8'h8D, AL); e2(8'hA9, rnd(2) ? 8'hFA : 8'hFC); e3(8'h8D, AM);
             e2(8'hA9, 8'h11); e3(8'h8D, AH);
             e2(8'hA9, rnd(256)); e2(8'hA0, rnd(256));
             for (j = 1 + rnd(8); j > 0; j = j - 1) begin e3(8'h8D, D1); e3(8'h8C, D1); end
             since_set1 = 4; end
      12: begin  // copy loop with DEX/BNE (branches), RAM to RAM, then one byte on to VERA
             nn = 8 + rnd(16); e2(8'hA2, nn); e3(8'hBD, 16'h2000 + 256 * rnd(8)); e3(8'h9D, 16'h3000 + 256 * rnd(8)); e(8'hCA); e2(8'hD0, 8'hF7);
             e3(8'h8D, D0); e3(8'hAD, 16'h3000); end
        13: begin  // indirect: LDA (zp),Y -> STA DATA0, and STA (zp),Y into RAM, read back
             e2(8'hA9, rnd(256)); e2(8'h85, 8'h40); e2(8'hA9, 8'h20 + rnd(8)); e2(8'h85, 8'h41);
             e2(8'hA9, rnd(256)); e2(8'h85, 8'h42); e2(8'hA9, 8'h30 + rnd(8)); e2(8'h85, 8'h43); e2(8'hA0, 8'h00);
             nn = 1 + rnd(10);
             for (j = nn; j > 0; j = j - 1) begin e2(8'hB1, 8'h40); e3(8'h8D, D0); e2(8'h91, 8'h42); e2(8'hB1, 8'h42); e(8'hC8); end
             e3(8'hAD, D0); end
        14: begin  // banked RAM: write two banks, read back through the window, send to VERA
             e2(8'hA9, rnd(64)); e2(8'h85, 8'h00); e2(8'hA9, rnd(256)); e3(8'h8D, 16'hA000 + rnd(8192));
             e2(8'hA9, rnd(64)); e2(8'h85, 8'h00); e2(8'hA9, rnd(256)); e3(8'h8D, 16'hA000 + rnd(8192));
             e3(8'hAD, 16'hA000 + rnd(8192)); e3(8'h8D, D0); e2(8'hA9, 8'h01); e2(8'h85, 8'h00); end
        15: begin  // stack
             e(8'h48); e2(8'hA9, rnd(256)); e(8'h48); e(8'h68); e3(8'h8D, D0); e(8'h68); e3(8'h8C, D0); end
        16: begin  // posted write then read of the same address at once, and the neighbours (L0 coherence), feeding DATA0
             nn = 16'h2000 + rnd(16'h2000);
             e2(8'hA9, rnd(256)); e3(8'h8D, nn); e3(8'hAD, nn); e3(8'h8D, D0); e3(8'hAD, nn + 1); e3(8'hAD, nn - 1);
             e2(8'hA9, rnd(256)); e3(8'h8D, nn + 1); e3(8'hAD, nn + 1); e3(8'h8D, D0); end
        17: begin  // JSR / RTS to a subroutine that writes DATA0 (JMP over it first)
             nn = base + pc + 3;
             e3(8'h4C, nn + 6); e2(8'hA9, rnd(256)); e3(8'h8D, D0); e(8'h60); e3(8'h20, nn); end
        18: begin  // self-modifying code (RAM mode): patch the operand of an LDA # that follows, then use it
             if (inram) begin
               nn = base + pc + 2 + 3 + 1;
               e2(8'hA9, rnd(256)); e3(8'h8D, nn); e2(8'hA9, 8'h00); e3(8'h8D, D0);
               nn = base + pc + 2 + 3 + 1;
               e2(8'hA9, rnd(256)); e3(8'h8D, nn); e2(8'hA2, 8'h00); e3(8'h8E, D0);
             end else begin e2(8'hA9, rnd(256)); e3(8'h8D, 16'h2100); e3(8'hAD, 16'h2100); e3(8'h8D, D0); end end
        19: begin  // compute: ALU + data dependent branches + RAM RMW + JMP (abs), results stored (identical at every speed, see the hash line)
             nn = 16'h4000 + rnd(16'h1000);
             e2(8'hA9, rnd(256)); e3(8'h8D, nn); e2(8'hA9, rnd(256)); e3(8'h8D, nn + 1);
             e(8'h18); e3(8'hAD, nn); e3(8'h6D, nn + 1); e3(8'h8D, nn + 2); e2(8'h90, 8'h03); e3(8'hEE, nn + 3);   // CLC LDA ADC STA BCC +3 INC
             e3(8'h0E, nn + 2); e3(8'h2E, nn + 3); e3(8'hCE, nn + 1); e3(8'hEE, nn); e3(8'h1C, nn + 2); e3(8'h0C, nn + 3);       // ASL ROL DEC INC TRB TSB abs
             e2(8'hA5, 8'h30 + rnd(8)); e2(8'h45, 8'h30 + rnd(8)); e2(8'h85, 8'h30 + rnd(8)); e2(8'hE6, 8'h30 + rnd(8));        // zero page
             e3(8'hAD, nn + 2); e2(8'hC9, 8'h80); e2(8'hB0, 8'h03); e3(8'h8D, D0); e2(8'hF0, 8'h03); e3(8'h8C, D0);               // CMP BCS STA BEQ STY
             e3(8'hAD, nn + 3); e3(8'h8D, D0); e3(8'hAD, nn); e3(8'h8D, D0); end
      endcase
      nops;
    end
  end
  e2(8'hA9, 8'hA5); e2(8'h85, 8'h10);                         // marker in zero page
  e3(8'h4C, base + pc);                                   // JMP * (pc is the address of this JMP)
end endtask

// ---- ideal VERA model, fed by the strobes the CPU generates
reg [7:0] mv [0:131071];
reg [16:0] ma0, ma1; reg [7:0] mh0, mh1; reg [5:0] m_dc; reg m_sel;
function [16:0] stepv(input [3:0] ic);
  case (ic) 0: stepv = 0; 1: stepv = 1; 2: stepv = 2; 3: stepv = 4; 4: stepv = 8; 5: stepv = 16; 6: stepv = 32; 7: stepv = 64;
    8: stepv = 128; 9: stepv = 256; 10: stepv = 512; 11: stepv = 40; 12: stepv = 80; 13: stepv = 160; 14: stepv = 320; default: stepv = 640; endcase
endfunction
integer nerr = 0, nrd = 0, nwr = 0, nrdbad = 0, gap = 0, lastk = 0; reg [4:0] lasta = 0;
reg chk = 0; reg [7:0] chk_exp; reg [4:0] chk_a; integer chk_gap, chk_lastk; reg [4:0] chk_lasta; integer chk_t;
reg [7:0] rv; reg [16:0] t17;
integer gaph [0:3][0:15]; integer gapbad [0:15]; initial for (i = 0; i < 16; i = i + 1) begin gapbad[i] = 0; gaph[0][i] = 0; gaph[1][i] = 0; gaph[2][i] = 0; gaph[3][i] = 0; end
always @(posedge clk) if (reset) begin
  ma0 <= 0; ma1 <= 0; mh0 <= 0; mh1 <= 0; m_dc <= 0; m_sel <= 0; gap <= 1000; chk <= 0;
end else begin
  if (chk) begin
    chk <= 0;
    if (vera_rd !== chk_exp) begin
      nrdbad = nrdbad + 1;
      if (nerr < 14 || verbose) $display("  READ MISMATCH t=%0t reg $%02h: got %02h expected %02h  (gap %0d clk since the previous VERA access, which was a %s of reg $%02h)",
        $time, chk_a, vera_rd, chk_exp, chk_gap, chk_lastk == 1 ? "write" : "read", chk_lasta);
      nerr = nerr + 1; gapbad[chk_gap > 15 ? 15 : chk_gap] = gapbad[chk_gap > 15 ? 15 : chk_gap] + 1;
    end
  end
  gap <= gap + 1;
  if (vera_cs & (io_wr | io_rd)) gaph[{lastk[0], io_wr}][gap > 15 ? 15 : gap] = gaph[{lastk[0], io_wr}][gap > 15 ? 15 : gap] + 1;
  if (vera_cs & io_wr) begin
    nwr = nwr + 1; gap <= 1; lastk <= 1; lasta <= io_addr;
    case (io_addr)
      0: if (m_sel) ma1[7:0] = io_wdata; else ma0[7:0] = io_wdata;
      1: if (m_sel) ma1[15:8] = io_wdata; else ma0[15:8] = io_wdata;
      2: if (m_sel) begin mh1 = io_wdata; ma1[16] = io_wdata[0]; end else begin mh0 = io_wdata; ma0[16] = io_wdata[0]; end
      3: begin mv[ma0] = io_wdata; ma0 = ma0 + stepv(mh0[7:4]); end
      4: begin mv[ma1] = io_wdata; ma1 = ma1 + stepv(mh1[7:4]); end
      5: begin m_sel = io_wdata[0]; m_dc = io_wdata[6:1]; end
      default: ;
    endcase
  end
  if (vera_cs & io_rd) begin
    nrd = nrd + 1; gap <= 1; lastk <= 0; lasta <= io_addr;
    chk <= (io_addr <= 5); chk_a <= io_addr; chk_gap <= gap; chk_lastk <= lastk; chk_lasta <= lasta;
    case (io_addr)
      0: chk_exp <= m_sel ? ma1[7:0] : ma0[7:0];
      1: chk_exp <= m_sel ? ma1[15:8] : ma0[15:8];
      2: chk_exp <= m_sel ? mh1 : mh0;
      3: begin chk_exp <= mv[ma0]; ma0 = ma0 + stepv(mh0[7:4]); end
      4: begin chk_exp <= mv[ma1]; ma1 = ma1 + stepv(mh1[7:4]); end
      5: chk_exp <= {1'b0, m_dc, m_sel};
      default: ;
    endcase
  end
end


// ---- CPU-view RAM monitor: every completed CPU bus cycle on low RAM / banked RAM must read back what the model holds
integer nmem = 0, nmembad = 0;
reg [18:0] bi_;
always @(posedge clk) if (!reset && ce && cyc) begin
  if (addr == 16'd0) begin if (we) mramb = dout; end
  else if (addr >= 16'h0002 && addr < 16'h9F00) begin
    if (we) rm[addr] = dout;
    else begin nmem = nmem + 1; if (din !== rm[addr]) begin nerr = nerr + 1; nmembad = nmembad + 1;
      if (nmembad < 10 || verbose) $display("  RAM MISMATCH t=%0t addr $%04h: CPU read %02h, model %02h (pc-ish: sync=%b)", $time, addr, din, rm[addr], sync); end end
  end else if (addr >= 16'hC000) begin
    if (!we) begin nmem = nmem + 1; if (din !== romm[addr[13:0]]) begin nerr = nerr + 1; nmembad = nmembad + 1;
      if (nmembad < 10 || verbose) $display("  ROM MISMATCH t=%0t addr $%04h: CPU read %02h, expected %02h", $time, addr, din, romm[addr[13:0]]); end end
  end else if (addr >= 16'hA000 && addr < 16'hC000) begin
    bi_ = {mramb[5:0], addr[12:0]};
    if (we) bm[bi_] = dout;
    else begin nmem = nmem + 1; if (din !== bm[bi_]) begin nerr = nerr + 1; nmembad = nmembad + 1;
      if (nmembad < 10 || verbose) $display("  BANKED RAM MISMATCH t=%0t bank %0d addr $%04h: CPU read %02h, model %02h", $time, mramb[5:0], addr, din, bm[bi_]); end end
  end
end

function [7:0] vram_byte(input [16:0] a);
  reg [3:0] lo, hi;
  begin
    case (a[1:0])
      0: begin lo = vera.vram_if.main_ram.lane[0].mem[a[16:2]]; hi = vera.vram_if.main_ram.lane[1].mem[a[16:2]]; end
      1: begin lo = vera.vram_if.main_ram.lane[2].mem[a[16:2]]; hi = vera.vram_if.main_ram.lane[3].mem[a[16:2]]; end
      2: begin lo = vera.vram_if.main_ram.lane[4].mem[a[16:2]]; hi = vera.vram_if.main_ram.lane[5].mem[a[16:2]]; end
      default: begin lo = vera.vram_if.main_ram.lane[6].mem[a[16:2]]; hi = vera.vram_if.main_ram.lane[7].mem[a[16:2]]; end
    endcase
    vram_byte = {hi, lo};
  end
endfunction

integer a, nbad, t_end; reg [31:0] h_rm, h_mv;
initial begin
  for (a = 0; a < 131072; a = a + 1) mv[a] = 8'd0;
  for (a = 0; a < 65536; a = a + 1) rm[a] = 8'd0;
  for (a = 0; a < 16384; a = a + 1) romm[a] = 8'hEA;
  for (a = 0; a < 524288; a = a + 1) bm[a] = 8'd0;
  for (a = 0; a < 32768; a = a + 1) ddr.mem[(24'h100000 >> 4) + a] = 128'd0;
  #1; build;
  repeat (4) @(posedge clk);
  repeat (600) @(posedge clk); reset = 0;
  t_end = 0;
  while (bus.zpm[16] !== 8'hA5 && t_end < 6000000) begin @(posedge clk); t_end = t_end + 1; end
  repeat (200) @(posedge clk);
  nbad = 0;
  for (a = 0; a < 131072; a = a + 1) if (vram_byte(a) !== mv[a]) begin
    if (nbad < 14 || verbose) $display("  VRAM MISMATCH $%05h: got %02h expected %02h", a, vram_byte(a), mv[a]);
    nbad = nbad + 1;
  end
  h_rm = 32'h811C9DC5; for (a = 16'h0200; a < 16'h9F00; a = a + 1) h_rm = (h_rm ^ rm[a]) * 32'h01000193;
  for (a = 0; a < 524288; a = a + 1) h_rm = (h_rm ^ bm[a]) * 32'h01000193;
  h_mv = 32'h811C9DC5; for (a = 0; a < 16'hE000; a = a + 1) h_mv = (h_mv ^ mv[a]) * 32'h01000193;
  $display("vstress HASH seed=%0d ram=%0d n=%0d: RAM %08h VRAM[0..$DFFF] %08h  (low RAM from $0200 + banked RAM + VRAM below $E000: identical at every speed and CPU)", seed, inram, nblk, h_rm, h_mv);
  $display("vstress cpu=%0d speed=%0d seed=%0d: %0d clk, code %0d bytes, VERA reads %0d writes %0d, read mismatches %0d, VRAM mismatches %0d, RAM reads %0d bad %0d, program %s",
    cpu_sel, speed, seed, t_end, pc, nrd, nwr, nrdbad, nbad, nmem, nmembad, bus.zpm[16] === 8'hA5 ? "finished" : "DID NOT FINISH");
  if (nrdbad > 0) begin
    $write("  read mismatches by gap (clk since the previous VERA access):");
    for (i = 0; i < 16; i = i + 1) if (gapbad[i] != 0) $write(" %0d:%0d", i, gapbad[i]);
    $display("");
  end
  for (k = 0; k < 4; k = k + 1) begin
    $write("  gaps %s -> %s:", k[1] ? "wr" : "rd", k[0] ? "wr" : "rd");
    for (i = 0; i < 16; i = i + 1) if (gaph[k][i] != 0) $write(" %0d:%0d", i, gaph[k][i]);
    $display("");
  end
  if (nrdbad == 0 && nbad == 0 && nmembad == 0 && bus.zpm[16] === 8'hA5) $display("vstress PASS cpu=%0d speed=%0d", cpu_sel, speed);
  else $display("vstress FAIL cpu=%0d speed=%0d", cpu_sel, speed);
  $finish;
end
endmodule
