// SD card bench: VERA's real spictrl (through vera_x16's CPU port, driven like the X16 KERNAL's fat32/sdcard.s) + x16_sdif (x16_sd, x16_sdmv) + x16_ddrx + DDR2 model
// + x16_regs + sd_app (the app model answering the mailbox from a file). + hold only for an answer later than GRACE. Tests: init (slow: CMD0, CMD8, CMD55/ACMD41, CMD58), CMD17 in slow and fast (autotx) mode,
// CMD24 write + read back, CMD18 + CMD12, CMD25 + stop token, the tag check (+badtag=1), hold. +sd=<image> (make with run_sd.sh), +ag=N autotx read spacing (clk_m).
`timescale 1ns / 1ps
module tb_x16_sd #(parameter GRACE = 1250000, parameter LAT = 2000);
    reg clk = 0, cpu = 0, ui = 0; always #20 clk = ~clk; always #5 cpu = ~cpu; always #6.667 ui = ~ui;
    reg reset = 1;
    // ---- VERA's CPU port
    reg [4:0] a = 0; reg [7:0] wd = 0; reg wr = 0, rd = 0; wire [7:0] rdata;
    wire sck, mosi, ssn, miso; wire hold;
    vera_x16 #(.PALETTE_INIT("palette_ram.mem")) vera (.clk(clk), .rst_in(reset), .addr(a), .wdata(wd), .wr(wr), .rd(rd), .rdata(rdata), .irq_n(),
        .r(), .g(), .b(), .hsync(), .vsync(), .de(), .line_start(), .frame_start(), .audio_l(), .audio_r(), .audio_strobe(),
        .spi_sck(sck), .spi_mosi(mosi), .spi_miso(miso), .spi_ssel_n_sd(ssn));
    // ---- regs + app
    wire        rg_we, rg_re; wire [16:0] rg_a; wire [7:0] rg_wd, rg_rd; wire rg_ack;
    wire        m_mnt, ack_tgl; wire [31:0] m_sz; wire [3:0] ack_tag;
    wire        sd_pend, sd_wr; wire [3:0] sd_seq; wire [31:0] sd_lba;
    x16_regs regs (.clk(cpu), .we(rg_we), .re(rg_re), .addr(rg_a), .wdata(rg_wd), .rdata(rg_rd), .ack(rg_ack), .clk_m(clk),
        .m_reset(), .m_cpu_sel(), .m_speed(), .m_hold(), .m_run(), .m_ram_size(), .m_wbadd(), .m_pad1(), .m_pad2(),
        .m_sd_present(m_mnt), .m_sd_sectors(m_sz), .sd_pend(sd_pend), .sd_wr(sd_wr), .sd_seq(sd_seq), .sd_lba(sd_lba), .sd_ack_tgl(ack_tgl), .sd_ack_tag(ack_tag),
        .st_addr(16'd0), .st_dev_cyc(32'd0), .st_hit(32'd0), .st_miss(32'd0), .st_paused(1'b0));
    wire [4:0] stg_k; wire stg_we; wire [127:0] stg_wl, stg_rl; wire mounted; integer n_reads, n_writes, n_bad;
    reg app_en = 1;
    sd_app #(.LAT(LAT)) app (.clk(cpu), .en(app_en), .we(rg_we), .re(rg_re), .addr(rg_a), .wdata(rg_wd), .rdata(rg_rd),
        .stg_k(stg_k), .stg_we(stg_we), .stg_wline(stg_wl), .stg_rline(stg_rl), .n_reads(n_reads), .n_writes(n_writes), .n_bad(n_bad), .mounted(mounted));
    // ---- the card + DDR2
    wire q_tgl, q_we, q_dn; wire [19:0] q_line; wire [127:0] q_data, q_rdata;
    x16_sdif #(.GRACE(GRACE)) sdif (.clk(clk), .rst(reset), .spi_sck(sck), .spi_mosi(mosi), .spi_ss_n(ssn), .spi_miso(miso), .hold(hold),
        .sd_present(m_mnt), .sd_sectors(m_sz), .sd_pend(sd_pend), .sd_wr(sd_wr), .sd_seq(sd_seq), .sd_lba(sd_lba), .sd_ack_tgl(ack_tgl), .sd_ack_tag(ack_tag),
        .q_req_tgl(q_tgl), .q_req_line(q_line), .q_req_we(q_we), .q_req_data(q_data), .q_done_tgl(q_dn), .q_rdata(q_rdata));
    wire owns, e_en, e_rdy, e_wren, e_rdv; wire [2:0] e_cmd; wire [26:0] e_addr; wire [127:0] e_wd, e_rd; wire [15:0] e_mask;
    x16_ddrx ddrx (.ui_clk(ui), .ui_rst(1'b0), .s_req_tgl(1'b0), .s_req_line(20'd0), .s_done_tgl(), .sw_req_tgl(1'b0), .sw_req_addr(24'd0), .sw_req_data(8'd0), .sw_done_tgl(),
        .sd_req_tgl(q_tgl), .sd_req_line(q_line), .sd_req_we(q_we), .sd_req_data(q_data), .sd_done_tgl(q_dn), .sd_rdata(q_rdata), .fill(),
        .owns(owns), .en(e_en), .cmd(e_cmd), .addr(e_addr), .wdata(e_wd), .wmask(e_mask), .wren(e_wren), .rdy(e_rdy), .rd_valid(e_rdv), .rd_data(e_rd));
    snes_ddr2c #(.BASE(32'h01000000)) ddr (.ui_clk(ui), .c_addr(e_addr), .c_cmd(e_cmd), .c_en(e_en), .c_rdy(e_rdy), .c_wdf_data(e_wd),
        .c_wdf_mask(e_mask), .c_wdf_wren(e_wren), .c_rd_data(e_rd), .c_rd_valid(e_rdv));
    assign stg_rl = ddr.mem[20'h38000 + stg_k];                        // the app's window = the DDR2 array, staging sector at byte 0x380000
    always @(posedge cpu) if (stg_we) ddr.mem[20'h38000 + stg_k] <= stg_wl;

    // ---- CPU-like VERA accesses (a CPU cycle at 10 MHz = 2.5 clk_m; the machine stands while `hold`)
    integer GAP = 2, AG = 18;
    task cpu_wr(input [4:0] ad, input [7:0] d);
        begin while (hold) @(posedge clk); @(posedge clk); a <= ad; wd <= d; wr <= 1; @(posedge clk); wr <= 0; repeat (GAP) @(posedge clk); end
    endtask
    reg [7:0] rv;
    task cpu_rd(input [4:0] ad);
        begin while (hold) @(posedge clk); @(posedge clk); a <= ad; rd <= 1; @(posedge clk); rd <= 0; @(posedge clk); @(posedge clk); rv = rdata; repeat (GAP - 1) @(posedge clk); end
    endtask
    reg [7:0] ctrl = 8'h00;                                            // SPI_CTRL shadow: b0 select, b1 slow, b2 autotx
    task setctrl(input [7:0] v); begin ctrl = v; cpu_wr(5'h1F, v); end endtask
    reg [7:0] rx;
    task xfer(input [7:0] tx); begin                                   // spi_write / spi_read
        cpu_wr(5'h1E, tx); cpu_rd(5'h1F); while (rv[7]) cpu_rd(5'h1F); cpu_rd(5'h1E); rx = rv; end endtask
    task deselect; begin setctrl(ctrl & 8'hFE); xfer(8'hFF); end endtask
    task wait_ready(output ok); integer n; begin ok = 0; for (n = 0; n < 200000 && !ok; n = n + 1) begin xfer(8'hFF); if (rx == 8'hFF) ok = 1; end end endtask
    reg rdy_ok; reg [7:0] r1;
    task send_cmd(input [5:0] c, input [31:0] arg, input [7:0] crc); integer y; begin
        deselect; setctrl(ctrl | 8'h01); xfer(8'hFF); wait_ready(rdy_ok);
        if (!rdy_ok) $display("FAIL not ready before CMD%0d", c);
        xfer({2'b01, c}); xfer(arg[31:24]); xfer(arg[23:16]); xfer(arg[15:8]); xfer(arg[7:0]); xfer(crc);
        r1 = 8'hFF; for (y = 0; y < 10 && r1[7]; y = y + 1) begin xfer(8'hFF); r1 = rx; end
    end endtask
    integer errs = 0;
    task expect8(input [255:0] what, input [7:0] got, input [7:0] exp); if (got !== exp) begin errs = errs + 1; $display("FAIL %0s: got %h exp %h", what, got, exp); end endtask

    // ---- the reference image (the same file the app serves)
    integer fd; reg [7:0] ref_sec [0:511]; reg [7:0] buf_sec [0:1023]; reg [1023:0] fname; integer ok_i;
    task ref_read(input [31:0] lba); integer i; begin
        for (i = 0; i < 512; i = i + 1) ref_sec[i] = 8'h00;
        ok_i = $fseek(fd, lba * 512, 0); ok_i = $fread(ref_sec, fd);
    end endtask
    // read one data block of the current command (token already waited for): 512 + 2 CRC, in the mode of `fast`
    task get_block(input fast, input integer off); integer i, n; reg [7:0] t; begin
        t = 8'hFF; for (n = 0; n < 100000 && t != 8'hFE; n = n + 1) begin xfer(8'hFF); t = rx; end
        expect8("data token", t, 8'hFE);
        if (fast) begin
            setctrl(ctrl | 8'h04); cpu_rd(5'h1E);                      // auto-tx starts the first byte (value discarded)
            for (i = 0; i < 512; i = i + 1) begin repeat (AG - 3 - GAP) @(posedge clk); cpu_rd(5'h1E); buf_sec[off + i] = rv; end
            setctrl(ctrl & 8'hFB); repeat (20) @(posedge clk); while (0) ; xfer(8'hFF); xfer(8'hFF);
        end else begin
            for (i = 0; i < 512; i = i + 1) begin xfer(8'hFF); buf_sec[off + i] = rx; end
            xfer(8'hFF); xfer(8'hFF);
        end
    end endtask
    task cmp_block(input [255:0] what, input integer off, input [31:0] lba); integer i, bad; begin
        ref_read(lba); bad = 0;
        for (i = 0; i < 512; i = i + 1) if (buf_sec[off + i] !== ref_sec[i]) begin if (bad < 3) $display("  %0s lba %0d byte %0d got %h exp %h", what, lba, i, buf_sec[off + i], ref_sec[i]); bad = bad + 1; end
        if (bad) begin errs = errs + 1; $display("FAIL %0s lba %0d: %0d bytes differ", what, lba, bad); end else $display("ok   %0s lba %0d", what, lba);
    end endtask
    reg [7:0] wsec [0:1023];
    task put_block(input fast, input [7:0] token, input integer off); integer i; begin
        xfer(token);
        if (fast) begin for (i = 0; i < 512; i = i + 1) begin cpu_wr(5'h1E, wsec[off + i]); repeat (AG - 2 - GAP) @(posedge clk); end repeat (20) @(posedge clk); end
        else for (i = 0; i < 512; i = i + 1) xfer(wsec[off + i]);
        xfer(8'h00); xfer(8'h00);                                      // CRC; the data response is the byte after (not read by the KERNAL)
    end endtask
    integer hold_clks = 0; always @(posedge clk) if (hold) hold_clks <= hold_clks + 1;
    integer i, j; reg dummy;
    initial begin
        if ($value$plusargs("ag=%d", AG)) ;
        if ($value$plusargs("gap=%d", GAP)) ;
        if (!$value$plusargs("sd=%s", fname)) begin $display("need +sd=<image>"); $finish; end
        fd = $fopen(fname, "rb");
        repeat (20) @(posedge clk); reset <= 0; repeat (300) @(posedge clk);
        wait (mounted); repeat (200) @(posedge clk);
        // ---- init as sdcard_init (slow clock)
        setctrl(8'h02); for (i = 0; i < 10; i = i + 1) xfer(8'hFF);
        send_cmd(0, 0, 8'h95);   expect8("CMD0 R1", r1, 8'h01);
        send_cmd(8, 32'h1AA, 8'h87); expect8("CMD8 R1", r1, 8'h01);
        xfer(8'hFF); expect8("R7 b0", rx, 0); xfer(8'hFF); expect8("R7 b1", rx, 0); xfer(8'hFF); expect8("R7 b2", rx, 8'h01); xfer(8'hFF); expect8("R7 b3", rx, 8'hAA);
        j = 0; r1 = 8'h01; while (r1 != 0 && j < 20) begin send_cmd(55, 0, 8'h01); send_cmd(41, 32'h40000000, 8'h01); j = j + 1; end
        expect8("ACMD41 R1", r1, 8'h00);
        send_cmd(58, 0, 8'h01); expect8("CMD58 R1", r1, 8'h00); xfer(8'hFF); expect8("OCR CCS", rx & 8'h40, 8'h40); xfer(8'hFF); xfer(8'hFF); xfer(8'hFF);
        deselect; setctrl(8'h00);
        $display("init done at %0t, hold clks %0d", $time, hold_clks);
        // ---- CMD17, slow clock
        setctrl(8'h02); send_cmd(17, 0, 8'h01); expect8("CMD17 R1", r1, 8'h00); get_block(0, 0); cmp_block("CMD17 slow", 0, 0); deselect;
        // ---- CMD17, fast clock (autotx)
        setctrl(8'h00); send_cmd(17, 7, 8'h01); expect8("CMD17 R1", r1, 8'h00); get_block(1, 0); cmp_block("CMD17 fast", 0, 7); deselect;
        send_cmd(17, 1000, 8'h01); get_block(1, 0); cmp_block("CMD17 fast", 0, 1000); deselect;
        // ---- CMD24 write (fast) then read back (fast and slow)
        for (i = 0; i < 512; i = i + 1) wsec[i] = (i * 7 + 3) & 8'hFF;
        send_cmd(24, 40, 8'h01); expect8("CMD24 R1", r1, 8'h00); put_block(1, 8'hFE, 0); deselect;
        send_cmd(17, 40, 8'h01); get_block(1, 0);
        ok_i = 0; for (i = 0; i < 512; i = i + 1) if (buf_sec[i] !== wsec[i]) ok_i = ok_i + 1;
        if (ok_i) begin errs = errs + 1; $display("FAIL CMD24 read back: %0d bytes differ", ok_i); end else $display("ok   CMD24 write + read back (fast)");
        deselect;
        for (i = 0; i < 512; i = i + 1) wsec[i] = (i * 13 + 5) & 8'hFF;
        setctrl(8'h02); send_cmd(24, 41, 8'h01); put_block(0, 8'hFE, 0); deselect;
        send_cmd(17, 41, 8'h01); get_block(0, 0);
        ok_i = 0; for (i = 0; i < 512; i = i + 1) if (buf_sec[i] !== wsec[i]) ok_i = ok_i + 1;
        if (ok_i) begin errs = errs + 1; $display("FAIL CMD24 slow read back: %0d bytes differ", ok_i); end else $display("ok   CMD24 write + read back (slow)");
        deselect; setctrl(8'h00);
        // ---- CMD18 (3 blocks) + CMD12
        send_cmd(18, 100, 8'h01); expect8("CMD18 R1", r1, 8'h00);
        get_block(1, 0); get_block(1, 512);
        cmp_block("CMD18 b0", 0, 100); cmp_block("CMD18 b1", 512, 101);
        send_cmd(12, 0, 8'h01); deselect;
        // ---- CMD25 (2 blocks) + stop token
        for (i = 0; i < 512; i = i + 1) begin wsec[i] = (i + 11) & 8'hFF; wsec[512 + i] = (i * 3 + 1) & 8'hFF; end
        send_cmd(25, 60, 8'h01); expect8("CMD25 R1", r1, 8'h00);
        put_block(1, 8'hFC, 0); wait_ready(rdy_ok); put_block(1, 8'hFC, 512); wait_ready(rdy_ok); xfer(8'hFD); wait_ready(rdy_ok); deselect;
        send_cmd(17, 60, 8'h01); get_block(1, 0); deselect; send_cmd(17, 61, 8'h01); get_block(1, 512); deselect;
        ok_i = 0; for (i = 0; i < 1024; i = i + 1) if (buf_sec[i] !== wsec[i]) ok_i = ok_i + 1;
        if (ok_i) begin errs = errs + 1; $display("FAIL CMD25 read back: %0d bytes differ", ok_i); end else $display("ok   CMD25 x2 + read back");
        $display("app: reads %0d writes %0d badtag answers %0d, machine held %0d clk_m (%0d us)", n_reads, n_writes, n_bad, hold_clks, hold_clks / 25);
        // the machine runs on unless an answer takes longer than GRACE (LAT is in cpu_clk = 4 per clk_m)
        if ((LAT / 4 > GRACE) != (hold_clks != 0)) begin errs = errs + 1; $display("FAIL hold: %0d clk_m with GRACE %0d, answers after %0d", hold_clks, GRACE, LAT / 4); end
        if (errs == 0) $display("PASS tb_x16_sd"); else $display("FAIL tb_x16_sd errs=%0d", errs);
        $finish;
    end
    initial begin #2000000000; $display("FAIL timeout"); $finish; end
endmodule
