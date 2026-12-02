`timescale 1ns/1ps
// Sprite bench through vera_x16's CPU port. Checks sprite pixels of A) 64x64 8bpp image above 64 KB,
// B) 32x32 4bpp with palette offsets, E) 16x16 8bpp h+v flip. C) 40 x 16-wide + 8 x 64x64 sprites share lines:
// output is written to $DUMP (frame dump) so two VRAM configurations can be compared bit for bit.
module tb_vera_sprites;
    reg clk = 0; always #20 clk = ~clk;
    reg [4:0] addr = 0; reg [7:0] wdata = 0; reg wr = 0, rd = 0;
    wire [7:0] rdata; wire irq_n;
    wire [3:0] r, g, b; wire hsync, vsync, de, line_start, frame_start;
    wire signed [15:0] al, ar; wire astrobe; wire sck, mosi, ssel;
    vera_x16 #(.PALETTE_INIT("../rtl/src/vera/palette_ram.mem")) dut(
        .clk(clk), .rst_in(1'b0), .addr(addr), .wdata(wdata), .wr(wr), .rd(rd),
        .rdata(rdata), .irq_n(irq_n), .r(r), .g(g), .b(b), .hsync(hsync), .vsync(vsync),
        .de(de), .line_start(line_start), .frame_start(frame_start),
        .audio_l(al), .audio_r(ar), .audio_strobe(astrobe),
        .spi_sck(sck), .spi_mosi(mosi), .spi_miso(1'b1), .spi_ssel_n_sd(ssel));

    integer fails = 0;
    task cpu_wr(input [4:0] a, input [7:0] d);
        begin @(posedge clk); addr <= a; wdata <= d; wr <= 1; @(posedge clk); wr <= 0; repeat (3) @(posedge clk); end
    endtask
    task setaddr(input [16:0] a, input [3:0] incr);
        begin cpu_wr(0, a[7:0]); cpu_wr(1, a[15:8]); cpu_wr(2, {incr, 3'b0, a[16]}); end
    endtask
    task spr(input integer n, input [16:0] img, input mode, input integer x, input integer y,
             input [3:0] z_hv, input [3:0] paloff, input [1:0] w, input [1:0] h);
        begin
            setaddr(17'h1FC00 + n*8, 4'd1);
            cpu_wr(3, img[12:5]); cpu_wr(3, {mode, 3'b0, img[16:13]}); cpu_wr(3, x[7:0]); cpu_wr(3, {6'b0, x[9:8]});
            cpu_wr(3, y[7:0]); cpu_wr(3, {6'b0, y[9:8]}); cpu_wr(3, {4'b0, z_hv}); cpu_wr(3, {h, w, paloff});
        end
    endtask

    reg [7:0] rv;
    task cpu_rd(input [4:0] a);
        begin @(posedge clk); addr <= a; rd <= 1; @(posedge clk); rd <= 0; @(posedge clk); @(posedge clk); rv = rdata; repeat (7) @(posedge clk); end
    endtask
    reg [3:0] fr [0:640*480-1], fg [0:640*480-1], fb [0:640*480-1];
    integer px = 0, frames_seen = 0; reg capturing = 0;
    always @(posedge clk) begin
        if (frame_start) begin px = 0; frames_seen = frames_seen + 1; capturing = 1; end
        if (de && capturing && px < 640*480) begin fr[px]=r; fg[px]=g; fb[px]=b; px = px + 1; end
    end
    // palette: idx 0 black, else R=F G=i[7:4] B=i[3:0]
    task chk(input [255:0] name, input integer x, input integer y, input [7:0] idx);
        reg [11:0] e;
        begin
            e = (idx == 0) ? 12'h000 : {4'hF, idx[7:4], idx[3:0]};
            if ({fr[y*640+x], fg[y*640+x], fb[y*640+x]} !== e) begin
                fails = fails + 1;
                if (fails < 20) $display("FAIL %0s (%0d,%0d): got %h exp %h", name, x, y, {fr[y*640+x], fg[y*640+x], fb[y*640+x]}, e);
            end
        end
    endtask

    task chk8(input [255:0] name, input [7:0] got, input [7:0] e);
        if (got !== e) begin fails = fails + 1; $display("FAIL %0s: got %h exp %h", name, got, e); end
    endtask
    integer i, j, k, n, f0, cnt, fd, nz, line_nz;
    reg [7:0] v; reg [3:0] nb;
    function [7:0] pA(input integer x, input integer y); pA = ((x + y*7) % 250) + 1; endfunction
    function [3:0] pB(input integer x, input integer y); pB = (x + y) % 16; endfunction
    function [3:0] pF4(input integer x, input integer y); pF4 = (x + 2*y) % 16; endfunction
    function [7:0] pE(input integer x, input integer y); pE = ((x*16 + y) % 255) + 1; endfunction

    initial begin
        repeat (200) @(posedge clk);
        setaddr(17'h1FA00, 4'd1);
        for (i = 0; i < 256; i = i + 1) begin
            cpu_wr(3, i == 0 ? 8'h00 : i[7:0]);   // G,B
            cpu_wr(3, i == 0 ? 8'h00 : 8'h0F);    // R
        end
        // A: image at 0x10000, 64x64 8bpp
        setaddr(17'h10000, 4'd1);
        for (j = 0; j < 64; j = j + 1) for (i = 0; i < 64; i = i + 1) cpu_wr(3, pA(i, j));
        // B: image at 0x12000, 32x32 4bpp
        setaddr(17'h12000, 4'd1);
        for (j = 0; j < 32; j = j + 1) for (i = 0; i < 16; i = i + 1) cpu_wr(3, {pB(2*i, j), pB(2*i+1, j)});
        // E: image at 0x13000, 16x16 8bpp
        setaddr(17'h13000, 4'd1);
        for (j = 0; j < 16; j = j + 1) for (i = 0; i < 16; i = i + 1) cpu_wr(3, pE(i, j));
        // C: image at 0x14000 (reuse pattern A rows, 64x64) used by 16-wide (first 16 px of a 16x16 view) and 64x64 sprites
        setaddr(17'h14000, 4'd1);
        for (j = 0; j < 64; j = j + 1) for (i = 0; i < 64; i = i + 1) cpu_wr(3, pA(i, j) ^ 8'h55 | 8'h01);

        spr(0, 17'h10000, 1, 10, 10, 4'b1000, 0, 2'd3, 2'd3);             // z=2
        for (k = 0; k < 4; k = k + 1) spr(1 + k, 17'h12000, 0, 100 + 40*k, 100, 4'b0100, k + 1, 2'd2, 2'd2); // z=1
        spr(5, 17'h13000, 1, 300, 200, 4'b1011, 0, 2'd1, 2'd1);           // z=2 hflip+vflip
        for (k = 0; k < 40; k = k + 1) spr(6 + k, 17'h14000, 1, 8 + 15*k, 300, 4'b1100, 0, 2'd1, 2'd1);   // z=3
        for (k = 0; k < 8; k = k + 1)  spr(46 + k, 17'h14000, 1, 20 + 70*k, 304, 4'b1100, 0, 2'd3, 2'd3);
        // F: high sprite indexes, images at 0x1F000..0x1F800 (just under the I/O window), z=1 under layer 1
        setaddr(17'h1F000, 4'd1); for (j = 0; j < 8; j = j + 1) for (i = 0; i < 8; i = i + 1) cpu_wr(3, i*8 + j + 1);
        setaddr(17'h1F400, 4'd1); for (j = 0; j < 16; j = j + 1) for (i = 0; i < 8; i = i + 1) cpu_wr(3, {pF4(2*i, j), pF4(2*i+1, j)});
        setaddr(17'h1F800, 4'd1); for (j = 0; j < 8; j = j + 1) for (i = 0; i < 4; i = i + 1) cpu_wr(3, {pF4(2*i, j), pF4(2*i+1, j)});
        spr(127, 17'h1F000, 1, 500, 400, 4'b1100, 0, 2'd0, 2'd0);
        spr(100, 17'h1F400, 0, 520, 400, 4'b1100, 5, 2'd1, 2'd1);
        spr(64,  17'h1F800, 0, 560, 400, 4'b1100, 9, 2'd0, 2'd0);
        spr(90,  17'h1F000, 1, 4, 0, 4'b0100, 0, 2'd0, 2'd0);   // z=1: below layer 1
        // layer 1: 1bpp tile map at 0, tile 1 at map(0,0), tiles at 0x0800
        setaddr(17'h00000, 4'd1); cpu_wr(3, 8'h01); cpu_wr(3, 8'h21);
        setaddr(17'h00808, 4'd1); cpu_wr(3, 8'hFF); for (i = 0; i < 7; i = i + 1) cpu_wr(3, 8'h80);
        cpu_wr(8'h14, 8'h00); cpu_wr(8'h15, 8'h00); cpu_wr(8'h16, 8'h04);
        // G: FX cache fill + (transparent) cache write into the upper 64 KB (blit of a picture)
        setaddr(17'h18000, 4'd1); cpu_wr(3, 8'hA1); cpu_wr(3, 8'h00); cpu_wr(3, 8'hC3); cpu_wr(3, 8'h00);
        setaddr(17'h18010, 4'd1); cpu_wr(3, 8'h11); cpu_wr(3, 8'h22); cpu_wr(3, 8'h33); cpu_wr(3, 8'h44);  // dst for transparent
        cpu_wr(5, 8'h04);                       // DCSEL=2
        cpu_wr(9, 8'h20);                       // FX_CTRL: cache fill
        setaddr(17'h18000, 4'd1);
        cpu_rd(3); cpu_rd(3); cpu_rd(3); cpu_rd(3);   // fills cache bytes 0..3 (auto cycle)
        cpu_wr(9, 8'hC0);                       // transparent + cache write
        setaddr(17'h18010, 4'd0); cpu_wr(3, 8'h00);   // 4 byte write, mask 0, transparent: A1 . C3 .
        cpu_wr(9, 8'h40);                       // cache write, opaque
        setaddr(17'h18020, 4'd0); cpu_wr(3, 8'h00);
        cpu_wr(9, 8'h00); cpu_wr(5, 8'h00);
        setaddr(17'h18010, 4'd1); cpu_rd(3); chk8("G t0", rv, 8'hA1); cpu_rd(3); chk8("G t1", rv, 8'h22); cpu_rd(3); chk8("G t2", rv, 8'hC3); cpu_rd(3); chk8("G t3", rv, 8'h44);
        setaddr(17'h18020, 4'd1); cpu_rd(3); chk8("G o0", rv, 8'hA1); cpu_rd(3); chk8("G o1", rv, 8'h00); cpu_rd(3); chk8("G o2", rv, 8'hC3); cpu_rd(3); chk8("G o3", rv, 8'h00);
        cpu_wr(9, 8'h60);   // DC_VIDEO: sprites + layer 1
        f0 = frames_seen;
        while (frames_seen < f0 + 3) @(posedge clk);
        wait (px == 640*480); repeat (4) @(posedge clk);

        for (j = 0; j < 64; j = j + 1) for (i = 0; i < 64; i = i + 1) chk("A", 10 + i, 10 + j, pA(i, j));
        for (k = 0; k < 4; k = k + 1) for (j = 0; j < 32; j = j + 1) for (i = 0; i < 32; i = i + 1) begin
            nb = pB(i, j); v = (nb == 0) ? 8'h00 : {k[3:0] + 4'd1, nb}; chk("B", 100 + 40*k + i, 100 + j, v);
        end
        for (j = 0; j < 16; j = j + 1) for (i = 0; i < 16; i = i + 1) chk("E", 300 + i, 200 + j, pE(15 - i, 15 - j));
        for (j = 0; j < 8; j = j + 1) for (i = 0; i < 8; i = i + 1) chk("F127", 500 + i, 400 + j, i*8 + j + 1);
        for (j = 0; j < 16; j = j + 1) for (i = 0; i < 16; i = i + 1) begin nb = pF4(i, j); chk("F100", 520 + i, 400 + j, nb == 0 ? 8'h00 : {4'd5, nb}); end
        for (j = 0; j < 8; j = j + 1) for (i = 0; i < 8; i = i + 1) begin nb = pF4(i, j); chk("F64", 560 + i, 400 + j, nb == 0 ? 8'h00 : {4'd9, nb}); end
        // z=1 sprite 90 at (4,4) 8x8: layer-1 tile (colors 1/2 -> R=F,G=0,B=1/2) wins on x<8,y<8, sprite elsewhere
        for (j = 0; j < 8; j = j + 1) for (i = 0; i < 8; i = i + 1) begin
            if (4 + i < 8) chk("F90tile", 4 + i, j, (j == 0 || (4 + i) == 0) ? 8'h01 : 8'h02);
            else chk("F90", 4 + i, j, i*8 + j + 1);
        end
        // C: report which sprites made it onto line 310 (non-black pixel count) and dump the frame
        nz = 0; for (i = 0; i < 640; i = i + 1) if (fr[310*640+i] | fg[310*640+i] | fb[310*640+i]) nz = nz + 1;
        $display("C: line 310 non-black px = %0d", nz);
        fd = $fopen("/tmp/spr_frame.txt", "w");
        for (i = 0; i < 640*480; i = i + 1) if (fr[i] | fg[i] | fb[i]) $fdisplay(fd, "%0d %h%h%h", i, fr[i], fg[i], fb[i]);
        $fclose(fd);
        if (fails == 0) $display("PASS tb_vera_sprites"); else $display("FAIL tb_vera_sprites (%0d)", fails);
        $finish;
    end
    initial begin #400_000_000; $display("FAIL timeout"); $finish; end
endmodule
