// step 9 boot bench: x16_machine + x16_ddrx + DDR2 model, ROM region preloaded from rom/rom.hex (sim/mkrom.py).
// +cpu_sel=N  +speed=N  +maxms=N (simulated ms)  +vlog=N (VERA writes logged)
`timescale 1ns / 1ps
module tb_x16_boot;
    reg clk = 0, ui = 0; always #20 clk = ~clk; always #6.667 ui = ~ui;
    reg [1:0] ramsz = 0; reg reset = 1, run = 0; reg cpu_sel = 0; reg [1:0] speed = 1;
    integer maxms = 20, vlog = 200, v_n = 0, via_n = 0, i2c_n = 0, d0_n = 0, cycn = 0, k;
    initial begin
        if ($value$plusargs("cpu_sel=%d", k)) cpu_sel = k;
        if ($value$plusargs("speed=%d", k)) speed = k;
        if ($value$plusargs("ram=%d", k)) ramsz = k;
        if ($value$plusargs("maxms=%d", maxms)) ;
        if ($value$plusargs("vlog=%d", vlog)) ;
    end
    wire s_req_tgl, s_done_tgl, sw_req_tgl, sw_done_tgl; wire [19:0] s_req_line; wire [127:0] fill; wire [23:0] sw_req_addr; wire [7:0] sw_req_data;
    wire [3:0] vr, vg, vb; wire hs, vs, de, ls, fs; wire signed [15:0] ol, orr; wire ostb;
    defparam m.vera.PALETTE_INIT = "../rtl/src/vera/palette_ram.mem"; // run scripts cd into sim/
    // SD card: +sd=<image file> mounts it through the registers (sd_app plays the app); without it SD_MOUNT stays 0 (no card)
    reg cpu = 0; always #5 cpu = ~cpu;
    wire rg_we, rg_re; wire [16:0] rg_a; wire [7:0] rg_wd, rg_rd; wire m_mnt, ack_tgl; wire [31:0] m_sz; wire [3:0] ack_tag;
    wire sd_pend, sd_wr; wire [3:0] sd_seq; wire [31:0] sd_lba; wire q_tgl, q_we, q_dn; wire [19:0] q_line; wire [127:0] q_data, q_rdata;
    wire [4:0] stg_k; wire stg_we; wire [127:0] stg_wl, stg_rl; wire mounted; integer n_reads, n_writes, n_bad;
    x16_regs regs (.clk(cpu), .we(rg_we), .re(rg_re), .addr(rg_a), .wdata(rg_wd), .rdata(rg_rd), .ack(), .clk_m(clk), .m_reset(), .m_cpu_sel(), .m_speed(), .m_hold(),
        .m_run(), .m_ram_size(), .m_wbadd(), .m_pad1(), .m_pad2(), .m_sd_present(m_mnt), .m_sd_sectors(m_sz), .sd_pend(sd_pend), .sd_wr(sd_wr), .sd_seq(sd_seq), .sd_lba(sd_lba),
        .sd_ack_tgl(ack_tgl), .sd_ack_tag(ack_tag), .st_addr(16'd0), .st_dev_cyc(32'd0), .st_hit(32'd0), .st_miss(32'd0), .st_paused(1'b0));
    sd_app #(.LAT(2000)) app (.clk(cpu), .en(1'b1), .we(rg_we), .re(rg_re), .addr(rg_a), .wdata(rg_wd), .rdata(rg_rd), .stg_k(stg_k), .stg_we(stg_we), .stg_wline(stg_wl),
        .stg_rline(stg_rl), .n_reads(n_reads), .n_writes(n_writes), .n_bad(n_bad), .mounted(mounted));
    assign stg_rl = ddr.mem[20'h38000 + stg_k];
    always @(posedge cpu) if (stg_we) ddr.mem[20'h38000 + stg_k] <= stg_wl;
    reg [15:0] hold_n = 0; integer hold_clks = 0; always @(posedge clk) if (m.sd_hold) hold_clks <= hold_clks + 1;
    wire [15:0] dbg_addr; wire [31:0] dbg_dev, dbg_hit, dbg_miss;
    x16_machine m (.vpace(1'b0), .clk(clk), .reset(reset), .iec_clk_i(1'b1), .iec_data_i(1'b1), .rst_mem(1'b0), .run(run), .ram_size(ramsz), .cpu_sel(cpu_sel), .speed(speed), .hold(1'b0), .keys(64'd0),
        .pad1(16'd0), .pad2(16'd0), .ms_stb(1'b0), .ms_dx(8'd0), .ms_dy(8'd0), .ms_btn(3'd0), .dma_req_tgl(1'b0), .dma_addr(16'd0), .dma_we(1'b0), .dma_wdata(8'd0), .dma_rom(1'b0), .wbadd(14'd0),
        .dma_done_tgl(), .dma_rdata(), .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl), .fill(fill),
        .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data), .sw_done_tgl(sw_done_tgl),
        .sd_present(m_mnt), .sd_sectors(m_sz), .sd_pend(sd_pend), .sd_wr(sd_wr), .sd_seq(sd_seq), .sd_lba(sd_lba), .sd_ack_tgl(ack_tgl), .sd_ack_tag(ack_tag),
        .q_req_tgl(q_tgl), .q_req_line(q_line), .q_req_we(q_we), .q_req_data(q_data), .q_done_tgl(q_dn), .q_rdata(q_rdata),
        .vr(vr), .vg(vg), .vb(vb), .hsync(hs), .vsync(vs), .de(de), .line_start(ls), .frame_start(fs), .out_l(ol), .out_r(orr), .out_strobe(ostb),
        .dbg_addr(dbg_addr), .dbg_dev_cyc(dbg_dev), .dbg_hit(dbg_hit), .dbg_miss(dbg_miss));
    wire owns, e_en, e_rdy, e_wren, e_rdv; wire [2:0] e_cmd; wire [26:0] e_addr; wire [127:0] e_wd, e_rd; wire [15:0] e_mask;
    x16_ddrx ddrx (.ui_clk(ui), .ui_rst(1'b0), .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl),
        .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data), .sw_done_tgl(sw_done_tgl), .fill(fill),
        .sd_req_tgl(q_tgl), .sd_req_line(q_line), .sd_req_we(q_we), .sd_req_data(q_data), .sd_done_tgl(q_dn), .sd_rdata(q_rdata),
        .owns(owns), .en(e_en), .cmd(e_cmd), .addr(e_addr), .wdata(e_wd), .wmask(e_mask), .wren(e_wren), .rdy(e_rdy), .rd_valid(e_rdv), .rd_data(e_rd));
    snes_ddr2c #(.BASE(32'h01000000)) ddr (.ui_clk(ui), .c_addr(e_addr), .c_cmd(e_cmd), .c_en(e_en), .c_rdy(e_rdy), .c_wdf_data(e_wd),
        .c_wdf_mask(e_mask), .c_wdf_wren(e_wren), .c_rd_data(e_rd), .c_rd_valid(e_rdv));
    initial begin
        $readmemh("rom/rom.hex", ddr.mem, 0, 32767);
        repeat (20) @(posedge clk); reset <= 0; run <= 1;
    end
    // logs
    reg sda_q = 1, scl_q = 1;
    always @(posedge clk) begin
        cycn <= cycn + 1;
        if (m.io_wr & m.vera_cs) begin
            if (m.io_addr[4:0] == 5'h03 || m.io_addr[4:0] == 5'h04) d0_n <= d0_n + 1;
            if (v_n < vlog) $display("%0t VERA wr %02h <= %02h  (pc~%04h)", $time, 5'h1F & (m.io_addr), m.io_wdata, m.addr);
            v_n <= v_n + 1;
        end
        if (m.io_wr & m.via1_cs & via_n < 40) begin via_n <= via_n + 1; $display("%0t VIA1 wr %h <= %02h", $time, m.io_addr[3:0], m.io_wdata); end
        if (m.io_wr & m.via2_cs & via_n < 40) begin via_n <= via_n + 1; $display("%0t VIA2 wr %h <= %02h", $time, m.io_addr[3:0], m.io_wdata); end
        sda_q <= m.sda_line; scl_q <= m.scl_line;
        if (sda_q & !m.sda_line & m.scl_line & i2c_n < 30) begin i2c_n <= i2c_n + 1; $display("%0t I2C START (pc~%04h)", $time, m.addr); end
        if (m.smc_reset_req) $display("%0t SMC reset_req", $time);
        if (m.smc_nmi_req) $display("%0t SMC nmi_req", $time);
        if ((cycn < 500000 ? cycn % 10000 : cycn % 250000) == 0 && cycn != 0) $display("%0t PC~%04h cyc=%0d rombank=%0d rambank=%0d miss=%0d dev=%0d", $time, m.addr, cycn, m.bus.romb, m.bus.ramb, dbg_miss, dbg_dev);
        if (d0_n >= 4000 && !done) begin done = 1; $display("SCREEN CLEAR: %0d DATA writes by %0t, VERA writes %0d", d0_n, $time, v_n); end
    end
    // +alog=ms: from then on log audio (per VERA strobe) to audio.log: ms va_l va_r ym_l ym_r (held) out_l out_r ; +acnt=N samples (default 4000)
    reg [255:0] afn; integer alog = -1, acnt = 4000, an = 0, fa;
    initial begin if ($value$plusargs("alog=%d", alog)) ; if ($value$plusargs("acnt=%d", acnt)) ; if (alog >= 0) begin if (!$value$plusargs("afile=%s", afn)) afn = "audio.log"; fa = $fopen(afn, "w"); end end
    always @(posedge clk) if (alog >= 0 && cycn >= alog * 25000 && m.out_strobe && an < acnt) begin
        an <= an + 1;
        $fwrite(fa, "%0d %0d %0d %0d %0d %0d %0d\n", cycn, m.va_l, m.va_r, m.yl_q, m.yr_q, m.out_l, m.out_r);
        if (an == acnt - 1) begin $fclose(fa); $finish; end
    end
    // +ymlog=1: log YM2151 port writes
    integer ymlog = 0, ym_n = 0;
    initial if ($value$plusargs("ymlog=%d", ymlog)) ;
    always @(posedge clk) if (ymlog && m.io_wr & m.ym_cs && ym_n < 400) begin ym_n <= ym_n + 1; $display("%0t YM wr a0=%0d <= %02h", $time, m.io_addr[0], m.io_wdata); end
    // +tr0=us +tr1=us: log every CPU cycle (addr, R/W, dout/din, rom bank) in a time window (use TAIL=1000000 with run_boot.sh)
    integer tr0 = -1, tr1 = -1;
    initial begin if ($value$plusargs("tr0=%d", tr0)) ; if ($value$plusargs("tr1=%d", tr1)) ; end
    always @(posedge clk) if (tr0 >= 0 && $time >= tr0 * 1000 && $time < tr1 * 1000 && m.ce)
        $display("C %04h %s %02h/%02h rb=%0d", m.addr, m.we ? "W" : "R", m.cpu_dout, m.cpu_din, m.bus.romb);
    reg done = 0; integer go_on = 0; integer tn = 0;
    initial if ($value$plusargs("text=%d", go_on)) ;
    // +text=1: after the screen clear keep running to maxms and print the DATA0 bytes as screen codes (banner check)
    always @(posedge clk) if (go_on && done && m.io_wr && m.vera_cs && m.io_addr == 5'd3 && tn < 200000) begin
        tn = tn + 1;
        if (m.io_wdata >= 8'h01 && m.io_wdata <= 8'h1A) $write("%c", m.io_wdata + 8'h40);
        else if (m.io_wdata >= 8'h21 && m.io_wdata <= 8'h3F) $write("%c", m.io_wdata);
    end
    always @(posedge clk) if ((done && !go_on) || cycn >= maxms * 25000) begin
        if (go_on) dump_screen;
        $display("SD: mounted=%0d reads=%0d writes=%0d hold_clks=%0d", mounted, n_reads, n_writes, hold_clks);
        $display("IEC at end: atn_o=%b clk_o=%b data_o=%b (1 = released) iec_low=%b iec_act=%b slow=%b speed_eff=%0d", m.iec_atn_o, m.iec_clk_o, m.iec_data_o, m.iec_low, m.iec_act, m.iec_slow, m.speed_eff);
        $display("END cyc=%0d vera_wr=%0d data_wr=%0d via=%0d i2c_start=%0d PC=%04h miss=%0d hit=%0d", cycn, v_n, d0_n, via_n, i2c_n, m.addr, dbg_miss, dbg_hit); $finish;
    end
    // +sdstop=1: every 5 ms look for the marker "SD OK" (screen codes) on the text screen; found -> dump the screen and end
    integer sdstop = 0; initial if ($value$plusargs("sdstop=%d", sdstop)) ;
    reg sd_found; integer fx, fy;
    always @(posedge clk) if (sdstop && cycn != 0 && cycn % 125000 == 0 && !sd_found) begin
        sd_found = 0;
        for (fy = 0; fy < 30; fy = fy + 1) for (fx = 0; fx < 76; fx = fx + 1)
            if (vrb(17'h1B000 + fy * 256 + fx * 2) == 8'h13 && vrb(17'h1B000 + fy * 256 + fx * 2 + 2) == 8'h04 && vrb(17'h1B000 + fy * 256 + fx * 2 + 4) == 8'h20 &&
                vrb(17'h1B000 + fy * 256 + fx * 2 + 6) == 8'h0F && vrb(17'h1B000 + fy * 256 + fx * 2 + 8) == 8'h0B) sd_found = 1;
        if (sd_found) begin $display("SD OK FOUND on screen at %0d ms (cyc %0d)", cycn / 25000, cycn); dump_screen;
            $display("SD: mounted=%0d reads=%0d writes=%0d hold_clks=%0d", mounted, n_reads, n_writes, hold_clks); $finish; end
    end
    initial sd_found = 0;
    // the app's mailbox: every request as it is posted
    reg pq_ = 0; always @(posedge clk) begin pq_ <= sd_pend; if (sd_pend & ~pq_) $display("%0t MBOX %s lba %0d tag %h (cyc %0d)", $time, sd_wr ? "WRITE" : "READ", sd_lba, sd_seq, cycn); end
    // +text=1: dump the text screen (layer-1 map at VRAM $1B000, 128 tiles/row, 2 bytes per tile) as screen codes, 80x60 shown
    function [7:0] vrb(input [16:0] b);
        reg [31:0] w;
        begin
            w = {m.vera.vram_if.main_ram.lane[7].mem[b[16:2]], m.vera.vram_if.main_ram.lane[6].mem[b[16:2]],
                 m.vera.vram_if.main_ram.lane[5].mem[b[16:2]], m.vera.vram_if.main_ram.lane[4].mem[b[16:2]],
                 m.vera.vram_if.main_ram.lane[3].mem[b[16:2]], m.vera.vram_if.main_ram.lane[2].mem[b[16:2]],
                 m.vera.vram_if.main_ram.lane[1].mem[b[16:2]], m.vera.vram_if.main_ram.lane[0].mem[b[16:2]]};
            vrb = w >> (8 * b[1:0]);
        end
    endfunction
    task dump_screen; integer x, y; reg [7:0] c; begin
        $display("---- screen (VRAM $1B000) ----");
        for (y = 0; y < 30; y = y + 1) begin
            for (x = 0; x < 80; x = x + 1) begin
                c = vrb(17'h1B000 + y * 256 + x * 2);
                if (c >= 8'h01 && c <= 8'h1A) $write("%c", c + 8'h40); else if (c >= 8'h20 && c <= 8'h3F) $write("%c", c); else $write(".");
            end
            $write("\n");
        end
    end endtask
    // +trace_from=<cycle> logs fetches to /tmp/x16_trace.txt; detector: first BRK ($00) fetch or fetch >=$FFFA -> dump last 300 lines, finish. off by default, +detect=1 enables, +detect_from=<cycle>
    integer dlo = 0, dhi = 0, dop = 0; initial begin if ($value$plusargs("dlo=%h", dlo)) ; if ($value$plusargs("dhi=%h", dhi)) ; if ($value$plusargs("dop=%h", dop)) ; end
    integer trace_from = -1, detect = 0, detect_from = 0, tf = 0, rp = 0, q;
    reg [255:0] ring [0:299]; reg [31:0] ringc [0:299]; reg [23:0] ringa [0:299];
    initial begin
        if ($value$plusargs("trace_from=%d", trace_from)) tf = $fopen("/tmp/x16_trace.txt", "w");
        if ($value$plusargs("detect=%d", detect)) ;
        if ($value$plusargs("detect_from=%d", detect_from)) ;
    end
    reg [7:0] ring_op [0:299]; reg [15:0] ring_pc [0:299]; reg [7:0] ring_rb [0:299]; reg [7:0] ring_ra [0:299]; reg ring_e [0:299]; integer ring_cy [0:299]; reg stopped = 0;
    always @(posedge clk) if (m.ce && m.cyc && m.sync && !m.reset && !stopped) begin
        if (tf && cycn >= trace_from) $fdisplay(tf, "%0d pc=%04h op=%02h rb=%0d ra=%0d e=%b", cycn, m.addr, m.cpu_din, m.bus.romb, m.bus.ramb, m.e_flag);
        ring_op[rp] <= m.cpu_din; ring_pc[rp] <= m.addr; ring_rb[rp] <= m.bus.romb; ring_ra[rp] <= m.bus.ramb; ring_e[rp] <= m.e_flag; ring_cy[rp] <= cycn;
        rp <= (rp + 1) % 300;
        if (detect && cycn >= detect_from && (m.cpu_din == 8'h00 || m.addr >= 16'hFFFA || (dlo != 0 && m.addr >= dlo && m.addr < dhi && m.cpu_din == dop))) begin
            stopped <= 1;
            $display("DETECT cyc=%0d pc=%04h op=%02h rombank=%0d", cycn, m.addr, m.cpu_din, m.bus.romb);
            for (q = 0; q < 300; q = q + 1) $display("T %0d pc=%04h op=%02h rb=%0d ra=%0d e=%b", ring_cy[(rp+q)%300], ring_pc[(rp+q)%300], ring_op[(rp+q)%300], ring_rb[(rp+q)%300], ring_ra[(rp+q)%300], ring_e[(rp+q)%300]);
            $finish;
        end
    end
    // +dbg_from=<cycle>: print every CPU clock-enable cycle for 80 cycles (816 signals)
    integer dbg_from = -1, dbg_n = 0;
    initial if ($value$plusargs("dbg_from=%d", dbg_from)) ;
    always @(posedge clk) if (dbg_from >= 0 && cycn >= dbg_from && dbg_n < 80 && m.ce) begin
        dbg_n <= dbg_n + 1;
        $display("D %0d a=%06h din=%02h dout=%02h we=%b vpa=%b vda=%b vpb=%b e=%b", cycn, m.cpu.a16, m.cpu_din, m.cpu.do16, m.we, m.cpu.vpa16, m.cpu.vda16, m.cpu.vpb16, m.e_flag);
    end
endmodule
