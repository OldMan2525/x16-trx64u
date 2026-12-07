// x16_bus bench: x16_cpu + x16_clk + x16_bus + memory model (random 0-12 clock ack latency) + dummy IO device at $9F20.
`timescale 1ns/1ps
module tb_x16_bus;
reg clk = 0; always #20 clk = ~clk;       // 25 MHz
reg reset = 1, cpu_sel = 0; reg [1:0] speed = 0; reg [1:0] rsz = 0;
wire cpu_ce_nco, ym_ce, ce;
wire [15:0] addr; wire [7:0] dout, din; wire we, cyc, sync, e_flag;
x16_clk clkgen (.clk(clk), .reset(reset), .speed(speed), .hold(1'b0), .cpu_ce(cpu_ce_nco), .ym_ce(ym_ce));
x16_cpu cpu (.clk(clk), .ce(ce), .reset(reset), .cpu_sel(cpu_sel), .irq_n(1'b1), .nmi_n(1'b1),
  .addr(addr), .dout(dout), .din(din), .we(we), .cyc(cyc), .sync(sync), .e_flag(e_flag), .vpb_n(vpb_n));
wire vpb_n; wire [4:0] io_addr; wire [7:0] io_wdata; wire io_wr, io_rd, via1_cs, via2_cs, vera_cs, ym_cs;
reg [7:0] dev;                     // dummy device at $9F20 (register echo)
wire mem_req, mem_we, mem_ack; wire [23:0] mem_addr; wire [7:0] mem_wdata, mem_rdata; wire [31:0] dev_cyc;
x16_bus bus (.clk(clk), .reset(reset), .vpace_en(1'b0), .ram_size(rsz), .cpu_ce_nco(cpu_ce_nco), .mem_ready(1'b1), .ce(ce), .addr(addr), .dout(dout), .din(din),
  .we(we), .cyc(cyc), .vpb_n(vpb_n), .io_addr(io_addr), .io_wdata(io_wdata), .io_wr(io_wr), .io_rd(io_rd),
  .via1_cs(via1_cs), .via2_cs(via2_cs), .vera_cs(vera_cs), .ym_cs(ym_cs),
  .via1_rdata(8'h00), .via2_rdata(8'h00), .vera_rdata(dev), .ym_rdata(8'h00),
  .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_rdata(mem_rdata), .mem_line(ln_r), .inval(1'b0), .zw_req(1'b0), .zw_we(1'b0), .zw_addr(9'd0), .zw_wdata(8'd0), .zw_rdata(), .zw_ack(), .mem_ack(mem_ack),
  .dev_cyc(dev_cyc));

// memory model
reg [7:0] mem [0:(1<<22)-1];
reg ack_r = 0; reg [7:0] rd_r; integer lat = -1; reg [127:0] ln_r; integer lk;
assign mem_ack = ack_r; assign mem_rdata = rd_r;
integer seed = 7, bad_mem = 0;
always @(posedge clk) begin
  ack_r <= 0;
  if (mem_req && !ack_r && lat < 0) lat = $urandom(seed) % 13;
  else if (lat > 0) lat = lat - 1;
  if (lat == 0 && mem_req && !ack_r) begin
    if (mem_we) mem[mem_addr] <= mem_wdata; else begin rd_r <= mem[mem_addr]; for (lk = 0; lk < 16; lk = lk + 1) ln_r[8*lk +: 8] <= mem[{mem_addr[23:4], 4'd0} + lk]; end
    ack_r <= 1; lat = -1;
  end
  if (mem_req && addr[15:8] == 8'h9F) bad_mem = bad_mem + 1;   // IO must never reach the memory
end
// dummy device: counts strobes (exactly one per CPU access)
integer nwr = 0, nrd = 0, nwr_all = 0, nrd_all = 0;
always @(posedge clk) begin
  if (io_wr) begin nwr_all = nwr_all + 1; if (vera_cs && io_addr == 5'h00) begin dev <= io_wdata; nwr = nwr + 1; end end
  if (io_rd) begin nrd_all = nrd_all + 1; if (vera_cs && io_addr == 5'h00) nrd = nrd + 1; end
end

// tiny assembler: program at $C000 of ROM bank 0 (mem offset = a - $C000)
integer pc;
task e(input [7:0] b); begin mem[pc] = b; pc = pc + 1; end endtask
task lda_i(input [7:0] v); begin e(8'hA9); e(v); end endtask
task sta_a(input [15:0] a); begin e(8'h8D); e(a[7:0]); e(a[15:8]); end endtask
task lda_a(input [15:0] a); begin e(8'hAD); e(a[7:0]); e(a[15:8]); end endtask
task chk(input [7:0] v);   // CMP #v; BEQ +3; JMP FAIL($C800)
  begin e(8'hC9); e(v); e(8'hF0); e(8'h03); e(8'h4C); e(8'h00); e(8'hC8); end endtask
task program; integer i; begin
  for (i = 0; i < 65536; i = i + 1) mem[i] = 8'hEA;
  mem[16'h3FFC] = 8'h00; mem[16'h3FFD] = 8'hC0;                                  // reset vector -> $C000
  mem[16'h0800] = 8'h4C; mem[16'h0801] = 8'h00; mem[16'h0802] = 8'hC8;           // FAIL: JMP $C800
  mem[16'h0900] = 8'h4C; mem[16'h0901] = 8'h00; mem[16'h0902] = 8'hC9;           // PASS: JMP $C900
  mem[16'h0700] = 8'hB0;                                                         // ROM bank 0 $C700 = $B0
  mem[19'h4700] = 8'hB1;                                                         // ROM bank 1 $C700 = $B1
  pc = 0;
  lda_i(1); sta_a(16'h0000);               // RAM bank = 1
  lda_a(16'h0000); chk(1);                 // reads back
  lda_i(8'h11); sta_a(16'hA000);           // bank1[$A000] = $11
  lda_i(2); sta_a(16'h0000);               // RAM bank = 2
  lda_i(8'h22); sta_a(16'hA000);           // bank2[$A000] = $22
  lda_a(16'hA000); chk(8'h22);
  lda_i(1); sta_a(16'h0000);
  lda_a(16'hA000); chk(8'h11);             // banks differ
  lda_i(8'h7F); sta_a(16'h0010); lda_a(16'h0010); chk(8'h7F);   // low RAM
  lda_i(1); sta_a(16'h0001);               // ROM bank = 1: next fetch comes from bank 1 at this same address:
  // bank 1 holds (at this address): LDA $C700; STA $0020; LDA #0; STA $0001  (10 bytes)
  begin : b1
    integer q; q = pc;
    pc = 19'h4000 + q;
    lda_a(16'hC700); e(8'h85); e(8'h20); lda_i(0); sta_a(16'h0001);
    pc = q + 10;
  end
  lda_a(16'h0001); chk(0);                 // ROM bank back to 0
  e(8'hA5); e(8'h20); chk(8'hB1);          // LDA $20: value read from bank 1
  lda_i(8'h55); sta_a(16'hC700);           // write to ROM space
  lda_a(16'hC700); chk(8'hB0);             // unchanged
  lda_i(8'hA5); sta_a(16'h9F20);           // IO device
  lda_a(16'h9F20); chk(8'hA5);
  lda_a(16'h9F50); chk(8'h9F);             // open bus
  e(8'h4C); e(8'h00); e(8'hC9);            // JMP PASS
end endtask

// high RAM size: banks wrap at 64/128/256 (rsz 0/1/2/3); markers in banks 0,64,128,63,255,127,191 read back through the CPU against a model
reg [7:0] mdl [0:255]; integer nb, bk, mxb;
reg [7:0] bl [0:6]; reg [7:0] vl [0:6];
task program2(input [1:0] sz); integer i, j; begin
  for (i = 0; i < 65536; i = i + 1) mem[i] = 8'hEA;
  mem[16'h3FFC] = 8'h00; mem[16'h3FFD] = 8'hC0; mem[16'h0800] = 8'h4C; mem[16'h0801] = 8'h00; mem[16'h0802] = 8'hC8;
  mem[16'h0900] = 8'h4C; mem[16'h0901] = 8'h00; mem[16'h0902] = 8'hC9;
  mxb = (sz == 0) ? 64 : (sz == 1) ? 128 : 256;
  bl[0] = 0; bl[1] = 64; bl[2] = 128; bl[3] = 63; bl[4] = 255; bl[5] = 127; bl[6] = 191;
  for (i = 0; i < 256; i = i + 1) mdl[i] = 8'h00;
  pc = 0;
  for (i = 0; i < 7; i = i + 1) begin
    vl[i] = 8'h30 + i; mdl[bl[i] % mxb] = vl[i];
    lda_i(bl[i]); sta_a(16'h0000); lda_i(vl[i]); sta_a(16'hA000);
  end
  for (i = 0; i < 7; i = i + 1) begin
    lda_i(bl[i]); sta_a(16'h0000); lda_a(16'hA000); chk(mdl[bl[i] % mxb]);
    lda_a(16'h0000); chk(bl[i]);                // the register itself keeps all 8 bits
  end
  e(8'h4C); e(8'h00); e(8'hC9);
end endtask
integer errs = 0, t;
task run2(input [1:0] sz); begin
  program2(sz); rsz = sz; cpu_sel = 0; speed = 1; reset = 1; repeat (10) @(posedge clk); reset = 0;
  t = 0;
  while (t < 40000 && !(addr[15:8] == 8'hC9 || addr[15:8] == 8'hC8)) begin @(posedge clk); t = t + 1; end
  repeat (20) @(posedge clk);
  if (addr[15:8] != 8'hC9) begin errs = errs + 1; $display("FAIL ram_size=%0d addr=%h t=%0d", sz, addr, t); end
  else $display("ok   ram_size=%0d (%0d banks) wrap/limit", sz, mxb);
end endtask

// program3: fills/verifies low RAM through L0 and the cache (write then read back at once, 3 passes), zero page + stack RAM, JSR/RTS, then 16 reads and 16 writes of
// the dummy device ($9F20), which must be counted EXACTLY (one strobe per CPU access whatever the NCO rate).
integer l1, l2, l3, l4, l5, l6;
task bne_to(input integer tgt); begin e(8'hD0); e(tgt - (pc + 1)); end endtask
task chk_abx(input [15:0] a); begin e(8'hDD); e(a[7:0]); e(a[15:8]); e(8'hF0); e(8'h03); e(8'h4C); e(8'h00); e(8'hC8); end endtask   // CMP a,X; BEQ +3; JMP FAIL
task program3; integer i; begin
  for (i = 0; i < 65536; i = i + 1) mem[i] = 8'hEA;
  mem[16'h3FFC] = 8'h00; mem[16'h3FFD] = 8'hC0; mem[16'h0800] = 8'h4C; mem[16'h0801] = 8'h00; mem[16'h0802] = 8'hC8;
  mem[16'h0900] = 8'h4C; mem[16'h0901] = 8'h00; mem[16'h0902] = 8'hC9;
  mem[16'h0A00] = 8'hE8; mem[16'h0A01] = 8'h60;                              // sub at $CA00: INX; RTS
  pc = 0;
  e(8'hA2); e(8'hFF); e(8'h9A);                                              // LDX #$FF; TXS
  e(8'hA2); e(8'h00); l1 = pc; e(8'h8A); e(8'h49); e(8'hA7); e(8'h9D); e(8'h00); e(8'h04); e(8'hE8); bne_to(l1);   // fill $0400+X = X^$A7
  e(8'hA2); e(8'h00); l2 = pc; e(8'h8A); e(8'h49); e(8'hA7); chk_abx(16'h0400); e(8'hE8); bne_to(l2);               // verify
  e(8'hA2); e(8'h00); l3 = pc; e(8'h8A); e(8'h9D); e(8'h00); e(8'h04); e(8'hBD); e(8'h00); e(8'h04); e(8'h9D); e(8'h00); e(8'h05); e(8'hE8); bne_to(l3);   // $0400+X = X; $0500+X = $0400+X
  e(8'hA2); e(8'h00); l4 = pc; e(8'h8A); chk_abx(16'h0500); chk_abx(16'h0400); e(8'hE8); bne_to(l4);
  lda_i(8'h3C); sta_a(16'h0003); sta_a(16'h01F0); lda_a(16'h0003); chk(8'h3C); lda_a(16'h01F0); chk(8'h3C);
  lda_i(8'h77); e(8'h48); lda_i(8'h00); e(8'h68); chk(8'h77);                // PHA; ...; PLA
  e(8'hA2); e(8'h10); e(8'h20); e(8'h00); e(8'hCA); e(8'hE0); e(8'h11); e(8'hF0); e(8'h03); e(8'h4C); e(8'h00); e(8'hC8);     // LDX #16; JSR $CA00 (INX); CPX #17; BEQ +3; JMP FAIL
  e(8'hA2); e(8'h10); l5 = pc; e(8'h8A); sta_a(16'h9F20); e(8'hCA); bne_to(l5);        // 16 writes of $9F20 (X = 16..1)
  e(8'hA2); e(8'h10); l6 = pc; lda_a(16'h9F20); e(8'hCA); bne_to(l6);                  // 16 reads
  e(8'h4C); e(8'h00); e(8'hC9);
end endtask
task run3(input sel, input [1:0] spd); begin
  program3; nwr = 0; nrd = 0; nwr_all = 0; nrd_all = 0; bad_mem = 0; dev = 0;
  cpu_sel = sel; speed = spd; reset = 1; repeat (10) @(posedge clk); reset = 0;
  t = 0;
  while (t < 200000 && !(addr[15:8] == 8'hC9 || addr[15:8] == 8'hC8)) begin @(posedge clk); t = t + 1; end
  repeat (20) @(posedge clk);
  if (addr[15:8] != 8'hC9 || nwr != 16 || nrd != 16 || nwr_all != 16 || nrd_all != 16 || bad_mem != 0) begin
    errs = errs + 1;
    $display("FAIL prog3 sel=%0d spd=%0d addr=%h t=%0d nwr=%0d/%0d nrd=%0d/%0d bad_mem=%0d", sel, spd, addr, t, nwr, nwr_all, nrd, nrd_all, bad_mem);
  end else $display("ok   prog3 sel=%0d spd=%0d: RAM/ZP/stack/JSR ok, 16 wr + 16 rd strobes exact, %0d clk, dev_cyc=%0d", sel, spd, t, dev_cyc);
end endtask
task run(input sel, input [1:0] spd); begin
   program; nwr = 0; nrd = 0; nwr_all = 0; nrd_all = 0; bad_mem = 0; dev = 0;
  cpu_sel = sel; speed = spd; reset = 1; repeat (10) @(posedge clk); reset = 0;
  t = 0;
  while (t < 20000 && !(addr[15:8] == 8'hC9 || addr[15:8] == 8'hC8)) begin @(posedge clk); t = t + 1; end
  repeat (20) @(posedge clk);
  if (addr[15:8] != 8'hC9 || nwr != 1 || nrd != 1 || nwr_all != 1 || nrd_all != 2 || bad_mem != 0) begin
    errs = errs + 1;
    $display("FAIL sel=%0d spd=%0d addr=%h t=%0d nwr=%0d/%0d nrd=%0d/%0d bad_mem=%0d", sel, spd, addr, t, nwr, nwr_all, nrd, nrd_all, bad_mem);
  end else $display("ok   sel=%0d spd=%0d reached PASS after %0d clk, dev_cyc=%0d", sel, spd, t, dev_cyc);
end endtask
initial begin 
  run(0, 0); run(0, 1); run(0, 2); run(1, 0); run(1, 1); run(1, 2);
  run3(0, 0); run3(0, 1); run3(0, 2); run3(1, 0); run3(1, 1); run3(1, 2);
  run2(0); run2(1); run2(2); run2(3);
  if (errs == 0) $display("PASS"); else $display("FAIL (%0d)", errs);
  $finish;
end
endmodule
