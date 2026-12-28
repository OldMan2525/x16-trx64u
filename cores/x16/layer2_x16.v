// X16 (step 10): the Commander X16 (cores/x16/rtl: x16_top = x16_machine + x16_regs + x16_ddrx + x16_pixw + audio) as the layer-2 module of a LARGE core, derived
// from cores/snes/layer2_snes.v by cores/x16/tools/gen_mono.py: same ports plus clk_m (25 MHz, mono/host/top.v), x16_top instead of snes_core, the app's RAM
// window (dma_*) answered by the machine, everything the X16 does not have (cartridge slot, SID sockets, tape, paddles) tied idle as in the SNES core. The IEC bus (VIA1 port B) is the host's iec_bus to the C64U port, with the C64U's own 1541 (drive_l2, as cores/vc20) on it.
// Machine memory: DDR2 port c_*; picture: DDR2 port e_*; both documented in rtl/trx/x16_top.v.
`timescale 1ns / 1ps
module layer2_x16 #(
    parameter [25:0] REU_BASE = 26'h0800000
) (
    input  wire IEC_ATN_I,
    output wire IEC_ATN_O,
    input  wire IEC_CLOCK_I,
    output wire IEC_CLOCK_O,
    input  wire IEC_DATA_I,
    output wire IEC_DATA_O,
    output wire SLOT_ADDRDIR,
    output wire SLOT_ADDROEn,
    output wire SLOT_BA,
    input  wire [7:0] SLOT_DATA,
    output wire SLOT_DATADIR,
    output wire SLOT_DATAOEn,
    input  wire SLOT_DMAn,
    output wire SLOT_DOTCLK,
    input  wire SLOT_EXROMn,
    input  wire SLOT_GAMEn,
    output wire SLOT_IO1n,
    output wire SLOT_IO2n,
    input  wire SLOT_IRQn,
    input  wire SLOT_NMIn,
    output wire SLOT_PHI2,
    output wire SLOT_ROMHn,
    output wire SLOT_ROMLn,
    input  wire SLOT_RST_I,
    output wire [15:0] ap_addr,
    input  wire ap_gnt,
    output wire ap_req,
    output wire [7:0] ap_wdata,
    input  wire app_cart_force_tgl,
    input  wire app_cart_kill_tgl,
    input  wire app_pause,
    input  wire [5:0] app_s2,
    input  wire app_stop,
    output wire signed [23:0] audio_l,
    output wire signed [23:0] audio_r,
    input  wire audio_sample_en,
    input  wire [7:0] bus_m_s2,
    output wire c64_atn_o,
    output wire c64_ce,
    output wire c64_clk_o,
    output wire c64_data_o,
    input  wire c64_freeze,
    input  wire c64_gclk,
    input  wire c64_halt_req,
    output wire c64_halted,
    input  wire [4:0] c64_joy1,
    input  wire [4:0] c64_joy2,
    input  wire [63:0] c64_keys,
    output wire [4:0] c64_leds,
    input  wire c64_restore,
    output wire [26:0] c_addr,
    output wire [2:0] c_cmd,
    output wire c_en,
    input  wire [127:0] c_rd_data,
    input  wire c_rd_valid,
    input  wire c_rdy,
    output wire [127:0] c_wdf_data,
    output wire [15:0] c_wdf_mask,
    input  wire c_wdf_rdy,
    output wire c_wdf_wren,
    output wire cart_active,
    input  wire [7:0] cart_type_s2,
    input  wire core_reset_req,
    input  wire clk_m,
    input  wire cpu_clk,
    input  wire cpu_rst,
    input  wire [9:0] cram_addr,
    output wire [3:0] cram_rdata,
    output wire cw_ack,
    input  wire [16:0] cw_addr,
    output wire cw_irq,
    output wire [7:0] cw_rdata,
    input  wire cw_re,
    input  wire [7:0] cw_wdata,
    input  wire cw_we,
    output wire [7:0] d7ff_data,
    output wire d7ff_ev,
    input  wire [23:0] dbg_addr,
    output wire dbg_ev,
    output wire dbg_own,
    input  wire dbg_re,
    output wire dbg_stop,
    input  wire dbg_trx_sel,
    input  wire [31:0] dbg_wdata,
    input  wire dbg_we,
    input  wire [63:0] ddr_cal,
    input  wire ddr_calib,
    input  wire [15:0] dma_addr,
    input  wire dma_bus,
    output wire dma_done_tgl,
    output wire [7:0] dma_rdata_q,
    input  wire dma_req_tgl,
    input  wire dma_rom,
    input  wire [7:0] dma_wdata,
    input  wire dma_we,
    output wire [255:0] drive_dbg,
    output wire [2:0] drive_leds_n,
    output wire [25:0] drv_addr,
    output wire [3:0] drv_be,
    input  wire drv_c64_rst_n,
    input  wire drv_c64_stop,
    output wire drv_clk_o,
    output wire drv_data_o,
    input  wire [127:0] drv_done_rdata,
    input  wire drv_done_tgl,
    input  wire [1:0] drv_halt_s,
    output wire drv_io_ack,
    input  wire [23:0] drv_io_addr,
    output wire drv_io_nc,
    input  wire drv_io_rd,
    output wire [7:0] drv_io_rdata,
    input  wire [7:0] drv_io_wdata,
    input  wire drv_io_wr,
    input  wire drv_t16,
    input  wire drv_t1k,
    input  wire drv_t4,
    output wire drv_tgl,
    output wire [31:0] drv_wdata,
    output wire drv_we,
    output wire [26:0] e_addr,
    output wire [2:0] e_cmd,
    output wire e_en,
    input  wire e_rd_valid,
    input  wire e_rdy,
    output wire [127:0] e_wdf_data,
    output wire [15:0] e_wdf_mask,
    output wire e_wdf_wren,
    output wire gate_frz,
    output wire gcr_io_ack,
    input  wire [23:0] gcr_io_addr,
    output wire gcr_io_nc,
    input  wire gcr_io_rd,
    output wire [7:0] gcr_io_rdata,
    input  wire [7:0] gcr_io_wdata,
    input  wire gcr_io_wr,
    input  wire iec_port_off,
    input  wire iec_rst_n_cpu,
    input  wire [4:0] machine_ctl,
    input  wire [1:0] mc_halt_s,
    input  wire mclk,
    input  wire mclk_rst,
    output wire [3:0] pix_color,
    output wire [9:0] pix_x,
    output wire [8:0] pix_y,
    input  wire [15:0] port_addr,
    input  wire port_req,
    input  wire port_rom,
    input  wire [7:0] port_wdata,
    input  wire port_we,
    input  wire px_ev_flip,
    input  wire px_ev_vsync,
    input  wire [7:0] px_rdata,
    output wire px_re,
    output wire px_we,
    output wire [7:0] ram_rdata,
    output wire [23:0] reu_cmd_addr,
    input  wire reu_cmd_ready,
    output wire reu_cmd_valid,
    output wire reu_cmd_we,
    input  wire [15:0] reu_rdata,
    input  wire reu_rdata_valid,
    input  wire [3:0] reu_s2,
    output wire [15:0] reu_wdata,
    output wire [1:0] reu_wdata_we,
    input  wire sid2x_clk,
    input  wire [15:0] sid_base,
    input  wire [3:0] sid_digi,
    input  wire [31:0] sid_gains,
    input  wire [31:0] sid_gains2,
    input  wire [4:0] sid_lv_addr,
    output wire [7:0] sid_lv_data,
    input  wire [15:0] sid_mask,
    input  wire [1:0] sid_res,
    input  wire [2:0] sid_split,
    input  wire [1:0] sid_waves,
    input  wire [11:0] sidcv_addr,
    input  wire [7:0] sidcv_wdata,
    input  wire sidcv_we,
    output wire [15:0] slot_a,
    output wire slot_ahi_t,
    output wire [7:0] slot_d_o,
    output wire slot_d_t,
    output wire slot_rst_o,
    output wire slot_rw,
    input  wire smp_en,
    output wire [26:0] smp_f_addr,
    input  wire [31:0] smp_f_data,
    input  wire smp_f_done_tgl,
    output wire smp_f_tgl,
    input  wire [25:0] snp_addr,
    input  wire [3:0] snp_be,
    input  wire [7:0] snp_dack_tag,
    input  wire snp_rack,
    input  wire [7:0] snp_rack_tag,
    input  wire [31:0] snp_rdata,
    input  wire snp_req,
    input  wire snp_rwn,
    input  wire [7:0] snp_tag,
    input  wire [31:0] snp_wdata,
    input  wire stop_tgl,
    input  wire sys_clk,
    input  wire sys_rst,
    output wire [31:0] trx_j_rdata,
    output wire trx_j_rvalid,
    input  wire [7:0] turbo_en,
    input  wire [7:0] turbo_prefer,
    input  wire turbo_upd,
    output wire [15:0] tx_view,
    input  wire adc_bclk,
    input  wire adc_lrck,
    input  wire adc_sdo,
    input  wire c2n_motor_i,
    output wire c2n_motor_en,
    output wire c2n_motor_o,
    input  wire c2n_read_i,
    output wire c2n_read_en,
    output wire c2n_read_o,
    input  wire c2n_sense_i,
    output wire c2n_sense_o,
    input  wire c2n_write_i,
    output wire c2n_write_en,
    output wire c2n_write_o,
    input  wire [31:0] host_caps,
    input  wire [3:0] paddle_cmp_i,
    output wire paddle_adj_en,
    output wire paddle_adj_o,
    output wire paddle_dis_en,
    output wire paddle_dis_o,
    output wire [7:0] pp_data,
    output wire pp_eof,
    input  wire pp_grant,
    input  wire pp_ready,
    output wire pp_req,
    output wire pp_valid,
    output wire sid_sock1_n,
    output wire sid_sock2_n,
    output wire sid_sock_addr,
    input  wire ui_clk,
    input  wire ui_rst,
    input  wire [31:0] usr_access,
    input  wire [1:0] vmode_sys,
    output wire [9:0] win_cram_addr,
    output wire win_cram_use,
    output wire [15:0] win_port_addr,
    output wire win_port_rom,
    output wire win_port_use,
    output wire [7:0] win_port_wdata,
    output wire win_port_we,
    // T259 D30 (the flat build only, mono/core.toml layer2_extra): the machine's 60 Hz setting, the standard of the A/V port's scan-out (hdmi_out.v)
    output wire av_v60
);

    // Freeze (T83 Q6 as changed, T85, D10: choosing Freeze must freeze): the contract's machine pause stops the whole machine, with no CPU-only pause to
    // fall back to (gate_frz is set, as in the Amiga's layer). The application's C64_STOP arrives as app_stop; c64_halt_req = machine_ctl[3] | (app_stop &
    // app_pause) with app_pause = gate_frz & !machine_ctl[4] (top.v). mc_halt_s[1] (a System Mode switch) and machine_ctl[1] (the JTAG CPU pause) hold the
    // machine as well. The request stops the machine's clock enable at the next tick. c64_halted answers when the machine is held and the picture writer
    // has nothing on its way to the DDR2 (snes_core `halted`).
    wire n_running, n_halted;
    wire x_atn_o, x_clk_o, x_data_o, x_clk_i, x_data_i;           // IEC, clk_m, 1 = high / released
    x16_top #(.X16_BASE_W(27'h0800000)) x16 (
        .sys_clk(sys_clk), .sys_rst(sys_rst), .cpu_clk(cpu_clk), .cpu_rst(cpu_rst), .clk_m(clk_m), .mclk(mclk), .ui_clk(ui_clk), .ui_rst(ui_rst),
        .reset_req(core_reset_req), .halt_req(c64_halt_req | mc_halt_s[1] | machine_ctl[1]), .halted(n_halted), .running(n_running),
        .c64_keys(c64_keys), .pix_x(pix_x), .pix_y(pix_y), .av_v60(av_v60), .audio_sample_en(audio_sample_en), .audio_l(audio_l), .audio_r(audio_r),
        .cw_we(cw_we), .cw_re(cw_re), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(cw_rdata), .cw_ack(cw_ack),
        .px_we(px_we), .px_re(px_re), .px_rdata(px_rdata), .build(usr_access), .ddr_cal(ddr_cal),
        .dma_req_tgl(dma_req_tgl), .dma_addr(dma_addr), .dma_we(dma_we), .dma_wdata(dma_wdata), .dma_rom(dma_rom),
        .dma_done_tgl(dma_done_tgl), .dma_rdata_q(dma_rdata_q), .j_rdata(trx_j_rdata),
        .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask), .c_wdf_wren(c_wdf_wren),
        .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid),
        .iec_atn_o(x_atn_o), .iec_clk_o(x_clk_o), .iec_data_o(x_data_o), .iec_clk_i(x_clk_i), .iec_data_i(x_data_i));
    assign c64_halted = n_halted;
    assign c64_leds = {4'b0000, n_running};
    assign pix_color = 4'd0;
    assign cw_irq = 1'b0;
    assign trx_j_rvalid = 1'b1;

    // The application's RAM window (dma_*) is served by x16_top (the machine's ROM / RAM window, x16_win); the second port (port_*, win_port_*) is not used.
    assign ram_rdata = 8'd0;
    assign win_port_use = 1'b0;
    assign win_port_addr = 16'd0;
    assign win_port_rom = 1'b0;
    assign win_port_we = 1'b0;
    assign win_port_wdata = 8'd0;

    // the 1541 (as cores/vc20/layer2_vc20.v): the C64U's own drive, Gideon's drive_l2 (cache + memory in the DDR2 through the host's drive port drv_*, GCR / param windows
    // drv_io_* / gcr_io_*). Its IEC pins are on the drv side of the iec_bus below. Without a ROM image from the app it stays stopped / absent (the bus is released).
    // The default device number is 8 (the drive's own registers, set by the app): the X16's DOS keeps 8 for the SD card, cores/x16/PLAN.md.
    wire [2:0] drva_leds_n;
    drive_leds_map drv_led_map (.drv_leds_n(drva_leds_n), .drive_leds_n(drive_leds_n));
    // The drive's register bus enters through one register stage (as the VIC-20 core, T189 section 5): the host waits for the core's ack (65535-clock time-out).
    reg        drv_io_rd_q = 1'b0, drv_io_wr_q = 1'b0;
    reg [23:0] drv_io_addr_q = 24'd0;
    reg [7:0]  drv_io_wdata_q = 8'd0;
    always @(posedge cpu_clk) begin
        drv_io_rd_q    <= drv_io_rd & ~cpu_rst;
        drv_io_wr_q    <= drv_io_wr & ~cpu_rst;
        drv_io_addr_q  <= drv_io_addr;
        drv_io_wdata_q <= drv_io_wdata;
    end
    // Issue #10: until the drive's firmware runs (power-on, reset) its lines stay off the bus: the KERNAL's autoboot attempt would take them for an answer and wait for ever (x16_drvgate.v).
    // d_dbg[146:145] = the drive's power bit and its reset (c1541_drive's dbg_status in drive_unit.vhd's dbg, both cpu_clk).
    wire b_drv_atn_i, b_drv_clk_i, b_drv_data_i, d_clk_o, d_data_o, r_clk_o, r_data_o;
    wire [255:0] d_dbg;
    assign drive_dbg = d_dbg;
    x16_drvgate drvgate (.clk(cpu_clk), .rst(cpu_rst), .power(d_dbg[146]), .drv_reset(d_dbg[145]), .clk_o(r_clk_o), .data_o(r_data_o), .bus_clk_o(d_clk_o), .bus_data_o(d_data_o));
    assign drv_clk_o = d_clk_o;
    assign drv_data_o = d_data_o;
    drive_l2 drv (
        .clock(cpu_clk), .reset(cpu_rst), .tick_16MHz(drv_t16), .tick_4MHz(drv_t4), .tick_1kHz(drv_t1k),
        .drv_io_read(drv_io_rd_q), .drv_io_write(drv_io_wr_q), .drv_io_addr(drv_io_addr_q), .drv_io_wdata(drv_io_wdata_q),
        .drv_io_rdata(drv_io_rdata), .drv_io_ack(drv_io_ack), .drv_io_nc(drv_io_nc),
        .gcr_io_read(gcr_io_rd), .gcr_io_write(gcr_io_wr), .gcr_io_addr(gcr_io_addr), .gcr_io_wdata(gcr_io_wdata),
        .gcr_io_rdata(gcr_io_rdata), .gcr_io_ack(gcr_io_ack), .gcr_io_nc(gcr_io_nc),
        .dp_req_tgl(drv_tgl), .dp_addr(drv_addr), .dp_we(drv_we), .dp_wdata(drv_wdata), .dp_be(drv_be),
        .dp_done_tgl(drv_done_tgl), .dp_rdata(drv_done_rdata),
        .snoop_tag(snp_tag), .snoop_request(snp_req), .snoop_rwn(snp_rwn), .snoop_addr(snp_addr),
        .snoop_be(snp_be), .snoop_wdata(snp_wdata), .snoop_rdata(snp_rdata), .snoop_rack(snp_rack),
        .snoop_rack_tag(snp_rack_tag), .snoop_dack_tag(snp_dack_tag),
        .drive_stop(drv_c64_stop), .halt(1'b0), .c64_reset_n(drv_c64_rst_n), .iec_reset_n(iec_rst_n_cpu),
        .iec_atn_i(b_drv_atn_i), .iec_clk_i(b_drv_clk_i), .iec_data_i(b_drv_data_i),
        .iec_clk_o(r_clk_o), .iec_data_o(r_data_o), .leds_n(drva_leds_n),
        .dbg(d_dbg), .cpu_trace(), .cpu_trace_valid()
    );
    // IEC bus: VIA1 port B of the machine (clk_m) <-> the C64U's IEC port through the host's iec_bus (as cores/vc20): wired AND with the board pins, 2-flop synchronisers
    // into clk_m (inside iec_bus), port_off = the app / JTAG switch (and the host's decouple / port lock). The internal drive (drive_l2 above) is on the drv_* side. Levels: 1 = high; the
    // board pins are 1 = low (handled in iec_bus). The c64_*_o outputs are the machine's pulls, for the host's debug register 0x24.
    wire b_atn_i, b_clk_i, b_data_i;
    assign c64_atn_o = x_atn_o;
    assign c64_clk_o = x_clk_o;
    assign c64_data_o = x_data_o;
    assign x_clk_i = b_clk_i;
    assign x_data_i = b_data_i;
    iec_bus iec (
        .clk(clk_m), .c64_atn_o(x_atn_o), .c64_clk_o(x_clk_o), .c64_data_o(x_data_o),
        .c64_atn_i(b_atn_i), .c64_clk_i(b_clk_i), .c64_data_i(b_data_i),
        .cpu_clk(cpu_clk), .drv_clk_o(d_clk_o), .drv_data_o(d_data_o),
        .drv_atn_i(b_drv_atn_i), .drv_clk_i(b_drv_clk_i), .drv_data_i(b_drv_data_i),
        .port_off(iec_port_off),
        .port_atn_i(IEC_ATN_I), .port_clk_i(IEC_CLOCK_I), .port_data_i(IEC_DATA_I),
        .port_atn_o(IEC_ATN_O), .port_clk_o(IEC_CLOCK_O), .port_data_o(IEC_DATA_O)
    );

    // idle values of everything the SNES does not use (the decoupler's values, top.v)
    assign SLOT_ADDRDIR = 1'b1;
    assign SLOT_ADDROEn = 1'b1;
    assign SLOT_BA = 1'b1;
    assign SLOT_DATADIR = 1'b1;
    assign SLOT_DATAOEn = 1'b1;
    assign SLOT_DOTCLK = 'd0;
    assign SLOT_IO1n = 1'b1;
    assign SLOT_IO2n = 1'b1;
    assign SLOT_PHI2 = 'd0;
    assign SLOT_ROMHn = 1'b1;
    assign SLOT_ROMLn = 1'b1;
    assign ap_addr = 'd0;
    assign ap_req = 'd0;
    assign ap_wdata = 'd0;
    assign c64_ce = 1'b1;
    assign cart_active = 'd0;
    assign cram_rdata = 'd0;
    assign d7ff_data = 'd0;
    assign d7ff_ev = 'd0;
    assign dbg_ev = 'd0;
    assign dbg_own = 'd0;
    assign dbg_stop = 'd0;
    assign gate_frz = 1'b1;
    assign reu_cmd_addr = 'd0;
    assign reu_cmd_valid = 'd0;
    assign reu_cmd_we = 'd0;
    assign reu_wdata = 'd0;
    assign reu_wdata_we = 'd0;
    assign sid_lv_data = 'd0;
    assign slot_a = {16{1'b1}};
    assign slot_ahi_t = 1'b1;
    assign slot_d_o = {8{1'b1}};
    assign slot_d_t = 1'b1;
    assign slot_rst_o = 'd0;
    assign slot_rw = 1'b1;
    assign smp_f_addr = 'd0;
    assign smp_f_tgl = 'd0;
    assign tx_view = 'd0;
    // T103 contract v2: pins and the packet port, tied off (outputs idle, pads released, sockets deselected)
    assign c2n_motor_en = 1'b0;
    assign c2n_motor_o = 1'b0;
    assign c2n_read_en = 1'b0;
    assign c2n_read_o = 1'b0;
    assign c2n_sense_o = 1'b0;
    assign c2n_write_en = 1'b0;
    assign c2n_write_o = 1'b0;
    assign paddle_adj_en = 1'b0;
    assign paddle_adj_o = 1'b0;
    assign paddle_dis_en = 1'b0;
    assign paddle_dis_o = 1'b0;
    assign pp_data = 8'd0;
    assign pp_eof = 1'b0;
    assign pp_req = 1'b0;
    assign pp_valid = 1'b0;
    assign sid_sock1_n = 1'b1;
    assign sid_sock2_n = 1'b1;
    assign sid_sock_addr = 1'b0;
    assign win_cram_addr = 'd0;
    assign win_cram_use = 'd0;

endmodule
