`timescale 1ns/1ps
// tb_vera_gap: how close together may CPU accesses to vera_x16 be? Direct drive with a fixed spacing G clk (strobe to strobe) + jitter, random mixes of
// ADDR/DATA0/DATA1/CTRL writes and reads (both ports, re-addressing, STA/STA runs), checked against an ideal VERA model (instant increment/fetch):
// every value read and, at the end of each run, all 128 KB of VRAM. Result (vera_x16 as of x16-18mhz): VRAM correct at every spacing >= 2; reads correct from
// spacing 3 (DATA0 is valid 4 clk after a write/read, a read strobe sooner returns the previous prefetch). The CPU+bus path never gets closer than 4 clk
// to a DATA access (tb_x16_vstress measures it), so this margin is what the 10 MHz and Fast settings run on.
`timescale 1ns/1ps
module tb_vera_gap;
reg clk = 0; always #20 clk = ~clk;
reg [4:0] addr = 0; reg [7:0] wdata = 0; reg wr = 0, rd = 0;
wire [7:0] rdata; wire irq_n; wire [3:0] r,g,b; wire hs,vs,de,ls,fs; wire signed [15:0] al,ar; wire ast; wire sck,mosi,ssel;
vera_x16 #(.PALETTE_INIT("../rtl/src/vera/palette_ram.mem")) dut(.clk(clk),.rst_in(1'b0),.addr(addr),.wdata(wdata),.wr(wr),.rd(rd),.rdata(rdata),.irq_n(irq_n),.r(r),.g(g),.b(b),.hsync(hs),.vsync(vs),.de(de),.line_start(ls),.frame_start(fs),.audio_l(al),.audio_r(ar),.audio_strobe(ast),.spi_sck(sck),.spi_mosi(mosi),.spi_miso(1'b1),.spi_ssel_n_sd(ssel));
integer G, J, rs = 7, nrb, nvb, ops;
function integer rnd(input integer m); integer t; begin t = $random(rs); if (t < 0) t = -t; rnd = t % m; end endfunction
reg [7:0] mv [0:131071]; reg [16:0] ma0, ma1; reg [7:0] mh0, mh1; reg msel;
function [16:0] stepv(input [3:0] ic); case (ic) 0: stepv=0; 1: stepv=1; 2: stepv=2; 3: stepv=4; 4: stepv=8; 5: stepv=16; 6: stepv=32; default: stepv=64; endcase endfunction
function [7:0] vb(input [16:0] a); reg [3:0] lo,hi; begin
 case (a[1:0]) 0: begin lo=dut.vram_if.main_ram.lane[0].mem[a[16:2]]; hi=dut.vram_if.main_ram.lane[1].mem[a[16:2]]; end
 1: begin lo=dut.vram_if.main_ram.lane[2].mem[a[16:2]]; hi=dut.vram_if.main_ram.lane[3].mem[a[16:2]]; end
 2: begin lo=dut.vram_if.main_ram.lane[4].mem[a[16:2]]; hi=dut.vram_if.main_ram.lane[5].mem[a[16:2]]; end
 default: begin lo=dut.vram_if.main_ram.lane[6].mem[a[16:2]]; hi=dut.vram_if.main_ram.lane[7].mem[a[16:2]]; end endcase vb={hi,lo}; end endfunction
task gapw; integer q; begin q = G + (J ? rnd(J + 1) : 0); repeat (q - 1) @(posedge clk); end endtask
task W(input [4:0] a, input [7:0] d); begin @(posedge clk); addr <= a; wdata <= d; wr <= 1; @(posedge clk); wr <= 0;
  case (a) 0: if (msel) ma1[7:0]=d; else ma0[7:0]=d; 1: if (msel) ma1[15:8]=d; else ma0[15:8]=d;
   2: if (msel) begin mh1=d; ma1[16]=d[0]; end else begin mh0=d; ma0[16]=d[0]; end
   3: begin mv[ma0]=d; ma0=ma0+stepv(mh0[7:4]); end 4: begin mv[ma1]=d; ma1=ma1+stepv(mh1[7:4]); end
   5: msel = d[0]; endcase gapw; end endtask
reg [7:0] rv, ex;
task R(input [4:0] a); begin @(posedge clk); addr <= a; rd <= 1;
  case (a) 5: ex = {7'd0, msel}; 0: ex = msel ? ma1[7:0] : ma0[7:0]; 1: ex = msel ? ma1[15:8] : ma0[15:8]; 2: ex = msel ? mh1 : mh0;
   3: begin ex = mv[ma0]; ma0=ma0+stepv(mh0[7:4]); end 4: begin ex = mv[ma1]; ma1=ma1+stepv(mh1[7:4]); end endcase
  @(posedge clk); rd <= 0; @(posedge clk); rv = rdata; if (rv !== ex) begin nrb = nrb + 1;  end if (G > 1) repeat (G-2) @(posedge clk); if (J) repeat (rnd(J+1)) @(posedge clk); end endtask
task setp(input p, input [1:0] mode); reg [16:0] b; begin b = p ? 17'h11000 + rnd(17'h9000) : 17'h01000 + rnd(17'h9000);
  if (msel != p) W(5, p);
  if (mode == 0 || mode == 1) W(0, b[7:0]); if (mode == 0 || mode == 2) W(1, b[15:8]); if (mode == 0 || mode == 3) W(2, {4'd1 + rnd(3), 3'b0, b[16]}); end endtask
integer i, k, blk, fail = 0;
initial begin
  repeat (400) @(posedge clk);
  for (G = 2; G <= 8; G = G + 1) for (J = 0; J <= 2; J = J + 2) begin
    for (i = 0; i < 131072; i = i + 1) mv[i] = vb(i);
    msel = 0; W(5, 0); ma0 = 0; ma1 = 0; mh0 = 0; mh1 = 0; setp(0,0); setp(1,0); setp(0,0);
    nrb = 0;
    for (blk = 0; blk < 400; blk = blk + 1) begin
      case (rnd(8))
        0: begin setp(rnd(2), rnd(4)); W(3 + rnd(2), rnd(256)); end
        1: begin setp(0, 0); R(3); W(3, rnd(256)); R(3); end
        2, 3: for (k = 1 + rnd(8); k > 0; k = k - 1) begin W(3, rnd(256)); W(3, rnd(256)); end
        4: for (k = 1 + rnd(4); k > 0; k = k - 1) R(3 + rnd(2));
        5: begin W(3, rnd(256)); R(rnd(3)); W(rnd(2) ? 3 : 4, rnd(256)); end
        6: begin setp(1, 0); for (k = 1 + rnd(8); k > 0; k = k - 1) begin if (rnd(2)) W(4, rnd(256)); else R(4); if (rnd(3)==0) W(3, rnd(256)); end end
        7: begin W(5, rnd(2)); R(5); setp(msel, rnd(4)); R(3 + msel); end
      endcase
      if (blk % 4 == 3) begin if (msel) W(5,0); setp(0,0); W(5,1); setp(1,0); end
    end
    repeat (50) @(posedge clk);
    nvb = 0; for (i = 0; i < 131072; i = i + 1) if (vb(i) !== mv[i]) nvb = nvb + 1;
    $display("gap %0d jitter %0d: read errors %0d, VRAM errors %0d", G, J, nrb, nvb);
    if (G >= 3 && (nrb != 0 || nvb != 0)) fail = 1;
  end
  if (fail) $display("vgap FAIL: errors at a spacing of 3 clk or more");
  else $display("vgap PASS: no errors at a spacing >= 3 clk (spacing 2 may return a stale DATA read, see the table)");
  $finish;
end
endmodule
