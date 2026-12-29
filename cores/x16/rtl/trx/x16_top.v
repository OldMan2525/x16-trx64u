// x16_top: the Commander X16 core inside the LARGE (flat) build, what cores/x16/mono's layer2_x16.v wraps (shape of cores/snes/trx/snes_core.v).
//
// CLOCKS (clk_m = 25 MHz): host/top.v's mmcm_ddr (VCO 1000 MHz) has CLKOUT3 free; mono/host/top.v (tools/gen_mono.py) adds CLKOUT3_DIVIDE(40) -> BUFG
//   -> clk_m = exactly 25.000 MHz, the VGA pixel clock. clk_m is its own clock group in pins.xdc (like the other mmcm_ddr outputs): every crossing
//   in here is a 2-FF / 3-FF toggle synchroniser or a 'two samples agree' filter (the same shape as x16_regs, x16_win, x16_cache, x16_ddrx), so
//   no path between clk_m and cpu_clk / ui_clk / mclk / sys_clk is timed (the SNES core's xdc does the same; no set_max_delay is needed).
//   cpu_clk (100 MHz): app register window (x16_regs, fb regs); sys_clk: requests, keys, dummy raster; ui_clk (75 MHz): DDR2; mclk: audio.
//
// DDR2 (two separate host ports, so no arbitration in here - as in the SNES core, whose cache owns c_* and whose frame writer owns e_*):
//   c_* (real-time port)  <- x16_ddrx   ROM / low RAM / banked RAM of the machine behind x16_cache, X16_BASE byte 0x01000000, 3 MiB used
//   e_* (general port)    <- x16_pixw   the frame buffer (write only)
//
// SD CARD (x16_sd in x16_machine, see docs/DEVELOPMENT.md): regs 00C FEAT (b0 = size counts sectors), 180 SD_MOUNT, 184-187 SD_SIZE, 1A0 MBOX_STATUS, 1A4-1A7 MBOX_LBA,
//   1A8 MBOX_DONE (x16_regs). The staging sector is DDR2 byte 0x380000 of the core's region (X16_BASE + 0x380000: outside ROM 0, low RAM 0x80000, banked RAM
//   0x100000-0x17FFFF, frame buffers 0x900000+); its 32 lines move through a third, uncached job of x16_ddrx on c_* (x16_sdmv).
// FRAME BUFFER for the app (coreapp/cores/x16_regs.h): RGB565, little endian, 640 x 480, stride 1280 bytes per row, four buffers
//   FB_BASE   = 0x01900000 (regs 0C4-0C7, read only here)       FB_STRIDE = 0x00100000 (regs 0C8-0CB)       pixel (x,y) of buffer b at
//   FB_BASE + b*FB_STRIDE + y*1280 + x*2.   FB_LATEST (0C0): b7 valid, b1:0 newest complete buffer; FRAME_SEQ (0C1) changes with every picture;
//   0C2-0C3 FB_OVERRUNS. Pixel layer page 6 (0x6000-0x6FFF) is forwarded to the host as in the SNES core.
// REGISTERS (cw_*, cpu_clk): x16_regs (000-003 ID 'X16 ', 0A0 CTRL, 0A4 WBADD, 0B0.. diagnostics, 0F4-0F7 pads) plus here 004 CAPS 0xC0, 005 CAPS2 0x02,
//   008-00B BUILD, 020-027 DDR_CAL, 0C0-0CB frame buffer; everything else reads 0.
// AUDIO: x16_machine's 16-bit out_l/out_r (strobe ~48.83 kHz, clk_m) are held, crossed to mclk by 'two samples agree' and taken at every host
//   audio frame (48.003 kHz): x 128 into the 24 bit range, muted while held. The 1.7 % rate difference repeats a sample ~0.8 times a ms (inaudible hiss
//   at worst; a resampler is a later refinement).
`timescale 1ns / 1ps
module x16_top #(
    parameter [26:0] X16_BASE_W = 27'h0800000
) (
    input  wire        sys_clk,
    input  wire        sys_rst,
    input  wire        cpu_clk,
    input  wire        cpu_rst,
    input  wire        clk_m,                       // 25 MHz, own clock group
    input  wire        mclk,
    input  wire        ui_clk,
    input  wire        ui_rst,
    input  wire        reset_req,                   // sys_clk, level
    input  wire        halt_req,                    // sys_clk
    output wire        halted,                      // sys_clk
    output wire        running,                     // sys_clk
    output wire        iec_atn_o, iec_clk_o, iec_data_o,   // IEC, clk_m, 1 = released (x16_machine)
    input  wire        iec_clk_i, iec_data_i,              // IEC lines, clk_m, 1 = high
    input  wire [63:0] c64_keys,                    // sys_clk, index col*8+row
    output wire [9:0]  pix_x,
    output wire [8:0]  pix_y,
    output wire        av_v60,                      // sys_clk: the 60 Hz bit (VID b0), synchronised; the A/V port's scan-out standard (layer 2 av_v60)
    input  wire        audio_sample_en,             // mclk
    output reg  signed [23:0] audio_l = 24'sd0,
    output reg  signed [23:0] audio_r = 24'sd0,
    input  wire        cw_we, cw_re,
    input  wire [16:0] cw_addr,
    input  wire [7:0]  cw_wdata,
    output wire [7:0]  cw_rdata,
    output wire        cw_ack,
    output wire        px_we, px_re,
    input  wire [7:0]  px_rdata,
    input  wire [31:0] build,
    input  wire [63:0] ddr_cal,
    // the app's RAM window (cpu_clk)
    input  wire        dma_req_tgl,
    input  wire [15:0] dma_addr,
    input  wire        dma_we,
    input  wire [7:0]  dma_wdata,
    input  wire        dma_rom,
    output wire        dma_done_tgl,
    output wire [7:0]  dma_rdata_q,
    output wire [31:0] j_rdata,
    // e_* : frame writer (ui_clk)
    output wire [26:0] e_addr, output wire [2:0] e_cmd, output wire e_en, input wire e_rdy,
    output wire [127:0] e_wdf_data, output wire [15:0] e_wdf_mask, output wire e_wdf_wren,
    // c_* : machine memory (ui_clk)
    output wire [26:0] c_addr, output wire [2:0] c_cmd, output wire c_en, input wire c_rdy,
    output wire [127:0] c_wdf_data, output wire [15:0] c_wdf_mask, output wire c_wdf_wren,
    input  wire [127:0] c_rd_data, input wire c_rd_valid
);
    // ---------------------------------------------------------------- register block (cpu_clk)
    wire        m_reset, m_cpu_sel, m_hold, m_run; wire [1:0] m_speed; wire [1:0] m_ram_size; wire m_vpace; wire v60_c;
    wire [13:0] m_wbadd;
    wire [15:0] m_pad1, m_pad2;
    wire m_ms_stb; wire [7:0] m_ms_dx, m_ms_dy; wire [2:0] m_ms_btn;
    wire        m_sd_present, sd_pend, sd_wr, sd_ack_tgl; wire [31:0] m_sd_sectors, sd_lba; wire [3:0] sd_seq, sd_ack_tag;
    wire [15:0] st_addr;
    wire [31:0] st_dev, st_hit, st_miss;
    wire [7:0]  rg_rdata;
    wire        rg_ack;
    wire mhold;                                     // machine held: app pause or host halt (assigned below)
    x16_regs regs (
        .clk(cpu_clk), .we(cw_we), .re(cw_re), .addr(cw_addr), .wdata(cw_wdata), .rdata(rg_rdata), .ack(rg_ack), .clk_m(clk_m),
        .m_reset(m_reset), .m_cpu_sel(m_cpu_sel), .m_speed(m_speed), .m_vpace(m_vpace), .v60(v60_c), .m_hold(m_hold), .m_run(m_run), .m_ram_size(m_ram_size), .m_wbadd(m_wbadd),
        .m_pad1(m_pad1), .m_pad2(m_pad2), .m_ms_stb(m_ms_stb), .m_ms_dx(m_ms_dx), .m_ms_dy(m_ms_dy), .m_ms_btn(m_ms_btn),
        .m_sd_present(m_sd_present), .m_sd_sectors(m_sd_sectors), .sd_pend(sd_pend), .sd_wr(sd_wr), .sd_seq(sd_seq), .sd_lba(sd_lba),
        .sd_ack_tgl(sd_ack_tgl), .sd_ack_tag(sd_ack_tag), .st_addr(st_addr), .st_dev_cyc(st_dev), .st_hit(st_hit), .st_miss(st_miss), .st_paused(mhold));
    // frame-buffer / caps / build / calibration registers and the pixel-layer forward; they answer in the same clock as x16_regs (q registered)
    wire        sel0 = !cw_addr[16] && cw_addr[15:12] == 4'h0;
    wire        sel6 = !cw_addr[16] && cw_addr[15:12] == 4'h6;
    assign px_we = cw_we & sel6;
    assign px_re = cw_re & sel6;
    wire [7:0]  fb_latest, fb_seq; wire [15:0] fb_over;
    (* ASYNC_REG = "TRUE" *) reg [31:0] f_a = 32'd0, f_b = 32'd0; reg [31:0] f_q = 32'd0;
    always @(posedge cpu_clk) begin f_a <= {fb_over, fb_seq, fb_latest}; f_b <= f_a; if (f_a == f_b) f_q <= f_b; end
    reg [7:0] q2 = 8'd0; reg own = 1'b0, p6 = 1'b0;
    localparam [31:0] FB_BASE = 32'h01900000, FB_STRIDE = 32'h00100000;
    always @(posedge cpu_clk) begin
        if (cw_re) begin                         // held until the next read, as x16_regs' q
            own <= 1'b0; p6 <= sel6;
            if (sel0) case (cw_addr[11:0])
                12'h004: begin q2 <= 8'hC0; own <= 1'b1; end
                12'h005: begin q2 <= 8'h02; own <= 1'b1; end
                12'h008: begin q2 <= build[7:0];   own <= 1'b1; end
                12'h009: begin q2 <= build[15:8];  own <= 1'b1; end
                12'h00A: begin q2 <= build[23:16]; own <= 1'b1; end
                12'h00B: begin q2 <= build[31:24]; own <= 1'b1; end
                12'h020, 12'h021, 12'h022, 12'h023, 12'h024, 12'h025, 12'h026, 12'h027:
                    begin q2 <= ddr_cal[{cw_addr[2:0], 3'd0} +: 8]; own <= 1'b1; end
                12'h0C0: begin q2 <= f_q[7:0];   own <= 1'b1; end
                12'h0C1: begin q2 <= f_q[15:8];  own <= 1'b1; end
                12'h0C2: begin q2 <= f_q[23:16]; own <= 1'b1; end
                12'h0C3: begin q2 <= f_q[31:24]; own <= 1'b1; end
                12'h0C4: begin q2 <= FB_BASE[7:0];    own <= 1'b1; end
                12'h0C5: begin q2 <= FB_BASE[15:8];   own <= 1'b1; end
                12'h0C6: begin q2 <= FB_BASE[23:16];  own <= 1'b1; end
                12'h0C7: begin q2 <= FB_BASE[31:24];  own <= 1'b1; end
                12'h0C8: begin q2 <= FB_STRIDE[7:0];  own <= 1'b1; end
                12'h0C9: begin q2 <= FB_STRIDE[15:8]; own <= 1'b1; end
                12'h0CA: begin q2 <= FB_STRIDE[23:16]; own <= 1'b1; end
                12'h0CB: begin q2 <= FB_STRIDE[31:24]; own <= 1'b1; end
                default: ;
            endcase
        end
    end
    assign cw_rdata = p6 ? px_rdata : (own ? q2 : rg_rdata);
    assign cw_ack = rg_ack;
    assign j_rdata = {16'd0, st_addr};

    // ---------------------------------------------------------------- requests and keys into clk_m
    (* ASYNC_REG = "TRUE" *) reg [1:0] rq_s = 2'b11, ht_s = 2'b00, rs_s = 2'b11;
    always @(posedge clk_m) begin
        rq_s <= {rq_s[0], reset_req | sys_rst};
        ht_s <= {ht_s[0], halt_req};
        rs_s <= {rs_s[0], cpu_rst};
    end
    wire mreset = m_reset | rq_s[1];
    assign mhold = m_hold | ht_s[1];
    (* ASYNC_REG = "TRUE" *) reg [63:0] k_a = 64'd0, k_b = 64'd0; reg [63:0] k_r = 64'd0;
    always @(posedge clk_m) begin k_a <= c64_keys; k_b <= k_a; if (k_a == k_b) k_r <= k_b; end
    // SHIFT LOCK glitch filter: the host app's hotkey poll (host-app/software/hostapp/menukeys.cc menukeys_sample, and Gideon's
    // keyboard_c64.cc scan) writes BLING_RX_FLAGS = 1 then 0 each time it runs, which takes a locked SHIFT LOCK out of the matrix for a moment.
    // A matrix-reading core never sees that; here every blip became a SHIFT up/down event pair queued for the KERNAL (one event per frame),
    // which delayed keys by ~200 ms and sometimes typed them unshifted. Left SHIFT (index 15, also SHIFT LOCK) is reported released only
    // after it has read up for 20 ms without a break.
    localparam integer LS_HOLD = 25000000 / 50;     // 20 ms of clk_m
    reg [19:0] ls_cnt = 20'd0; reg ls_f = 1'b0;
    always @(posedge clk_m)
        if (k_r[15]) begin ls_f <= 1'b1; ls_cnt <= 20'd0; end
        else if (ls_f) begin if (ls_cnt == LS_HOLD[19:0]) ls_f <= 1'b0; else ls_cnt <= ls_cnt + 20'd1; end
    wire [63:0] k_q = {k_r[63:16], k_r[15] | ls_f, k_r[14:0]};
    // Keys typed in the app menu must not reach the X16: while the machine is held (menu / freeze / pause) the matrix reads all up, and after
    // the hold every key that is still down stays blocked until it has been released once (the key that closed the menu types nothing).
    // Modifiers are never blocked (LSHIFT 15 = also SHIFT LOCK, RSHIFT 52, CTRL 58, C= 61): a locked SHIFT LOCK must keep working.
    localparam [63:0] K_MODS = (64'd1 << 15) | (64'd1 << 52) | (64'd1 << 58) | (64'd1 << 61);
    reg [63:0] k_blk = 64'd0;
    always @(posedge clk_m) if (mhold) k_blk <= ~K_MODS; else k_blk <= k_blk & k_q;
    wire [63:0] k_m = mhold ? 64'd0 : (k_q & ~k_blk);

    // ---------------------------------------------------------------- the machine
    wire        s_req_tgl, s_done_tgl, sw_req_tgl, sw_done_tgl;
    wire [19:0] s_req_line; wire [127:0] fill; wire [23:0] sw_req_addr; wire [7:0] sw_req_data;
    wire [3:0]  vr, vg, vb; wire hs, vs, de, ls, fs;
    wire signed [15:0] out_l, out_r; wire out_strobe;
    wire        m_done, dmar_unused;
    wire        q_req_tgl, q_req_we, q_done_tgl; wire [19:0] q_req_line; wire [127:0] q_req_data, q_rdata;
    wire [7:0]  m_dma_rdata;
    x16_machine mach (
        .clk(clk_m), .reset(mreset), .rst_mem(rs_s[1]), .run(m_run), .ram_size(m_ram_size), .cpu_sel(m_cpu_sel), .speed(m_speed), .vpace(m_vpace), .hold(mhold),
        .keys(k_m), .pad1(m_pad1), .pad2(m_pad2), .ms_stb(m_ms_stb), .ms_dx(m_ms_dx), .ms_dy(m_ms_dy), .ms_btn(m_ms_btn),
        .iec_atn_o(iec_atn_o), .iec_clk_o(iec_clk_o), .iec_data_o(iec_data_o), .iec_clk_i(iec_clk_i), .iec_data_i(iec_data_i),
        .dma_req_tgl(dma_req_tgl), .dma_addr(dma_addr), .dma_we(dma_we), .dma_wdata(dma_wdata), .dma_rom(dma_rom), .wbadd(m_wbadd),
        .dma_done_tgl(m_done), .dma_rdata(m_dma_rdata),
        .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl), .fill(fill),
        .sd_present(m_sd_present), .sd_sectors(m_sd_sectors), .sd_pend(sd_pend), .sd_wr(sd_wr), .sd_seq(sd_seq), .sd_lba(sd_lba),
        .sd_ack_tgl(sd_ack_tgl), .sd_ack_tag(sd_ack_tag),
        .q_req_tgl(q_req_tgl), .q_req_line(q_req_line), .q_req_we(q_req_we), .q_req_data(q_req_data), .q_done_tgl(q_done_tgl), .q_rdata(q_rdata),
        .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data), .sw_done_tgl(sw_done_tgl),
        .vr(vr), .vg(vg), .vb(vb), .hsync(hs), .vsync(vs), .de(de), .line_start(ls), .frame_start(fs),
        .out_l(out_l), .out_r(out_r), .out_strobe(out_strobe),
        .dbg_addr(st_addr), .dbg_dev_cyc(st_dev), .dbg_hit(st_hit), .dbg_miss(st_miss));
    // window answer back to cpu_clk: done toggle (3 FF, then two clocks later so rdata has been sampled), data registered
    (* ASYNC_REG = "TRUE" *) reg [2:0] dn_s = 3'b000; reg [1:0] dn_d = 2'b00; reg [7:0] rd_q = 8'd0;
    always @(posedge cpu_clk) begin dn_s <= {dn_s[1:0], m_done}; dn_d <= {dn_d[0], dn_s[2]}; rd_q <= m_dma_rdata; end
    assign dma_done_tgl = dn_d[1];
    assign dma_rdata_q = rd_q;

    // ---------------------------------------------------------------- DDR2: machine memory on c_*
    wire d_owns; wire [127:0] d_wdata; wire [15:0] d_wmask; wire d_wren;
    x16_ddrx #(.X16_BASE_W(X16_BASE_W)) ddrx (
        .ui_clk(ui_clk), .ui_rst(ui_rst), .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl),
        .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data), .sw_done_tgl(sw_done_tgl), .fill(fill),
        .sd_req_tgl(q_req_tgl), .sd_req_line(q_req_line), .sd_req_we(q_req_we), .sd_req_data(q_req_data), .sd_done_tgl(q_done_tgl), .sd_rdata(q_rdata),
        .owns(d_owns), .en(c_en), .cmd(c_cmd), .addr(c_addr), .wdata(c_wdf_data), .wmask(c_wdf_mask), .wren(c_wdf_wren),
        .rdy(c_rdy), .rd_valid(c_rd_valid), .rd_data(c_rd_data));

    // ---------------------------------------------------------------- frame writer on e_*
    wire quiet, frame_tgl;
    x16_pixw pixw (
        .clk(clk_m), .rst(rs_s[1]), .vr(vr), .vg(vg), .vb(vb), .de(de), .line_start(ls), .frame_start(fs),
        .quiet(quiet), .frame_tgl(frame_tgl), .latest(fb_latest), .seq(fb_seq), .overruns(fb_over),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy),
        .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren));

    // ---------------------------------------------------------------- audio: clk_m -> mclk
    // the machine's 16 bit mix (vera + ym) / 2 fills the 24 bit output: it cannot clip here, and the host's master volume (100 % = unchanged) comes behind it. Up to v0.3.10.1 it was half of this.
    reg signed [15:0] hl = 16'sd0, hr = 16'sd0;
    always @(posedge clk_m) if (out_strobe) begin hl <= out_l; hr <= out_r; end
    (* ASYNC_REG = "TRUE" *) reg [31:0] a_a = 32'd0, a_b = 32'd0; reg [31:0] a_q = 32'd0;
    (* ASYNC_REG = "TRUE" *) reg [1:0] mh_s = 2'b11;
    wire [23:0] nal = mh_s[1] ? 24'sd0 : {a_q[31:16], 8'd0};
    wire [23:0] nar = mh_s[1] ? 24'sd0 : {a_q[15:0], 8'd0};
    always @(posedge mclk) begin
        a_a <= {hl, hr}; a_b <= a_a; if (a_a == a_b) a_q <= a_b;
        mh_s <= {mh_s[0], mhold | mreset};
        if (audio_sample_en) begin
            audio_l <= nal;
            audio_r <= nar;
        end
    end

    // ---------------------------------------------------------------- state back to sys_clk, dummy raster for the host scaler
    (* ASYNC_REG = "TRUE" *) reg [1:0] hd_s = 2'b00, rn_s = 2'b00, qt_s = 2'b00;
    reg hd_m = 1'b0;
    always @(posedge clk_m) hd_m <= mhold;
    always @(posedge sys_clk) begin hd_s <= {hd_s[0], hd_m}; rn_s <= {rn_s[0], ~mreset & m_run}; qt_s <= {qt_s[0], quiet}; end
    assign halted  = hd_s[1] & qt_s[1];
    assign running = rn_s[1];
    // the idle raster the host's A/V port and menu lock to (T259 D38: av_rgb runs 60 Hz when the raster has fewer than 288 lines): one dot = 4 sys_clk,
    // 60 Hz: 501 x 263 (2004 x 263 sys_clk = 59.82 Hz), 50 Hz: 504 x 312 (2016 x 312 = 50.12 Hz); 10 bit counters (518 does not fit in 9 bits).
    // The bit is the app's own register VID (x16_regs 0A3), not vmode_sys: picture_set_system does not move vmode_sys (rix notes/large-core-60hz-menu-recipe.md).
    (* ASYNC_REG = "TRUE" *) reg [1:0] v60_s = 2'b11;
    reg [1:0] dph = 2'd0; reg [9:0] dx = 10'd0, dy = 10'd0;
    always @(posedge sys_clk) begin
        v60_s <= {v60_s[0], v60_c};
        dph <= dph + 2'd1;
        if (dph == 2'd3) begin
            if (dx == (v60_s[1] ? 10'd500 : 10'd503)) begin
                dx <= 10'd0;
                dy <= (dy >= (v60_s[1] ? 10'd262 : 10'd311)) ? 10'd0 : dy + 10'd1;
            end else dx <= dx + 10'd1;
        end
    end
    assign pix_x = dx;
    assign pix_y = dy[8:0];
    assign av_v60 = v60_s[1];
endmodule
