// audio bench: (1) audio_x16 idle = exactly 0, PSG square tone: frequency and amplitude; (2) jt51 key-on (CON=7, one carrier, TL=0):
// frequency, symmetric sign, idle = 0 before and after key-off; (3) the machine's mix ((va + ym) >>> 1) keeps both.
`timescale 1ns / 1ps
module tb_audio;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1;
    reg [5:0] aa = 0; reg [7:0] ad = 0; reg aw = 0;
    wire signed [15:0] al, ar; wire astb;
    audio_x16 a(.rst(rst), .clk(clk), .attr_addr(aa), .attr_wrdata(ad), .attr_write(aw), .sample_rate(8'd0), .mode_stereo(1'b0), .mode_16bit(1'b0),
        .volume(4'd15), .fifo_reset(1'b0), .fifo_wrdata(8'd0), .fifo_write(1'b0), .fifo_full(), .fifo_almost_empty(), .fifo_empty(), .left(al), .right(ar), .strobe(astb));
    // jt51 at 3.579545 MHz enable (7 clk ~ 3.5714 MHz here; the frequency check is scaled by the exact ratio)
    reg [2:0] c7 = 0; reg half = 0; always @(posedge clk) begin c7 <= (c7 == 6) ? 0 : c7 + 1; end
    wire cen = (c7 == 0); always @(posedge clk) if (cen) half <= ~half; wire cen_p1 = cen & half;
    reg cs_n = 1, wr_n = 1, a0 = 0; reg [7:0] din = 0; wire signed [15:0] yl, yr; wire ysmp;
    reg rst_ym = 1;
    jt51 ym(.rst(rst_ym), .clk(clk), .cen(cen), .cen_p1(cen_p1), .cs_n(cs_n), .wr_n(wr_n), .a0(a0), .din(din), .dout(), .ct1(), .ct2(), .irq_n(),
        .sample(ysmp), .left(yl), .right(yr), .xleft(), .xright());
    reg signed [15:0] ylq = 0, yrq = 0; always @(posedge clk) if (ysmp) begin ylq <= yl; yrq <= yr; end
    wire signed [16:0] sl = al + ylq;
    reg signed [15:0] ol = 0; always @(posedge clk) if (astb) ol <= sl >>> 1;

    task psgw(input [5:0] ad_, input [7:0] d); begin @(posedge clk); aa <= ad_; ad <= d; aw <= 1; @(posedge clk); aw <= 0; end endtask
    task ymw(input [7:0] reg_, input [7:0] d);
        begin
            @(posedge clk); a0 <= 0; din <= reg_; cs_n <= 0; wr_n <= 0; repeat (8) @(posedge clk); cs_n <= 1; wr_n <= 1; repeat (200) @(posedge clk);
            a0 <= 1; din <= d; cs_n <= 0; wr_n <= 0; repeat (8) @(posedge clk); cs_n <= 1; wr_n <= 1; repeat (200) @(posedge clk);
        end
    endtask
    // statistics over the strobe stream
    integer n, mn, mx, zc, nz; reg signed [15:0] prev; real fr;
    task stat_psg(input integer cnt); integer i; begin
        n = 0; mn = 32767; mx = -32768; zc = 0; nz = 0; prev = 0;
        repeat (cnt) begin @(posedge astb); @(posedge clk); @(posedge clk);
            if (al < mn) mn = al; if (al > mx) mx = al; if (al != 0) nz = nz + 1;
            if (prev < 0 && al >= 0) zc = zc + 1; prev = al; n = n + 1; end
    end endtask
    integer ym_n, ymn, ymx, ymz, ymnz; reg signed [15:0] yp;
    task stat_ym(input integer cnt); begin
        ymn = 32767; ymx = -32768; ymz = 0; ymnz = 0; yp = 0; ym_n = 0;
        repeat (cnt) begin @(posedge ysmp); @(posedge clk); @(posedge clk);
            if (yl < ymn) ymn = yl; if (yl > ymx) ymx = yl; if (yl != 0) ymnz = ymnz + 1;
            if (yp < 0 && yl >= 0) ymz = ymz + 1; yp = yl; ym_n = ym_n + 1; end
    end endtask
    integer t0 = 0, tper = 0; always @(posedge clk) begin t0 <= t0 + 1; if (ysmp) begin tper <= t0; t0 <= 0; end end
    integer fails = 0;
    task chk(input [255:0] nm, input ok); if (!ok) begin fails = fails + 1; $display("FAIL %0s", nm); end else $display("ok   %0s", nm); endtask
    integer i;
    initial begin
        repeat (20) @(posedge clk); rst <= 0;
        repeat (3000) @(posedge clk); rst_ym <= 0; repeat (100) @(posedge clk);
        // ---- idle
        stat_psg(300); $display("idle psg: min %0d max %0d nonzero %0d", mn, mx, nz); chk("psg idle exactly 0", nz == 0);
        stat_ym(100);  $display("idle ym : min %0d max %0d nonzero %0d", ymn, ymx, ymnz); chk("ym idle exactly 0", ymnz == 0);
        chk("mix idle exactly 0", ol == 0);
        // ---- PSG: channel 0, freq 2684 (-> 1000 Hz), vol 63, L on, pulse pw 63
        psgw(0, 8'h7C); psgw(1, 8'h0A); psgw(2, 8'h7F); psgw(3, 8'h3F);
        repeat (2000) @(posedge clk);
        stat_psg(4883);   // 100 ms
        fr = zc / (n / 48828.125);
        $display("psg tone: min %0d max %0d zero-cross rate %f Hz (expect 1000, +-2044 after /2 = +-1022)", mn, mx, fr);
        chk("psg freq 1000 Hz +-2%", fr > 980.0 && fr < 1020.0);
        chk("psg amplitude 1022 (square, upstream -32..+31 asymmetry, +-5%)", mx > 970 && mx < 1030 && mn < -970 && mn > -1070);
        // channel off again -> exactly 0
        psgw(2, 8'h3F); repeat (3000) @(posedge clk);
        stat_psg(200); chk("psg back to exactly 0 when channel L/R off", nz == 0);
        // ---- YM: ch0 RL=3 FB=0 CON=7, op M1 (reg offset 0) MUL=1 TL=0 AR=31 D1R=0 D1L=0 RR=15, KC=0x4A (A4 = 440 Hz), KF=0; other ops TL=127
        ymw(8'h20, 8'hC7); ymw(8'h28, 8'h4A); ymw(8'h30, 8'h00);
        ymw(8'h40, 8'h01); ymw(8'h60, 8'h00); ymw(8'h80, 8'h1F); ymw(8'hA0, 8'h00); ymw(8'hC0, 8'h00); ymw(8'hE0, 8'h0F);
        ymw(8'h48, 8'h01); ymw(8'h68, 8'h7F); ymw(8'h50, 8'h01); ymw(8'h70, 8'h7F); ymw(8'h58, 8'h01); ymw(8'h78, 8'h7F);
        ymw(8'h08, 8'h78); repeat (20000) @(posedge clk);   // KON all 4 ops of ch0
        stat_ym(5590);   // 100 ms at 55.9 kHz
        fr = ymz / (ym_n / 55930.0);
        $display("ym sample period %0d clk", tper); $display("ym tone: min %0d max %0d zero-cross rate %f Hz (expect ~220)", ymn, ymx, fr);
        chk("ym tone present, |peak| > 2000", ymx > 2000 && ymn < -2000);
        chk("ym sign symmetric (+-10%)", (ymx + ymn) < (ymx / 10) && (ymx + ymn) > -(ymx / 10));
        chk("ym freq 220 Hz (KC=0x4A, MUL=1: jt51 octave numbering; periodic, +-3%)", fr > 213.0 && fr < 227.0);
        // mix: both audio paths present
        psgw(2, 8'h7F); repeat (4000) @(posedge clk);
        begin : mixchk integer mm, nn; mm = -32768; nn = 32767;
            repeat (3000) begin @(posedge astb); @(posedge clk); @(posedge clk); @(posedge clk); if (ol > mm) mm = ol; if (ol < nn) nn = ol; end
            $display("mix: min %0d max %0d", nn, mm); chk("mix within 16 bit, both present", mm > 1500 && nn < -1500); end
        // key off -> release -> exactly 0
        ymw(8'h08, 8'h00); psgw(2, 8'h3F); repeat (800000) @(posedge clk);
        stat_ym(200); $display("after key-off ym: min %0d max %0d", ymn, ymx); chk("ym back to exactly 0 after key off", ymnz == 0);
        $display(fails == 0 ? "ALL PASS" : "FAILED %0d", fails); $finish;
    end
endmodule
