`timescale 1ns / 1ps
module tb_x16_regs;
    reg clk = 0, clk_m = 0; always #5 clk = ~clk; always #20 clk_m = ~clk_m;
    reg we = 0, re = 0; reg [16:0] a = 0; reg [7:0] wd = 0; wire [7:0] rd; wire ack;
    wire m_vp, v60; wire [1:0] m_rs; wire m_reset, m_cpu_sel, m_hold, m_run; wire [1:0] m_speed; wire [13:0] m_wb; wire [15:0] m_p1, m_p2;
    reg [31:0] cyc = 32'h11223344;
    wire m_mnt, atg; wire [31:0] m_sz; wire [3:0] atag; reg sdp = 1, sdw = 1; reg [3:0] sds = 4'hA; reg [31:0] sdl = 32'h89ABCDEF;
    x16_regs d (.clk(clk), .we(we), .re(re), .addr(a), .wdata(wd), .rdata(rd), .ack(ack), .clk_m(clk_m), .m_reset(m_reset), .m_cpu_sel(m_cpu_sel),
        .m_speed(m_speed), .m_vpace(m_vp), .v60(v60), .m_hold(m_hold), .m_run(m_run), .m_ram_size(m_rs), .m_wbadd(m_wb), .m_pad1(m_p1), .m_pad2(m_p2), .m_ms_stb(ms), .m_ms_dx(mdx), .m_ms_dy(mdy), .m_ms_btn(mbt), .m_sd_present(m_mnt), .m_sd_sectors(m_sz), .sd_pend(sdp), .sd_wr(sdw), .sd_seq(sds), .sd_lba(sdl), .sd_ack_tgl(atg), .sd_ack_tag(atag),
        .st_addr(16'hFFFC), .st_dev_cyc(cyc), .st_hit(32'hA5A50001), .st_miss(32'h00000002), .st_paused(m_hold));
    wire ms; wire [7:0] mdx, mdy; wire [2:0] mbt; integer nms = 0; always @(posedge clk_m) if (ms) nms = nms + 1;
    integer errs = 0;
    task wr(input [11:0] o, input [7:0] v); begin @(posedge clk); a <= o; wd <= v; we <= 1; @(posedge clk); we <= 0; end endtask
    task chk(input [11:0] o, input [7:0] exp); begin @(posedge clk); a <= o; re <= 1; @(posedge clk); re <= 0; @(posedge clk); @(posedge clk);
        if (rd !== exp) begin errs = errs + 1; $display("rd %h got %h exp %h", o, rd, exp); end end endtask
    initial begin
        repeat (20) @(posedge clk);
        if (m_reset !== 1) begin errs = errs + 1; $display("reset default"); end
        chk(0, "X"); chk(1, "1"); chk(2, "6"); chk(3, "_");
        wr(12'h0A0, 8'h16); wr(12'h0A4, 8'h5A); wr(12'h0A5, 8'h27);
        wr(12'h0F4, 8'h34); wr(12'h0F6, 8'h78);
        repeat (20) @(posedge clk_m);
        if (m_p1 !== 16'h0000) begin errs = errs + 1; $display("pad committed early"); end
        wr(12'h0F5, 8'h12); wr(12'h0F7, 8'h56);
        repeat (20) @(posedge clk_m);
        if ({m_run, m_hold, m_speed[0], m_cpu_sel, m_reset} !== 5'b10110) begin errs = errs + 1; $display("ctrl %b", {m_run, m_hold, m_speed[0], m_cpu_sel, m_reset}); end
        if (m_wb !== 14'h275A || m_p1 !== 16'h1234 || m_p2 !== 16'h5678) begin errs = errs + 1; $display("wb/pad %h %h %h", m_wb, m_p1, m_p2); end
        if (m_rs !== 2'd0) begin errs = errs + 1; $display("ram size default %b", m_rs); end
        chk(12'h0F4, 8'h34); chk(12'h0F5, 8'h12); chk(12'h0A5, 8'h27); chk(12'h0A0, 8'h16);
        chk(12'h0B0, 8'hFC); chk(12'h0B1, 8'hFF);
        chk(12'h0B4, 8'h44); chk(12'h0B5, 8'h33); chk(12'h0B6, 8'h22); chk(12'h0B7, 8'h11);
        chk(12'h0B8, 8'h01); chk(12'h0BB, 8'hA5); chk(12'h0BC, 8'h02); chk(12'h0BF, 8'h00);
        chk(12'h00C, 8'h01);
        wr(12'h180, 8'h01); wr(12'h184, 8'h78); wr(12'h185, 8'h56); wr(12'h186, 8'h34); wr(12'h187, 8'h12);
        repeat (20) @(posedge clk_m);
        if (m_mnt !== 1'b1 || m_sz !== 32'h12345678) begin errs = errs + 1; $display("sd mount/size %b %h", m_mnt, m_sz); end
        chk(12'h180, 8'h01); chk(12'h184, 8'h78); chk(12'h187, 8'h12);
        repeat (10) @(posedge clk);
        chk(12'h1A0, 8'hA3); chk(12'h1A4, 8'hEF); chk(12'h1A5, 8'hCD); chk(12'h1A6, 8'hAB); chk(12'h1A7, 8'h89);
        wr(12'h1A8, 8'hA0); @(posedge clk);
        if (atag !== 4'hA) begin errs = errs + 1; $display("ack tag %h", atag); end
        // mouse: DX stages, only the DY write commits (one strobe), buttons independent
        wr(12'h0E0, 8'hF6); repeat (20) @(posedge clk_m);
        if (nms !== 0) begin errs = errs + 1; $display("mouse strobe on DX"); end
        wr(12'h0E2, 8'h05); wr(12'h0E1, 8'h03); repeat (20) @(posedge clk_m);
        if (nms !== 1 || mdx !== 8'hF6 || mdy !== 8'h03 || mbt !== 3'b101) begin errs = errs + 1; $display("mouse pair n=%0d %h %h %b", nms, mdx, mdy, mbt); end
        wr(12'h0E0, 8'h7F); wr(12'h0E1, 8'h80); repeat (20) @(posedge clk_m);
        if (nms !== 2 || mdx !== 8'h7F || mdy !== 8'h80) begin errs = errs + 1; $display("mouse pair2 n=%0d %h %h", nms, mdx, mdy); end
        chk(12'h0E0, 8'h7F); chk(12'h0E1, 8'h80); chk(12'h0E2, 8'h05);
        // CTRL b6:5 = high RAM size, crossed into clk_m; independent of the other bits, read back
        wr(12'h0A0, 8'h36); repeat (20) @(posedge clk_m); if (m_rs !== 2'd1 || {m_run, m_hold, m_speed[0], m_cpu_sel, m_reset} !== 5'b10110) begin errs = errs + 1; $display("ram 1 %b", m_rs); end
        chk(12'h0A0, 8'h36);
        wr(12'h0A0, 8'h56); repeat (20) @(posedge clk_m); if (m_rs !== 2'd2) begin errs = errs + 1; $display("ram 2 %b", m_rs); end
        wr(12'h0A0, 8'h77); repeat (20) @(posedge clk_m); if (m_rs !== 2'd3 || m_reset !== 1'b1 || m_speed[0] !== 1'b1) begin errs = errs + 1; $display("ram 3 %b", m_rs); end
        wr(12'h0A0, 8'h01); repeat (20) @(posedge clk_m); if (m_rs !== 2'd0) begin errs = errs + 1; $display("ram back to 0 %b", m_rs); end
        // OPT (0A2) b0 = VERA pacing: default off, crossed into clk_m, read back, independent of CTRL
        if (m_vp !== 1'b0) begin errs = errs + 1; $display("vpace default"); end
        chk(12'h0A2, 8'h00); wr(12'h0A2, 8'hFF); repeat (20) @(posedge clk_m);
        if (m_vp !== 1'b1 || m_rs !== 2'd0 || m_reset !== 1'b1) begin errs = errs + 1; $display("vpace on %b", m_vp); end
        chk(12'h0A2, 8'h01); chk(12'h0A0, 8'h01);
        wr(12'h0A2, 8'h00); repeat (20) @(posedge clk_m); if (m_vp !== 1'b0) begin errs = errs + 1; $display("vpace off"); end
        // VID (0A3) b0 = 60 Hz raster: reset 1, own register (OPT and CTRL do not touch it)
        if (v60 !== 1'b1) begin errs = errs + 1; $display("v60 default"); end
        chk(12'h0A3, 8'h01); wr(12'h0A3, 8'hFE); @(posedge clk);
        if (v60 !== 1'b0) begin errs = errs + 1; $display("v60 off"); end
        chk(12'h0A3, 8'h00); chk(12'h0A2, 8'h00); wr(12'h0A2, 8'h01); wr(12'h0A3, 8'h01); @(posedge clk);
        if (v60 !== 1'b1) begin errs = errs + 1; $display("v60 on"); end
        wr(12'h0A2, 8'h00);
        if (errs == 0) $display("PASS tb_x16_regs"); else $display("FAIL tb_x16_regs errs=%0d", errs); $finish;
    end
endmodule
