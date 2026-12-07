// tb_vera_vid: does CPU traffic into VRAM disturb the picture? vera_x16 shows a static picture (L0 text + L1 8 bpp tiles, preloaded VRAM, scale 2x);
// frame 2 is the reference, from frame 3 on the bench writes DATA0 non-stop with a fixed strobe spacing +g=N clk into VRAM that is not displayed
// ($4000-$B000), and every frame must equal the reference pixel for pixel. Result (vera_x16 at x16-18mhz): clean at +g=4 and up (the CPU never gets
// closer than 5), 170000 pixels wrong at +g=3 (each DATA write uses two VRAM slots, the layer fetches starve). ~100 s for 3 frames: not in run_all.
`timescale 1ns/1ps
module tb_vera_vid;
reg clk = 0; always #20 clk = ~clk;
reg [4:0] addr = 0; reg [7:0] wdata = 0; reg wr = 0, rd = 0;
wire [7:0] rdata; wire irq_n; wire [3:0] r,g,b; wire hs,vs,de,ls,fs; wire signed [15:0] al,ar; wire ast; wire sck,mosi,ssel;
vera_x16 #(.PALETTE_INIT("../rtl/src/vera/palette_ram.mem")) dut(.clk(clk),.rst_in(1'b0),.addr(addr),.wdata(wdata),.wr(wr),.rd(rd),.rdata(rdata),.irq_n(irq_n),.r(r),.g(g),.b(b),.hsync(hs),.vsync(vs),.de(de),.line_start(ls),.frame_start(fs),.audio_l(al),.audio_r(ar),.audio_strobe(ast),.spi_sck(sck),.spi_mosi(mosi),.spi_miso(1'b1),.spi_ssel_n_sd(ssel));
integer G = 5, rs = 3, blast = 0;
initial begin if ($value$plusargs("g=%d", G)) ; end
function integer rnd(input integer m); integer t; begin t = $random(rs); if (t < 0) t = -t; rnd = t % m; end endfunction
task W(input [4:0] a, input [7:0] d); begin @(posedge clk); addr <= a; wdata <= d; wr <= 1; @(posedge clk); wr <= 0; repeat (G-1) @(posedge clk); end endtask
task Wq(input [4:0] a, input [7:0] d); begin @(posedge clk); addr <= a; wdata <= d; wr <= 1; @(posedge clk); wr <= 0; repeat (11) @(posedge clk); end endtask
task vwr(input [16:0] a, input [7:0] d); reg [14:0] w; begin w = a[16:2];
 case (a[1:0]) 0: begin dut.vram_if.main_ram.lane[0].mem[w] = d[3:0]; dut.vram_if.main_ram.lane[1].mem[w] = d[7:4]; end
 1: begin dut.vram_if.main_ram.lane[2].mem[w] = d[3:0]; dut.vram_if.main_ram.lane[3].mem[w] = d[7:4]; end
 2: begin dut.vram_if.main_ram.lane[4].mem[w] = d[3:0]; dut.vram_if.main_ram.lane[5].mem[w] = d[7:4]; end
 default: begin dut.vram_if.main_ram.lane[6].mem[w] = d[3:0]; dut.vram_if.main_ram.lane[7].mem[w] = d[7:4]; end endcase end endtask
// frame hash
reg [31:0] h = 0; integer frames = 0, npx = 0; reg [31:0] href; integer badpx = 0;
reg [11:0] refpix [0:640*480-1]; reg [11:0] curpix [0:640*480-1]; integer px = 0;
integer fi, nd, badframes = 0;
always @(posedge clk) begin
  if (fs) begin
    if (frames > 1) begin
      nd = 0; for (fi = 0; fi < 640*480; fi = fi + 1) if (curpix[fi] !== refpix[fi]) nd = nd + 1;
      if (frames == 2) begin for (fi = 0; fi < 640*480; fi = fi + 1) refpix[fi] = curpix[fi]; $display("frame %0d captured as reference (blast=%0d)", frames, blast); end
      else begin $display("frame %0d: %0d pixels differ from the reference (blast=%0d, %0d px)", frames, nd, blast, px); if (nd != 0) badframes = badframes + 1; end
    end
    frames = frames + 1; px = 0;
  end
  if (de && px < 640*480) begin curpix[px] = {r,g,b}; px = px + 1; end
end
integer i, k;
initial begin
  repeat (400) @(posedge clk);
  // preload: text map 0x1B000 (char, attr), font/tiles 0x1F000, hires tile data 0x00000
  for (i = 0; i < 4096; i = i + 2) begin vwr(17'h1B000 + i, rnd(256)); vwr(17'h1B000 + i + 1, rnd(256)); end
  for (i = 0; i < 2048; i = i + 1) vwr(17'h1F000 + i, rnd(256));
  for (i = 0; i < 16384; i = i + 1) vwr(17'h00000 + i, rnd(256));
  Wq(5, 0); Wq(9, 8'h31); Wq(10, 8'h40); Wq(11, 8'h40);       // video: vga + L0 + L1, scale 64 (=2x)
  Wq(5, 8'h02); Wq(9, 0); Wq(10, 8'hA0); Wq(11, 8'h00); Wq(12, 8'hF0); Wq(5, 0);   // dcsel 1: full width/height
  Wq(5, 0); Wq(8'h0D, 8'h18); Wq(8'h0E, 8'hD8); Wq(8'h0F, 8'hF8);
  Wq(8'h14, 8'h13); Wq(8'h15, 8'hD8); Wq(8'h16, 8'h00);
  Wq(5, 0);
  // run: wait for 2 frames quiet, then blast: STA DATA0 pairs into 0x10000.. (not displayed) with re-addressing every 200 writes
  wait (frames >= 3);
  blast = 1;
  while (frames < 5) begin   // frames 3 and 4 are compared
    W(0, 0); W(1, 8'h40 + rnd(8'h70)); W(2, 8'h10);
    for (k = 0; k < 200; k = k + 1) W(3, rnd(256));
  end
  if (badframes) $display("vvid FAIL g=%0d: %0d frame(s) differ from the reference", G, badframes);
  else $display("vvid PASS g=%0d: every frame equals the reference", G);
  $finish;
end
endmodule
