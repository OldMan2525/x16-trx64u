// tb_x16_kmouse: the REAL KERNAL mouse path against the real x16_regs -> x16_machine (x16_smc) chain. rom/rom_kmouse.hex (mk_kmouse_rom.py, LOCAL ROM) runs
// ps2data_init, mouse_config(1), then ps2data_fetch + mouse_scan + mouse_get in a loop and writes {EE, buttons, xl, xh, yl, yh, EF} to VIA2 ORA; this bench
// feeds the app's register writes (DX 0E0, DY 0E1 commits, BTN 0E2, exactly what coreapp/cores/x16.cc does) and checks the pointer follows.
`timescale 1ns / 1ps
module tb_x16_kmouse;
    reg clk = 0, ui = 0; always #20 clk = ~clk; always #6.667 ui = ~ui;
    reg reset = 1, run = 0; reg cpu_sel = 0; reg [1:0] speed = 1; integer maxms = 140, cycn = 0, errs = 0;
    initial if ($value$plusargs("maxms=%d", maxms)) ;
    wire s_req_tgl, s_done_tgl, sw_req_tgl, sw_done_tgl; wire [19:0] s_req_line; wire [127:0] fill; wire [23:0] sw_req_addr; wire [7:0] sw_req_data;
    wire [3:0] vr, vg, vb; wire hs, vs, de, ls, fs; wire signed [15:0] ol, orr; wire ostb;
    defparam m.vera.PALETTE_INIT = "../rtl/src/vera/palette_ram.mem";
    reg cpu = 0; always #5 cpu = ~cpu;
    reg rg_we = 0, rg_re = 0; reg [16:0] rg_a = 0; reg [7:0] rg_wd = 0; wire [7:0] rg_rd; wire ms_stb; wire [7:0] ms_dx, ms_dy; wire [2:0] ms_btn;
    wire sd_pend, sd_wr; wire [3:0] sd_seq; wire [31:0] sd_lba; wire q_tgl, q_we, q_dn; wire [19:0] q_line; wire [127:0] q_data, q_rdata;
    x16_regs regs (.clk(cpu), .we(rg_we), .re(rg_re), .addr(rg_a), .wdata(rg_wd), .rdata(rg_rd), .ack(), .clk_m(clk), .m_reset(), .m_cpu_sel(), .m_speed(), .m_hold(),
        .m_run(), .m_ram_size(), .m_wbadd(), .m_pad1(), .m_pad2(), .m_ms_stb(ms_stb), .m_ms_dx(ms_dx), .m_ms_dy(ms_dy), .m_ms_btn(ms_btn), .m_sd_present(), .m_sd_sectors(),
        .sd_pend(sd_pend), .sd_wr(sd_wr), .sd_seq(sd_seq), .sd_lba(sd_lba), .sd_ack_tgl(), .sd_ack_tag(), .st_addr(16'd0), .st_dev_cyc(32'd0), .st_hit(32'd0), .st_miss(32'd0), .st_paused(1'b0));
    task wr(input [11:0] a, input [7:0] v); begin @(posedge cpu); rg_a <= {5'd0, a}; rg_wd <= v; rg_we <= 1; @(posedge cpu); rg_we <= 0; repeat (4) @(posedge cpu); end endtask
    wire [15:0] dbg_addr; wire [31:0] dbg_dev, dbg_hit, dbg_miss;
    x16_machine m (.vpace(1'b0), .clk(clk), .reset(reset), .iec_clk_i(1'b1), .iec_data_i(1'b1), .rst_mem(1'b0), .run(run), .ram_size(2'd0), .cpu_sel(cpu_sel), .speed(speed), .hold(1'b0), .keys(64'd0),
        .pad1(16'd0), .pad2(16'd0), .ms_stb(ms_stb), .ms_dx(ms_dx), .ms_dy(ms_dy), .ms_btn(ms_btn), .dma_req_tgl(1'b0), .dma_addr(16'd0), .dma_we(1'b0), .dma_wdata(8'd0), .dma_rom(1'b0), .wbadd(14'd0),
        .dma_done_tgl(), .dma_rdata(), .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl), .fill(fill),
        .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data), .sw_done_tgl(sw_done_tgl),
        .sd_present(1'b0), .sd_sectors(32'd0), .sd_pend(sd_pend), .sd_wr(sd_wr), .sd_seq(sd_seq), .sd_lba(sd_lba), .sd_ack_tgl(1'b0), .sd_ack_tag(4'd0),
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
        $readmemh("rom/rom_kmouse.hex", ddr.mem, 0, 32767);
        repeat (20) @(posedge clk); reset <= 0; run <= 1;
    end
    // the stub's report: VIA2 ORA
    integer ntr = 0; reg [7:0] r [0:6]; integer rn = 0; reg [31:0] last = 0; integer nrep = 0; reg [7:0] lb; reg [15:0] lx, ly;
    reg signed [15:0] px, py; integer seen_first = 0;
    always @(posedge clk) begin
        cycn <= cycn + 1;
        if (m.io_wr & m.via2_cs & (m.io_addr[3:0] == 4'h1)) begin
            if (m.io_wdata == 8'hEE && rn == 0) begin r[0] = 8'hEE; rn = 1; end
            else if (rn >= 1 && rn <= 5) begin r[rn] = m.io_wdata; rn = rn + 1; end
            else if (rn == 6) begin
                if (m.io_wdata == 8'hEF) begin
                    px = {r[3], r[2]}; py = {r[5], r[4]};
                    if ({r[1], r[2], r[3], r[4], r[5]} != last[39:0] || nrep == 0) begin
                        $display("%0t ms: buttons=%0d x=%0d y=%0d", $time / 1000000, r[1], px, py); last[31:0] = 0;
                    end
                    last = {r[1], r[2], r[3], r[4]}; nrep = nrep + 1;
                end
                rn = 0;
            end else rn = 0;
        end
    end
    // stimulus: what the app does: DX, then DY (commits); BTN
    integer ex, ey;
    initial begin
        wait (nrep >= 3 && cycn > 0);
        $display("pointer at start: x=%0d y=%0d", px, py); ex = px; ey = py;
        wr(12'h0E0, 8'd10); wr(12'h0E1, 8'd5);
        repeat (400000) @(posedge clk);
        $display("after (+10,+5): x=%0d y=%0d (want %0d %0d)", px, py, ex + 10, ey + 5); if (px !== ex + 10 || py !== ey + 5) errs = errs + 1;
        ex = px; ey = py;
        wr(12'h0E0, 8'hFC); wr(12'h0E1, 8'hFE);
        repeat (400000) @(posedge clk);
        $display("after (-4,-2): x=%0d y=%0d (want %0d %0d)", px, py, ex - 4, ey - 2); if (px !== ex - 4 || py !== ey - 2) errs = errs + 1;
        wr(12'h0E2, 8'd1);
        repeat (400000) @(posedge clk);
        $display("buttons=%0d (want 1)", r[1]); if (r[1] !== 1) errs = errs + 1;
        ex = px; ey = py;                                            // a stream of small pairs while the KERNAL polls (what a real mouse makes)
        repeat (20) begin wr(12'h0E0, 8'd1); wr(12'h0E1, 8'hFF); repeat (30000) @(posedge clk); end
        repeat (400000) @(posedge clk);
        $display("after 20 x (+1,-1): x=%0d y=%0d (want %0d %0d)", px, py, ex + 20, ey - 20); if (px !== ex + 20 || py !== ey - 20) errs = errs + 1;
        if (errs == 0) $display("PASS tb_x16_kmouse"); else $display("FAIL tb_x16_kmouse errs=%0d", errs);
        $finish;
    end
    always @(posedge clk) if (cycn >= maxms * 25000) begin $display("FAIL tb_x16_kmouse timeout (reports %0d)", nrep); $finish; end
endmodule
