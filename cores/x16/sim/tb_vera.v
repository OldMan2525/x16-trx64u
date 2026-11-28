`timescale 1ns/1ps
module tb_vera;
    reg clk = 0; always #20 clk = ~clk;
    reg [4:0] addr = 0; reg [7:0] wdata = 0; reg wr = 0, rd = 0;
    wire [7:0] rdata; wire irq_n;
    wire [3:0] r, g, b; wire hsync, vsync, de, line_start, frame_start;
    wire signed [15:0] al, ar; wire astrobe;
    wire sck, mosi, ssel;

    vera_x16 #(.PALETTE_INIT("../rtl/src/vera/palette_ram.mem")) dut(
        .clk(clk), .rst_in(1'b0), .addr(addr), .wdata(wdata), .wr(wr), .rd(rd),
        .rdata(rdata), .irq_n(irq_n), .r(r), .g(g), .b(b), .hsync(hsync), .vsync(vsync),
        .de(de), .line_start(line_start), .frame_start(frame_start),
        .audio_l(al), .audio_r(ar), .audio_strobe(astrobe),
        .spi_sck(sck), .spi_mosi(mosi), .spi_miso(1'b1), .spi_ssel_n_sd(ssel));

    integer fails = 0;
    task check(input [255:0] name, input [31:0] got, input [31:0] exp);
        if (got !== exp) begin fails = fails + 1; $display("FAIL %0s: got %h exp %h", name, got, exp); end
    endtask

    // CPU-like accesses: 10 clk spacing (conservative vs 2.5 clk/cycle at 10 MHz)
    task cpu_wr(input [4:0] a, input [7:0] d);
        begin @(posedge clk); addr <= a; wdata <= d; wr <= 1; @(posedge clk); wr <= 0; repeat (9) @(posedge clk); end
    endtask
    reg [7:0] rv;
    task cpu_rd(input [4:0] a);
        begin @(posedge clk); addr <= a; rd <= 1; @(posedge clk); rd <= 0; @(posedge clk); @(posedge clk);
              rv = rdata; repeat (7) @(posedge clk); end
    endtask
    task setaddr(input [16:0] a, input [3:0] incr);
        begin cpu_wr(0, a[7:0]); cpu_wr(1, a[15:8]); cpu_wr(2, {incr, 3'b0, a[16]}); end
    endtask

    // frame capture
    reg [3:0] fr [0:640*480-1], fg [0:640*480-1], fb [0:640*480-1];
    integer px = 0, frames_seen = 0; reg capturing = 0;
    always @(posedge clk) begin
        if (frame_start) begin px = 0; frames_seen = frames_seen + 1; capturing = 1; end
        if (de && capturing && px < 640*480) begin fr[px]=r; fg[px]=g; fb[px]=b; px = px + 1; end
    end
    wire [11:0] pix_unused = 0;
    task chkpix(input integer x, input integer y, input [11:0] rgb);
        begin check("pixel R", fr[y*640+x], rgb[11:8]); check("pixel G", fg[y*640+x], rgb[7:4]); check("pixel B", fb[y*640+x], rgb[3:0]); end
    endtask

    // irq counting: acknowledge VSYNC like a handler
    integer irqs = 0, irq_edges = 0; reg irq_q = 1;
    always @(posedge clk) begin irq_q <= irq_n; if (irq_q && !irq_n) irq_edges = irq_edges + 1; end

    integer i, f0;
    initial begin
        repeat (200) @(posedge clk);   // POR
        // --- VRAM write via ADDR/DATA0, incr 1 ---
        setaddr(17'h00000, 4'd1);          // map base 0
        cpu_wr(3, 8'h01); cpu_wr(3, 8'h21); // map(0,0): tile 1, attr bg=2 fg=1
        setaddr(17'h00808, 4'd1);          // tile 1 (8 bytes/tile at tile base 0x0800)
        cpu_wr(3, 8'hFF); cpu_wr(3, 8'h80); cpu_wr(3, 8'h80); cpu_wr(3, 8'h80);
        cpu_wr(3, 8'h80); cpu_wr(3, 8'h80); cpu_wr(3, 8'h80); cpu_wr(3, 8'h80);
        setaddr(17'h1FA02, 4'd1);          // palette entries 1,2 (GB, 0R)
        cpu_wr(3, 8'h53); cpu_wr(3, 8'h0A); cpu_wr(3, 8'h23); cpu_wr(3, 8'h01);
        // --- auto-increment on read ---
        setaddr(17'h00800, 4'd0); cpu_wr(5, 8'h00);
        setaddr(17'h00808, 4'd1);          // prefetch FF,80...
        cpu_rd(3); check("rd0", rv, 8'hFF);
        cpu_rd(0); check("addr after 1 read", rv, 8'h09);
        cpu_rd(3); check("rd1", rv, 8'h80);
        cpu_rd(3); check("rd2", rv, 8'h80);
        cpu_rd(0); check("addr after 3 reads", rv, 8'h0B);
        // ADDRSEL=1 port: DATA1 independent
        cpu_wr(5, 8'h01); setaddr(17'h00808, 4'd2); cpu_wr(5, 8'h00);
        cpu_rd(4); check("data1 rd", rv, 8'hFF);
        cpu_rd(0); check("addr0 unchanged", rv, 8'h0B);
        cpu_wr(5, 8'h01); cpu_rd(0); check("addr1 incr by 2", rv, 8'h0A); cpu_wr(5, 8'h00);
        cpu_rd(9); check("DC_VIDEO readable (mode)", rv & 8'h03, 8'h00);
        // --- layer 1: 1bpp tile mode, 8x8, map 32x32 at 0, tiles at 0x0800 ---
        cpu_wr(5, 8'h00);
        cpu_wr(8'h14, 8'h00);   // L1_CONFIG: 32x32, 1bpp, tile mode (addr 0x14)
        cpu_wr(8'h15, 8'h00);   // map base 0
        cpu_wr(8'h16, 8'h04);   // tile base 0x0800 (bits 16:11 in 7:2), 8x8
        cpu_wr(9, 8'h21);       // DC_VIDEO: layer 1 enable + mode 1
        // --- IRQ: enable VSYNC, count ---
        cpu_wr(7, 8'h0F);       // clear ISR
        cpu_wr(6, 8'h01);       // IEN vsync
        f0 = frames_seen;
        // version register as the KERNAL reads it: DC_SEL=63 -> $9F29..2C = 'V', major, minor, build
        cpu_wr(5, 8'b01111110);
        cpu_rd(9);  check("ver V", rv, 8'h56);
        cpu_rd(10); check("ver major (KERNAL: nonzero = OK)", rv, 8'd48);
        cpu_rd(11); check("ver minor", rv, 8'd0);
        cpu_rd(12); check("ver build", rv, 8'd1);
        cpu_wr(5, 8'h00);
        // SPI: slow transfer must complete (busy clears) within 1500 clk
        cpu_wr(31, 8'h02); cpu_wr(30, 8'hFF);
        begin : spiw integer n; n = 0; cpu_rd(31); while (rv[7] && n < 300) begin cpu_rd(31); n = n + 1; end
            check("spi busy clears", rv[7], 1'b0); end
        cpu_wr(31, 8'h00);
        // wait for frame_start x3 while acknowledging
        while (frames_seen < f0 + 3) begin
            @(posedge clk);
            if (!irq_n) begin irqs = irqs + 1; cpu_rd(7); check("ISR vsync bit", rv & 8'h01, 8'h01); cpu_wr(7, 8'h01); end
        end
        // wait until the capture of the last frame is complete
        wait (px == 640*480); repeat (4) @(posedge clk);
        chkpix(0, 0, 12'hA53); chkpix(5, 0, 12'hA53); chkpix(7, 0, 12'hA53);
        chkpix(0, 1, 12'hA53); chkpix(1, 1, 12'h123); chkpix(3, 2, 12'h123);
        chkpix(8, 0, 12'h000); chkpix(100, 100, 12'h000);
        $display("frames=%0d irq_handled=%0d irq_edges=%0d (expect one per frame)", frames_seen, irqs, irq_edges);
        check("irq per frame", (irqs == frames_seen - f0 - 1 && irq_edges == irqs), 1);
        if (fails == 0) $display("PASS tb_vera"); else $display("FAIL tb_vera (%0d)", fails);
        $finish;
    end
    initial begin #200_000_000; $display("FAIL timeout"); $finish; end
endmodule
