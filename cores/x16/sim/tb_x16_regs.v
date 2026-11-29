`timescale 1ns / 1ps
module tb_x16_regs;
    reg clk = 0, clk_m = 0; always #5 clk = ~clk; always #20 clk_m = ~clk_m;
    reg we = 0, re = 0; reg [16:0] a = 0; reg [7:0] wd = 0; wire [7:0] rd; wire ack;
    wire m_reset, m_cpu_sel, m_speed, m_hold, m_run; wire [10:0] m_wb; wire [15:0] m_p1, m_p2;
    reg [31:0] cyc = 32'h11223344;
    x16_regs d (.clk(clk), .we(we), .re(re), .addr(a), .wdata(wd), .rdata(rd), .ack(ack), .clk_m(clk_m), .m_reset(m_reset), .m_cpu_sel(m_cpu_sel),
        .m_speed(m_speed), .m_hold(m_hold), .m_run(m_run), .m_wbadd(m_wb), .m_pad1(m_p1), .m_pad2(m_p2),
        .st_addr(16'hFFFC), .st_dev_cyc(cyc), .st_hit(32'hA5A50001), .st_miss(32'h00000002), .st_paused(m_hold));
    integer errs = 0;
    task wr(input [11:0] o, input [7:0] v); begin @(posedge clk); a <= o; wd <= v; we <= 1; @(posedge clk); we <= 0; end endtask
    task chk(input [11:0] o, input [7:0] exp); begin @(posedge clk); a <= o; re <= 1; @(posedge clk); re <= 0; @(posedge clk); @(posedge clk);
        if (rd !== exp) begin errs = errs + 1; $display("rd %h got %h exp %h", o, rd, exp); end end endtask
    initial begin
        repeat (20) @(posedge clk);
        if (m_reset !== 1) begin errs = errs + 1; $display("reset default"); end
        chk(0, "X"); chk(1, "1"); chk(2, "6"); chk(3, "_");
        wr(12'h0A0, 8'h16); wr(12'h0A4, 8'h5A); wr(12'h0A5, 8'h07);
        wr(12'h0F4, 8'h34); wr(12'h0F6, 8'h78);
        repeat (20) @(posedge clk_m);
        if (m_p1 !== 16'h0000) begin errs = errs + 1; $display("pad committed early"); end
        wr(12'h0F5, 8'h12); wr(12'h0F7, 8'h56);
        repeat (20) @(posedge clk_m);
        if ({m_run, m_hold, m_speed, m_cpu_sel, m_reset} !== 5'b10110) begin errs = errs + 1; $display("ctrl %b", {m_run, m_hold, m_speed, m_cpu_sel, m_reset}); end
        if (m_wb !== 11'h75A || m_p1 !== 16'h1234 || m_p2 !== 16'h5678) begin errs = errs + 1; $display("wb/pad %h %h %h", m_wb, m_p1, m_p2); end
        chk(12'h0F4, 8'h34); chk(12'h0F5, 8'h12); chk(12'h0A5, 8'h07); chk(12'h0A0, 8'h16);
        chk(12'h0B0, 8'hFC); chk(12'h0B1, 8'hFF);
        chk(12'h0B4, 8'h44); chk(12'h0B5, 8'h33); chk(12'h0B6, 8'h22); chk(12'h0B7, 8'h11);
        chk(12'h0B8, 8'h01); chk(12'h0BB, 8'hA5); chk(12'h0BC, 8'h02); chk(12'h0BF, 8'h00);
        if (errs == 0) $display("PASS tb_x16_regs"); else $display("FAIL tb_x16_regs errs=%0d", errs); $finish;
    end
endmodule
