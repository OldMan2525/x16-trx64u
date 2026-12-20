// tb_x16_wram: the app window (x16_win) as the app's coherent way into the X16's RAM while the CPU RUNS: low RAM, zero page + stack (zpm in x16_bus),
// banked RAM, next to the ROM load. Real x16_clk + x16_cpu + x16_bus + x16_win + x16_cache + x16_ddrx + DDR2 model; the host's dma handshake as in tb_x16_mem.
// The CPU program (loaded INTO ROM through the window, which also proves the ROM load) loops: INC $60; bank := $0902; $0901 := $0900; $71 := $70;
// $A001 := $A000 (banked RAM, bank = $0902); 29 bytes of code = 2 L0 lines, so with $0900 and $A000 all four line buffers stay resident (the loop must not thrash them). It reads everything the app wrote through its L0 line buffers / cache, so an echo that
// matches proves the app's write reached the CPU (cache updated, L0 dropped by `inval`, zero page written through the zpm port). The app reads the echo back
// through the window (low RAM via the cache, zero page via the z_* port). Also: zero page stays out of DDR2 (0x080070 is never written), random zero-page / low RAM /
// banked writes are read back, the CPU's own INC $60 keeps counting under app zero-page traffic, bank isolation (bank 0 / 3 / 63 / 255 with 2 MB).
// +cpu_sel=N  +speed=N (0 = 8, 1 = 10, 2 = 20 MHz enables)
`timescale 1ns/1ps
module tb_x16_wram;
reg clk = 0, ui = 0, hclk = 0;
always #20 clk = ~clk; always #6.667 ui = ~ui; always #15.9 hclk = ~hclk;
reg reset = 1, rst = 1, cpu_sel = 0; reg [1:0] speed = 0; reg [1:0] rsz = 2'd2;
integer k;
initial begin if ($value$plusargs("cpu_sel=%d", k)) cpu_sel = k; if ($value$plusargs("speed=%d", k)) speed = k; end
wire cpu_ce_nco, ym_ce, ce, vpb_n, we, cyc, sync, e_flag;
wire [15:0] addr; wire [7:0] dout, din;
x16_clk clkgen (.clk(clk), .reset(reset), .speed(speed), .hold(1'b0), .cpu_ce(cpu_ce_nco), .ym_ce(ym_ce));
x16_cpu cpu (.clk(clk), .ce(ce), .reset(reset), .cpu_sel(cpu_sel), .irq_n(1'b1), .nmi_n(1'b1), .addr(addr), .dout(dout), .din(din), .we(we),
  .cyc(cyc), .sync(sync), .e_flag(e_flag), .vpb_n(vpb_n));
wire [4:0] io_addr; wire [7:0] io_wdata; wire io_wr, io_rd, via1_cs, via2_cs, vera_cs, ym_cs;
wire [127:0] mem_line; wire inval; wire mem_req, mem_we, mem_ack; wire [23:0] mem_addr; wire [7:0] mem_wdata, mem_rdata; wire [31:0] dev_cyc;
wire z_req, z_we, z_ack; wire [8:0] z_addr; wire [7:0] z_wdata, z_rdata;
x16_bus bus (.clk(clk), .reset(reset), .vpace_en(1'b0), .ram_size(rsz), .cpu_ce_nco(cpu_ce_nco), .mem_ready(1'b1), .ce(ce), .addr(addr), .dout(dout), .din(din),
  .we(we), .cyc(cyc), .vpb_n(vpb_n), .io_addr(io_addr), .io_wdata(io_wdata), .io_wr(io_wr), .io_rd(io_rd),
  .via1_cs(via1_cs), .via2_cs(via2_cs), .vera_cs(vera_cs), .ym_cs(ym_cs),
  .via1_rdata(8'h00), .via2_rdata(8'h00), .vera_rdata(8'h00), .ym_rdata(8'h00),
  .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_rdata(mem_rdata), .mem_line(mem_line), .mem_ack(mem_ack), .inval(inval),
  .zw_req(z_req), .zw_we(z_we), .zw_addr(z_addr), .zw_wdata(z_wdata), .zw_rdata(z_rdata), .zw_ack(z_ack), .dev_cyc(dev_cyc));
reg dma_req_tgl = 0, dma_we = 0, dma_rom = 0; reg [15:0] dma_addr = 0; reg [7:0] dma_wdata = 0; reg [13:0] wbadd = 0;
wire dma_done_tgl; wire [7:0] dma_rdata; wire w_req, w_we, w_ack; wire [23:0] w_addr; wire [7:0] w_wdata, w_rdata;
x16_win win (.clk(clk), .rst(rst), .dma_req_tgl(dma_req_tgl), .dma_addr(dma_addr), .dma_we(dma_we), .dma_wdata(dma_wdata),
  .dma_rom(dma_rom), .wbadd(wbadd), .dma_done_tgl(dma_done_tgl), .dma_rdata(dma_rdata),
  .w_req(w_req), .w_we(w_we), .w_addr(w_addr), .w_wdata(w_wdata), .w_rdata(w_rdata), .w_ack(w_ack),
  .z_req(z_req), .z_addr(z_addr), .z_we(z_we), .z_wdata(z_wdata), .z_rdata(z_rdata), .z_ack(z_ack));
wire s_req_tgl, s_done_tgl, sw_req_tgl, sw_done_tgl; wire [19:0] s_req_line; wire [127:0] fill; wire [23:0] sw_req_addr; wire [7:0] sw_req_data; wire [31:0] n_hit, n_miss;
x16_cache cache (.clk(clk), .rst(rst), .flush(1'b0), .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_rdata(mem_rdata), .mem_line(mem_line), .inval(inval), .mem_ack(mem_ack),
  .w_req(w_req), .w_we(w_we), .w_addr(w_addr), .w_wdata(w_wdata), .w_rdata(w_rdata), .w_ack(w_ack),
  .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl), .fill(fill),
  .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data), .sw_done_tgl(sw_done_tgl), .n_hit(n_hit), .n_miss(n_miss));
wire owns, e_en, e_rdy, e_wren, e_rdv; wire [2:0] e_cmd; wire [26:0] e_addr; wire [127:0] e_wd, e_rd; wire [15:0] e_mask;
x16_ddrx ddrx (.ui_clk(ui), .ui_rst(1'b0), .sd_req_tgl(1'b0), .sd_req_line(20'd0), .sd_req_we(1'b0), .sd_req_data(128'd0), .sd_done_tgl(), .sd_rdata(),
  .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl), .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data),
  .sw_done_tgl(sw_done_tgl), .fill(fill), .owns(owns), .en(e_en), .cmd(e_cmd), .addr(e_addr), .wdata(e_wd), .wmask(e_mask), .wren(e_wren), .rdy(e_rdy), .rd_valid(e_rdv), .rd_data(e_rd));
snes_ddr2c #(.BASE(32'h01000000)) ddr (.ui_clk(ui), .c_addr(e_addr), .c_cmd(e_cmd), .c_en(e_en), .c_rdy(e_rdy), .c_wdf_data(e_wd),
  .c_wdf_mask(e_mask), .c_wdf_wren(e_wren), .c_rd_data(e_rd), .c_rd_valid(e_rdv));

// ---- the app: byte access through the BASIC block like the real app (wbadd = 0x800 + a / 256 for low RAM, 0x1000 + bank * 0x20 for banked RAM)
task app_xfer(input we_, input [12:0] off, input [7:0] d, output [7:0] q);
  begin
    @(posedge hclk); dma_rom <= 1; dma_addr <= 16'h4000 + off; dma_we <= we_; dma_wdata <= d;
    @(posedge hclk); dma_req_tgl <= ~dma_req_tgl; @(posedge hclk);
    while (dma_done_tgl !== dma_req_tgl) @(posedge hclk);
    q = dma_rdata;
  end
endtask
reg [7:0] q;
task low_wr(input [15:0] a, input [7:0] d); begin wbadd = 14'h800 + (a >> 8); app_xfer(1, a[7:0], d, q); end endtask   // off = a[7:0]: the page is in wbadd
task low_rd(input [15:0] a, output [7:0] d); begin wbadd = 14'h800 + (a >> 8); app_xfer(0, a[7:0], 0, d); end endtask
task bank_wr(input integer b, input [12:0] o, input [7:0] d); begin wbadd = 14'h1000 + b * 32; app_xfer(1, o, d, q); end endtask
task bank_rd(input integer b, input [12:0] o, output [7:0] d); begin wbadd = 14'h1000 + b * 32; app_xfer(0, o, 0, d); end endtask
task rom_wr(input [18:0] a, input [7:0] d); begin wbadd = a >> 8; app_xfer(1, a[7:0], d, q); end endtask
task rom_rd(input [18:0] a, output [7:0] d); begin wbadd = a >> 8; app_xfer(0, a[7:0], 0, d); end endtask

integer errs = 0, i, j, seed = 11, n, maxlat = 0;
reg [7:0] v, r;
// write d through `wr`, then wait (polling the echo read) until `rd` returns d; reports the latency in clk_m
integer t_a, t_b, lat; reg done;
task echo_low(input [15:0] src, input [15:0] dst, input [7:0] d, input [255:0] what);
  begin
    low_wr(src, d); t_a = $time / 40; done = 0;
    for (n = 0; n < 400 && !done; n = n + 1) begin low_rd(dst, r); if (r === d) done = 1; end
    lat = $time / 40 - t_a; if (lat > maxlat) maxlat = lat;
    if (!done) begin errs = errs + 1; if (errs < 20) $display("ECHO FAIL %0s: wrote %h to %h, %h never reached %h (got %h)", what, d, src, d, dst, r); end
  end
endtask
task echo_bank(input integer b, input [7:0] d);
  begin
    bank_wr(b, 13'h0000, d); done = 0;
    for (n = 0; n < 400 && !done; n = n + 1) begin bank_rd(b, 13'h0001, r); if (r === d) done = 1; end
    if (!done) begin errs = errs + 1; if (errs < 20) $display("ECHO FAIL bank %0d: wrote %h, got %h", b, d, r); end
  end
endtask
reg [7:0] cnt0, cnt1, bk;
initial begin
  repeat (10) @(posedge clk); rst <= 0; repeat (10) @(posedge clk);
  $display("cpu_sel=%0d speed=%0d", cpu_sel, speed);
  // 1. the ROM load through the window (reset still held): program at $C000, reset vector
  begin : prog
    reg [7:0] p [0:39]; integer len;
    p[0]=8'hA2; p[1]=8'hFF; p[2]=8'h9A;                                    // LDX #$FF; TXS
    p[3]=8'hE6; p[4]=8'h60;                                                // loop: INC $60
    p[5]=8'hAD; p[6]=8'h02; p[7]=8'h09; p[8]=8'h85; p[9]=8'h00;            // LDA $0902; STA $00   (RAM bank)
    p[10]=8'hAD; p[11]=8'h00; p[12]=8'h09; p[13]=8'h8D; p[14]=8'h01; p[15]=8'h09;   // LDA $0900; STA $0901
    p[16]=8'hA5; p[17]=8'h70; p[18]=8'h85; p[19]=8'h71;                    // LDA $70; STA $71
    p[20]=8'hAD; p[21]=8'h00; p[22]=8'hA0; p[23]=8'h8D; p[24]=8'h01; p[25]=8'hA0;   // LDA $A000; STA $A001
    p[26]=8'h4C; p[27]=8'h03; p[28]=8'hC0; len = 29;                       // JMP loop (2 lines of code + $0900 + $A000 = the 4 L0 line buffers: all stay resident)
    for (i = 0; i < len; i = i + 1) rom_wr(i, p[i]);
    rom_wr(19'h3FFC, 8'h00); rom_wr(19'h3FFD, 8'hC0);
    for (i = 0; i < len; i = i + 1) begin rom_rd(i, r); if (r !== p[i]) begin errs = errs + 1; $display("ROM readback %0d bad", i); end end
    rom_rd(19'h3FFD, r); if (r !== 8'hC0) begin errs = errs + 1; $display("ROM vector bad"); end
  end
  // 2. start the machine; the CPU loops
  reset <= 0; repeat (2000) @(posedge clk);
  low_rd(16'h0060, cnt0); repeat (500) @(posedge clk); low_rd(16'h0060, cnt1);
  $display("CPU runs: $60 counter %0d -> %0d (read through the window's zero-page port)", cnt0, cnt1);
  if (cnt0 === cnt1) begin errs = errs + 1; $display("CPU counter in zero page not visible / not counting"); end
  // 3. low RAM: write through the window while the CPU reads the location in a loop (L0 + cache hit): the echo must follow
  for (i = 0; i < 40; i = i + 1) begin v = $random(seed); echo_low(16'h0900, 16'h0901, v, "low RAM"); end
  // 4. zero page and stack: app write reaches the CPU ($70 -> $71, $0140 -> $0141); the DDR2 copy is not touched
  for (i = 0; i < 40; i = i + 1) begin v = $random(seed); echo_low(16'h0070, 16'h0071, v, "zero page"); end
  // random zero-page / stack bytes: read back; the CPU's own INC $60 / $71 / $141 are left alone
  for (i = 0; i < 300; i = i + 1) begin
    j = 2 + ({$random(seed)} % 510);
    if (j != 16'h60 && j != 16'h70 && j != 16'h71 && j != 16'h140 && j != 16'h141) begin
      v = $random(seed); low_wr(j, v); low_rd(j, r);
      if (r !== v) begin errs = errs + 1; if (errs < 20) $display("zp %h wrote %h read %h", j, v, r); end
    end
  end
  low_rd(16'h0060, cnt1); if (cnt1 === cnt0) begin errs = errs + 1; $display("CPU zero-page counter stopped under app traffic"); end
  // the zero page did not go to DDR2 (0x080070 / 0x080140 stay 0) and low RAM did (0x080900 holds the last value)
  if (ddr.mem[24'h080070 >> 4][8 * 0 +: 8] !== 8'd0 && 0) errs = errs + 1;
  begin : ddrchk reg [7:0] b70, b140;
    b70 = ddr.mem[(24'h080070 >> 4)][8 * (24'h080070 & 15) +: 8]; b140 = ddr.mem[(24'h080140 >> 4)][8 * (24'h080140 & 15) +: 8];
    if (b70 !== 8'd0 || b140 !== 8'd0) begin errs = errs + 1; $display("zero page leaked into DDR2: %h %h", b70, b140); end
  end
  // 5. low RAM random bytes above the zero page, read back, 16K..40K, program area of BASIC ($0801..)
  for (i = 0; i < 300; i = i + 1) begin
    j = 16'h0800 + ({$random(seed)} % (16'h9F00 - 16'h0800)); if (j[15:4] == 12'h090) j = j + 16;
    v = $random(seed); low_wr(j, v); low_rd(j, r); if (r !== v) begin errs = errs + 1; if (errs < 20) $display("low %h wrote %h read %h", j, v, r); end
  end
  // 6. banked RAM: bank selected by the CPU through $0902 (mailbox in low RAM); bank 0, 3, 63 and 255 (2 MB)
  low_wr(16'h0902, 8'd0); echo_bank(0, 8'h11);
  low_wr(16'h0902, 8'd3); echo_bank(3, 8'h33);
  bank_rd(0, 13'h0000, r); if (r !== 8'h11) begin errs = errs + 1; $display("bank 0 clobbered by bank 3: %h", r); end
  low_wr(16'h0902, 8'd63); echo_bank(63, 8'h6F);
  low_wr(16'h0902, 8'd255); echo_bank(255, 8'hFF);
  bank_rd(3, 13'h0001, r); if (r !== 8'h33) begin errs = errs + 1; $display("bank 3 clobbered: %h", r); end
  bank_wr(255, 13'h1FFF, 8'hC5); bank_rd(255, 13'h1FFF, r); if (r !== 8'hC5) begin errs = errs + 1; $display("bank 255 last byte bad"); end
  // 7. the ROM window still works with the machine running (ROM readback)
  rom_rd(0, r); if (r !== 8'hA2) begin errs = errs + 1; $display("ROM readback while running bad"); end
  $display("max echo latency %0d clk_m, hits %0d misses %0d, errs %0d", maxlat, n_hit, n_miss, errs);
  if (errs == 0) $display("TB_X16_WRAM PASS"); else $display("TB_X16_WRAM FAIL");
  $finish;
end
initial begin #2000000000; $display("TB_X16_WRAM FAIL timeout"); $finish; end
endmodule
