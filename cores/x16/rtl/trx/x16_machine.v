// x16_machine: the Commander X16 on clk_m (25 MHz). Everything but the DDR2 side (x16_ddrx on ui_clk, kept outside) and the
// register block (x16_regs on cpu_clk, outside). Host window (x16_win) and the cache's DDR2-side toggle ports are exposed.
//   reset  : machine reset (CPU, VIAs, VERA, bank regs, SMC); cache and window are NOT reset by it (the app loads the ROM while
//            the machine is held in reset); rst_mem resets only those.
//   run    : ROM loaded (mem_ready of x16_bus).
`timescale 1ns / 1ps
module x16_machine (
    input  wire         clk,            // clk_m 25 MHz
    input  wire         reset,
    input  wire         rst_mem,
    input  wire         run,
    input  wire         vpace,      // OPT b0: VERA access pacing (x16_bus)
    input  wire [1:0]   ram_size,   // CTRL b6:5 (high RAM size), sampled by x16_bus in reset
    input  wire         cpu_sel,
    input  wire [1:0]   speed,       // 0 = 8, 1 = 10, 2/3 = 20 MHz
    input  wire         hold,
    input  wire [63:0]  keys,
    input  wire [15:0]  pad1, pad2,
    // IEC serial bus (VIA1 port B; x16-rom kernal/cbm/serial.s). Levels of the bus lines, 1 = high / released: *_o is our pull (0 = pulling the line low, only
    // while the DDRB bit is 1), *_i is the line as the wired AND of everyone (our own pull included; the host's iec_bus), asynchronous to nothing: clk_m side.
    output wire         iec_atn_o, iec_clk_o, iec_data_o,
    input  wire         iec_clk_i, iec_data_i,
    input  wire         ms_stb, input wire [7:0] ms_dx, ms_dy, input wire [2:0] ms_btn,   // USB mouse (x16_regs, clk_m): pair strobe, deltas (y down +), buttons
    // host window (clk_m domain, toggle handshake as x16_win)
    input  wire         dma_req_tgl,
    input  wire [15:0]  dma_addr,
    input  wire         dma_we,
    input  wire [7:0]   dma_wdata,
    input  wire         dma_rom,
    input  wire [13:0]  wbadd,
    output wire         dma_done_tgl,
    output wire [7:0]   dma_rdata,
    // cache DDR2 side (to x16_ddrx)
    output wire         s_req_tgl,
    output wire [19:0]  s_req_line,
    input  wire         s_done_tgl,
    input  wire [127:0] fill,
    output wire         sw_req_tgl,
    output wire [23:0]  sw_req_addr,
    output wire [7:0]   sw_req_data,
    input  wire         sw_done_tgl,
    // SD card (x16_regs, clk_m side) and its DDR2 line job (x16_ddrx)
    input  wire         sd_present,
    input  wire [31:0]  sd_sectors,
    output wire         sd_pend, sd_wr,
    output wire [3:0]   sd_seq,
    output wire [31:0]  sd_lba,
    input  wire         sd_ack_tgl,                 // cpu_clk toggle with sd_ack_tag stable (crossed in here)
    input  wire [3:0]   sd_ack_tag,
    output wire         q_req_tgl,
    output wire [19:0]  q_req_line,
    output wire         q_req_we,
    output wire [127:0] q_req_data,
    input  wire         q_done_tgl,
    input  wire [127:0] q_rdata,
    // video
    output wire [3:0]   vr, vg, vb,
    output wire         hsync, vsync, de, line_start, frame_start,
    // audio
    output reg signed [15:0] out_l, out_r,
    output reg          out_strobe,
    // debug
    output wire [15:0]  dbg_addr,
    output wire [31:0]  dbg_dev_cyc, dbg_hit, dbg_miss
);
    // ---- machine reset: input or SMC request, stretched
    wire smc_reset_req, smc_nmi_req;
    reg [7:0] rcnt = 8'd0;
    always @(posedge clk) begin
        if (smc_reset_req) rcnt <= 8'd200;
        else if (rcnt != 0) rcnt <= rcnt - 1'b1;
    end
    wire rst = reset | (rcnt != 0);
    reg [6:0] ncnt = 7'd0;
    always @(posedge clk) begin
        if (smc_nmi_req) ncnt <= 7'd100; else if (ncnt != 0) ncnt <= ncnt - 1'b1;
    end
    wire nmi_n = (ncnt == 0);

    // ---- clocks, CPU, bus
    wire cpu_ce, ym_ce, sd_hold;
    // IEC safety: the X16 KERNAL's IEC routines are timed for 8 MHz, so a 20 MHz setting runs at 8 MHz while the bus is in use: while the X16
    // pulls ATN (every KERNAL command starts with it) and for 2^26 clk_m (~2.7 s) after ANY change on any IEC line (ours or the bus as seen).
    // Levels alone do not count: the KERNAL's ioinit does `jsr clklo` (x16-rom kernal/drivers/x16/x16.s), so the X16 holds its own CLK low
    // while the bus is idle after boot, and a device may hold a line too (board 2026-12-04: both kept Fast at 8 MHz until the first access).
    // A LOAD toggles the lines constantly; a seek or spin-up pauses for less than 2.7 s. 8 and 10 MHz settings are not touched.
    wire [4:0] iec_v = {iec_atn_o, iec_clk_o, iec_data_o, iec_clk_i, iec_data_i};
    reg  [4:0] iec_v_q = 5'h1F;
    reg  [25:0] iec_act_t = 26'd0;
    always @(posedge clk) begin
        iec_v_q <= iec_v;
        if (rst) iec_act_t <= 26'd0;
        else if (iec_v != iec_v_q || !iec_atn_o) iec_act_t <= {26{1'b1}};
        else if (iec_act_t != 26'd0) iec_act_t <= iec_act_t - 26'd1;
    end
    wire iec_low = !iec_atn_o;
    wire iec_act = (iec_act_t != 26'd0);
    wire iec_slow = iec_low | iec_act;
    wire [1:0] speed_eff = (speed[1] & iec_slow) ? 2'd0 : speed;
    x16_clk clkgen (.clk(clk), .reset(rst), .speed(speed_eff), .hold(hold | sd_hold), .cpu_ce(cpu_ce), .ym_ce(ym_ce));
    wire ce, we, cyc, sync, e_flag, irq_n, vpb_n;
    wire [15:0] addr; wire [7:0] cpu_dout, cpu_din;
    x16_cpu cpu (.clk(clk), .ce(ce), .reset(rst), .cpu_sel(cpu_sel), .irq_n(irq_n), .nmi_n(nmi_n), .addr(addr), .dout(cpu_dout),
        .din(cpu_din), .we(we), .cyc(cyc), .sync(sync), .e_flag(e_flag), .vpb_n(vpb_n));
    wire [4:0] io_addr; wire [7:0] io_wdata; wire io_wr, io_rd, via1_cs, via2_cs, vera_cs, ym_cs, jd_cs;
    wire [7:0] via1_rd, via2_rd, vera_rd, ym_rd, jd_rd;
    wire z_req, z_we, z_ack; wire [8:0] z_addr; wire [7:0] z_wdata, z_rdata;      // the app window's zero-page port (x16_win -> x16_bus)
    wire mem_req, mem_we, mem_ack, mem_inval; wire [23:0] mem_addr; wire [7:0] mem_wdata, mem_rdata; wire [127:0] mem_line;
    x16_bus bus (.clk(clk), .reset(rst), .vpace_en(vpace), .cpu_ce_nco(cpu_ce), .mem_ready(run), .ram_size(ram_size), .ce(ce), .addr(addr), .dout(cpu_dout), .din(cpu_din),
        .we(we), .cyc(cyc), .vpb_n(vpb_n), .io_addr(io_addr), .io_wdata(io_wdata), .io_wr(io_wr), .io_rd(io_rd),
        .via1_cs(via1_cs), .via2_cs(via2_cs), .vera_cs(vera_cs), .ym_cs(ym_cs), .jd_cs(jd_cs), .jd_rdata(jd_rd),
        .via1_rdata(via1_rd), .via2_rdata(via2_rd), .vera_rdata(vera_rd), .ym_rdata(ym_rd),
        .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_rdata(mem_rdata), .mem_line(mem_line), .mem_ack(mem_ack), .inval(mem_inval),
        .zw_req(z_req), .zw_we(z_we), .zw_addr(z_addr), .zw_wdata(z_wdata), .zw_rdata(z_rdata), .zw_ack(z_ack),
        .dev_cyc(dbg_dev_cyc));
    assign dbg_addr = addr;

    // ---- cache + window
    wire w_req, w_we, w_ack; wire [23:0] w_addr; wire [7:0] w_wdata, w_rdata;
    x16_win win (.clk(clk), .rst(rst_mem), .dma_req_tgl(dma_req_tgl), .dma_addr(dma_addr), .dma_we(dma_we), .dma_wdata(dma_wdata),
        .dma_rom(dma_rom), .wbadd(wbadd), .dma_done_tgl(dma_done_tgl), .dma_rdata(dma_rdata),
        .w_req(w_req), .w_we(w_we), .w_addr(w_addr), .w_wdata(w_wdata), .w_rdata(w_rdata), .w_ack(w_ack),
        .z_req(z_req), .z_addr(z_addr), .z_we(z_we), .z_wdata(z_wdata), .z_rdata(z_rdata), .z_ack(z_ack));
    x16_cache cache (.clk(clk), .rst(rst_mem), .flush(1'b0), .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata),
        .mem_rdata(mem_rdata), .mem_line(mem_line), .mem_ack(mem_ack), .inval(mem_inval), .w_req(w_req), .w_we(w_we), .w_addr(w_addr), .w_wdata(w_wdata), .w_rdata(w_rdata), .w_ack(w_ack),
        .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl), .fill(fill),
        .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data), .sw_done_tgl(sw_done_tgl),
        .n_hit(dbg_hit), .n_miss(dbg_miss));

    // ---- VERA
    wire spi_sck, spi_mosi, spi_ss_n, spi_miso;
    wire vera_irq_n; wire signed [15:0] va_l, va_r; wire va_strobe;
    vera_x16 vera (.clk(clk), .rst_in(rst), .addr(io_addr), .wdata(io_wdata), .wr(io_wr & vera_cs), .rd(io_rd & vera_cs), .rdata(vera_rd),
        .irq_n(vera_irq_n), .r(vr), .g(vg), .b(vb), .hsync(hsync), .vsync(vsync), .de(de), .line_start(line_start), .frame_start(frame_start),
        .audio_l(va_l), .audio_r(va_r), .audio_strobe(va_strobe),     .spi_sck(spi_sck), .spi_mosi(spi_mosi), .spi_miso(spi_miso), .spi_ssel_n_sd(spi_ss_n));

    // ---- SD card (x16_sdif: SPI model + line mover + the app's answer)
    x16_sdif sdif (.clk(clk), .rst(rst), .spi_sck(spi_sck), .spi_mosi(spi_mosi), .spi_ss_n(spi_ss_n), .spi_miso(spi_miso), .hold(sd_hold),
        .sd_present(sd_present), .sd_sectors(sd_sectors), .sd_pend(sd_pend), .sd_wr(sd_wr), .sd_seq(sd_seq), .sd_lba(sd_lba),
        .sd_ack_tgl(sd_ack_tgl), .sd_ack_tag(sd_ack_tag), .q_req_tgl(q_req_tgl), .q_req_line(q_req_line), .q_req_we(q_req_we),
        .q_req_data(q_req_data), .q_done_tgl(q_done_tgl), .q_rdata(q_rdata));

    // ---- VIAs
    wire via1_irq, via2_irq; wire [7:0] pa1_out, pa1_in, pb1_out, pb1_in, pb_dummy2, pa2_out;
    wire sda_oe, scl_dummy; wire [7:4] pad_pa;
    reg [7:0] ddra1 = 8'd0;                       // shadow of VIA1 DDRA (the VIA does not export it)
    always @(posedge clk) begin
        if (rst) ddra1 <= 8'd0; else if (io_wr & via1_cs & (io_addr[3:0] == 4'h3)) ddra1 <= io_wdata;
    end
    wire via_clk_o, via_data_o;
    x16_iec iec (.clk(clk), .rst(rst), .ddrb_wr(io_wr & via1_cs & (io_addr[3:0] == 4'h2)), .wdata(io_wdata), .pb_out(pb1_out), .pb_in(pb1_in),
        .iec_atn_o(iec_atn_o), .iec_clk_o(via_clk_o), .iec_data_o(via_data_o), .iec_clk_i(iec_clk_i), .iec_data_i(iec_data_i));
    // the JiffyDOS byte engine ($9F5C-$9F5F) has CLK and DATA for the time of a byte; else they are the VIA's
    wire jd_own, jd_clk_o, jd_data_o;
    x16_jiffy jiffy (.clk(clk), .rst(rst), .wr(io_wr & jd_cs), .a(io_addr[1:0]), .wdata(io_wdata), .rdata(jd_rd), .own(jd_own), .clk_o(jd_clk_o), .data_o(jd_data_o),
        .clk_i(iec_clk_i), .data_i(iec_data_i));
    assign iec_clk_o  = jd_own ? jd_clk_o  : via_clk_o;
    assign iec_data_o = jd_own ? jd_data_o : via_data_o;
    wire sda_line = !(ddra1[0] & !pa1_out[0]) & !sda_oe;
    wire scl_line = !(ddra1[1] & !pa1_out[1]);
    wire pad_latch = ddra1[2] ? pa1_out[2] : 1'b1;
    wire pad_clk   = ddra1[3] ? pa1_out[3] : 1'b1;
    assign pa1_in = {pad_pa, pad_clk, pad_latch, scl_line, sda_line};
    via6522 via1 (.data_out(via1_rd), .data_in(io_wdata), .addr(io_addr[3:0]), .strobe(via1_cs & (io_rd | io_wr)), .we(io_wr), .irq(via1_irq),
        .porta_out(pa1_out), .porta_in(pa1_in), .portb_out(pb1_out), .portb_in(pb1_in), .ca1_in(1'b1), .ca2_out(), .ca2_in(1'b1),
        .cb1_out(), .cb1_in(1'b1), .cb2_out(), .cb2_in(1'b1), .slow_clock(cpu_ce), .clk(clk), .reset(rst));
    via6522 via2 (.data_out(via2_rd), .data_in(io_wdata), .addr(io_addr[3:0]), .strobe(via2_cs & (io_rd | io_wr)), .we(io_wr), .irq(via2_irq),
        .porta_out(pa2_out), .porta_in(8'hFF), .portb_out(), .portb_in(8'hFF), .ca1_in(1'b1), .ca2_out(), .ca2_in(1'b1),
        .cb1_out(), .cb1_in(1'b1), .cb2_out(), .cb2_in(1'b1), .slow_clock(cpu_ce), .clk(clk), .reset(rst));

    // ---- SMC, keys, pads
    wire [7:0] kb_data; wire kb_valid, kb_pop;
    x16_smc smc (.clk(clk), .rst(rst), .sda_in(sda_line), .scl_in(scl_line), .sda_oe(sda_oe), .kb_data(kb_data), .kb_valid(kb_valid),
        .kb_pop(kb_pop), .ms_stb(ms_stb), .ms_dx(ms_dx), .ms_dy(ms_dy), .ms_btn(ms_btn), .reset_req(smc_reset_req), .nmi_req(smc_nmi_req));
    x16_keys keyc (.clk(clk), .rst(rst), .keys(keys), .kb_data(kb_data), .kb_valid(kb_valid), .kb_pop(kb_pop));
    x16_pad pad (.clk(clk), .rst(rst), .pad1(pad1), .pad2(pad2), .latch_in(pad_latch), .clk_in(pad_clk), .pa_data(pad_pa));

    // ---- YM2151: write held until a ym_ce has passed
    reg half = 1'b0; always @(posedge clk) if (ym_ce) half <= ~half;
    wire cen_p1 = ym_ce & half;
    reg wpend = 1'b0, wa0 = 1'b0; reg [7:0] wdat = 8'd0; reg [1:0] wage = 2'd0;
    always @(posedge clk) begin
        if (rst) begin wpend <= 1'b0; wage <= 2'd0; end
        else if (io_wr & ym_cs) begin wpend <= 1'b1; wa0 <= io_addr[0]; wdat <= io_wdata; wage <= 2'd0; end
        else if (wpend & ym_ce) begin if (wage == 2'd1) wpend <= 1'b0; else wage <= wage + 1'b1; end
    end
    wire ym_irq_n; wire signed [15:0] yl, yr; wire ysample;
    // jt51's shift registers (jt51_sh) only reach their reset value after rst has lasted all stages (32+) of cen_p1 (= 14 clk_m each, ~500 clk);
    // the SMC reset (200 clk) and the bench reset (20 clk) are too short, leaving garbage in the EG/PG pipelines (X in sim, a random tone on HW).
    reg [10:0] yrcnt = 11'h7FF;
    always @(posedge clk) begin
        if (rst) yrcnt <= 11'h7FF; else if (yrcnt != 0) yrcnt <= yrcnt - 1'b1;
    end
    wire ym_rst = rst | (yrcnt != 0);
    jt51 ym (.rst(ym_rst), .clk(clk), .cen(ym_ce), .cen_p1(cen_p1), .cs_n(!(wpend | ym_cs)), .wr_n(!wpend), .a0(wpend ? wa0 : io_addr[0]),
        .din(wdat), .dout(ym_rd), .ct1(), .ct2(), .irq_n(ym_irq_n), .sample(ysample), .left(yl), .right(yr), .xleft(), .xright());
    reg signed [15:0] yl_q = 0, yr_q = 0;
    always @(posedge clk) if (ysample) begin yl_q <= yl; yr_q <= yr; end

    assign irq_n = !(via1_irq | via2_irq | !vera_irq_n | !ym_irq_n);

    // ---- audio mix: (vera + ym) >>> 1 (cannot overflow 16 bits), strobe at VERA's rate
    wire signed [16:0] sl = va_l + yl_q, sr = va_r + yr_q;
    wire signed [15:0] nl = sl >>> 1, nr = sr >>> 1;
    always @(posedge clk) begin
        out_strobe <= va_strobe;
        if (va_strobe) begin out_l <= nl; out_r <= nr; end
    end
endmodule
