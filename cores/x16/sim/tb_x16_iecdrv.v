// IEC drive bench (run_iecdrv.sh, mk_iecrom.py): the real KERNAL's LISTEN of device 9 on the CPU, x16_machine -> the host's iec_bus -> board pins with a behavioural 1541-like device
// (pulls DATA 100 us after ATN, takes 8 bits, acks; +nodev=1: nobody there). +selftest=1 (issue #10): the internal 1541 is powered and still in its self test, so it pulls CLK and DATA all the time: behind x16_drvgate the KERNAL finds nobody; +nogate=1 = without the gate, it waits for ever.
// Expected KERNAL status ($0287): 00, or 80 (DEVICE NOT PRESENT) with +nodev=1. ROM from rom/rom_iec.hex.
`timescale 1ns / 1ps
module tb_x16_iecdrv;
    reg clk = 0, ui = 0; always #20 clk = ~clk; always #6.667 ui = ~ui;
    reg reset = 1, run = 0; reg cpu_sel = 0; reg [1:0] speed = 1;
    integer maxms = 20, vlog = 200, v_n = 0, via_n = 0, i2c_n = 0, d0_n = 0, cycn = 0, k;
    initial begin
        if ($value$plusargs("cpu_sel=%d", k)) cpu_sel = k;
        if ($value$plusargs("speed=%d", k)) speed = k;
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
    x16_machine m (.vpace(1'b0), .clk(clk), .reset(reset), .iec_atn_o(x_atn_o), .iec_clk_o(x_clk_o), .iec_data_o(x_data_o), .iec_clk_i(b_clk_i), .iec_data_i(b_data_i), .rst_mem(1'b0), .run(run), .ram_size(2'd0), .cpu_sel(cpu_sel), .speed(speed), .hold(1'b0), .keys(64'd0),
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
        $readmemh("rom/rom_iec.hex", ddr.mem, 0, 32767);
        repeat (20) @(posedge clk); reset <= 0; run <= 1;
    end
    // ---- board side of the IEC port (C64U pins: *_I = 1 while the line is low; *_O = 1 pulls it low) + iec_bus (host) + a behavioural 1541-like device (device 9)
    wire x_atn_o, x_clk_o, x_data_o, b_clk_i, b_data_i, b_atn_i, p_atn_o, p_clk_o, p_data_o;
    reg dev_clk = 0, dev_data = 0; reg nodev = 0; initial if ($value$plusargs("nodev=%d", k)) nodev = k;
    wire atn_low = p_atn_o, clk_low = p_clk_o | dev_clk, data_low = p_data_o | dev_data;
    reg selftest = 0, nogate = 0; wire h_clk, h_data;
    initial begin if ($value$plusargs("selftest=%d", k)) selftest = k; if ($value$plusargs("nogate=%d", k)) nogate = k; if (selftest) nodev = 1; end
    x16_drvgate drvgate (.clk(cpu), .rst(1'b0), .power(selftest), .drv_reset(1'b0), .clk_o(!selftest), .data_o(!selftest), .bus_clk_o(h_clk), .bus_data_o(h_data));
    wire g_clk = nogate ? !selftest : h_clk, g_data = nogate ? !selftest : h_data;
    iec_bus iecb (.clk(clk), .c64_atn_o(x_atn_o), .c64_clk_o(x_clk_o), .c64_data_o(x_data_o), .c64_atn_i(b_atn_i), .c64_clk_i(b_clk_i), .c64_data_i(b_data_i),
        .cpu_clk(cpu), .drv_clk_o(g_clk), .drv_data_o(g_data), .drv_atn_i(), .drv_clk_i(), .drv_data_i(),
        .port_off(1'b0), .port_atn_i(atn_low), .port_clk_i(clk_low), .port_data_i(data_low), .port_atn_o(p_atn_o), .port_clk_o(p_clk_o), .port_data_o(p_data_o));
    integer t_atn = 0, nb = 0, n_atn = 0, bi; reg [7:0] cmdb = 8'h00; integer expdev = 9;
    initial if ($value$plusargs("dev=%d", k)) expdev = k;
    always @(posedge atn_low) begin t_atn = $time; n_atn = n_atn + 1; $display("%0t ATN low", $time); end
    always @(negedge atn_low) $display("%0t ATN high", $time);
    always @(data_low) $display("%0t DATA %s (CLK %s)", $time, data_low ? "low" : "high", clk_low ? "low" : "high");
    always @(clk_low) $display("%0t CLK %s", $time, clk_low ? "low" : "high");
    initial forever begin
        @(posedge atn_low); #100000;
        if (!nodev) begin
            dev_data = 1;
            wait (!clk_low); #20000; dev_data = 0;
            for (bi = 0; bi < 8; bi = bi + 1) begin wait (clk_low); wait (!clk_low); cmdb[bi] = !data_low; end   // LSB first, line released = 1
            #30000; dev_data = 1;
            wait (!atn_low); #10000; dev_data = 0;
        end
    end
    // the stub (mk_iecrom.py) stores the KERNAL status ($0287) to VIA2 ORB ($9F10) when LISTEN returns
    always @(posedge clk) if (m.io_wr & m.via2_cs & (m.io_addr[3:0] == 4'h0)) begin
        $display("%0t LISTEN returned, status=%02h (%s)", $time, m.io_wdata, m.io_wdata[7] ? "DEVICE NOT PRESENT" : "ok");
        // device 8 with an SD card: CMDR-DOS takes it, the bus stays silent (no ATN, the model is never addressed); everything else goes to the bus as LISTEN dev (cmd byte $20|dev)
        if (mounted && expdev == 8) begin
            if (m.io_wdata == 8'h00 && n_atn == 0) $display("PASS tb_x16_iecdrv (SD present: DOS owns device 8, bus silent)"); else $display("FAIL tb_x16_iecdrv sd status=%02h atn=%0d", m.io_wdata, n_atn);
        end else if (m.io_wdata == (nodev ? 8'h80 : 8'h00) && n_atn == 1 && (nodev || cmdb == (8'h20 | expdev))) $display("PASS tb_x16_iecdrv (dev %0d on the bus, cmd byte %02h)", expdev, cmdb);
        else $display("FAIL tb_x16_iecdrv status=%02h atn=%0d cmd=%02h", m.io_wdata, n_atn, cmdb);
        #20000 $finish;
    end
    initial begin #(maxms * 1000000); $display("FAIL tb_x16_iecdrv timeout"); $finish; end
endmodule
