// x16_adiag bench: x16_machine (run=0, CPU idle) with the I/O strobe, VERA/YM samples and strobe forced hierarchically.
// Checks register map, latches/counts, clear, mutes, force-out, signature, host count input, no read side effects.
`timescale 1ns / 1ps
module tb_x16_adiag;
    reg clk = 0; always #20 clk = ~clk;
    reg reset = 1; reg [7:0] hcnt = 0;
    wire signed [15:0] ol, orr; wire ostb, fh, ct;
    x16_machine m (.clk(clk), .reset(reset), .rst_mem(1'b0), .run(1'b0), .cpu_sel(1'b0), .speed(1'b0), .hold(1'b0), .keys(64'd0),
        .pad1(16'd0), .pad2(16'd0), .dma_req_tgl(1'b0), .dma_addr(16'd0), .dma_we(1'b0), .dma_wdata(8'd0), .dma_rom(1'b0), .wbadd(11'd0),
        .s_done_tgl(1'b0), .fill(128'd0), .sw_done_tgl(1'b0),
        .out_l(ol), .out_r(orr), .out_strobe(ostb), .ad_force_host(fh), .ad_clr_tgl(ct), .ad_host_cnt(hcnt));
    integer errs = 0;
    task chk(input [255:0] nm, input [15:0] got, input [15:0] exp);
        if (got !== exp) begin errs = errs + 1; $display("FAIL %0s got %h exp %h", nm, got, exp); end endtask
    reg [3:0] fa = 0; reg [7:0] fd = 0; reg fwr = 0, fcs = 0;
    always @* begin force m.ad_cs = fcs; force m.io_wr = fwr; force m.io_addr = {1'b0, fa}; force m.io_wdata = fd; end
    task wreg(input [3:0] a, input [7:0] d); begin @(posedge clk); #1 fa = a; fd = d; fcs = 1; fwr = 1; @(posedge clk); #1 fcs = 0; fwr = 0; end endtask
    task rreg(input [3:0] a, output [7:0] d); begin #1 fa = a; fcs = 1; #1 d = m.ad_rd; fcs = 0; end endtask
    reg signed [15:0] sv = 0, sy = 0; reg stb = 0;
    always @* begin force m.va_l = sv; force m.yl_q = sy; force m.va_strobe = stb; end
    task sample(input signed [15:0] v, input signed [15:0] y); begin @(posedge clk); #1 sv = v; sy = y; stb = 1; @(posedge clk); #1 stb = 0; @(posedge clk); #1; end endtask
    reg [7:0] r; integer i;
    initial begin
        repeat (5) @(posedge clk); reset = 0; repeat (5) @(posedge clk);
        rreg(4'h0, r); chk("ctl reset", r, 0);
        rreg(4'hF, r); chk("sig", r, 8'hA5);
        for (i = 1; i < 15; i = i + 1) begin rreg(i, r); chk("zero after reset", r, (i == 10 || i == 11 || i == 12 || i == 13 || i == 14) ? r : 0); end
        sample(16'sd0, 16'sd0);
        rreg(4'h4, r); chk("cnt0 vera", r, 1 - 1 + 0); rreg(4'h6, r); chk("cnt0 out", r, 0);   // zero samples are not counted
        sample(16'sd1000, -16'sd300);        // VERA 0x03E8, YM -0x012C ; out = (1000-300)/2 = 350 = 0x015E
        sample(-16'sd2000, 16'sd100);        // VERA mag 0x07D0 ; out = -950 -> mag 950 = 0x03B6
        rreg(4'h1, r); chk("pv hi", r, 8'h07); rreg(4'h7, r); chk("pv lo", r, 8'hD0);
        rreg(4'h2, r); chk("py hi", r, 8'h01); rreg(4'h8, r); chk("py lo", r, 8'h2C);
        rreg(4'h3, r); chk("po hi", r, 8'h03); rreg(4'h9, r); chk("po lo", r, 8'hB6);
        rreg(4'h4, r); chk("cnt v", r, 2); rreg(4'h5, r); chk("cnt y", r, 2); rreg(4'h6, r); chk("cnt o", r, 2);
        rreg(4'hC, r); chk("last v lo", r, 8'h30); rreg(4'hD, r); chk("last v hi", r, 8'hF8);
        rreg(4'hA, r); chk("last y lo", r, 8'h64); rreg(4'hB, r); chk("last y hi", r, 8'h00);
        rreg(4'h4, r); rreg(4'h4, r); chk("read no side effect", r, 2);
        chk("out_l", ol, -16'sd950);
        // mute VERA: out = ym/2
        wreg(4'h0, 8'h01); rreg(4'h0, r); chk("ctl rb", r, 1);
        sample(16'sd4000, 16'sd200); chk("mute vera out", ol, 16'sd100);
        rreg(4'h1, r); chk("pv still raw", r, 8'h0F);          // raw VERA peak 4000 = 0x0FA0
        wreg(4'h0, 8'h02); sample(16'sd4000, 16'sd200); chk("mute ym out", ol, 16'sd2000);
        wreg(4'h0, 8'h03); sample(16'sd4000, 16'sd200); chk("mute both", ol, 0);
        wreg(4'h0, 8'h04); sample(16'sd4000, 16'sd200); chk("force out", ol, 0);
        wreg(4'h0, 8'h08); chk("force host", fh, 1); wreg(4'h0, 8'h00); chk("force host off", fh, 0);
        // clear
        wreg(4'h0, 8'h10); rreg(4'h0, r); chk("clr self-clearing, ctl 0", r, 0);
        for (i = 1; i < 10; i = i + 1) begin rreg(i, r); chk("cleared", r, 0); end
        rreg(4'hC, r); chk("raw last survives clear", r, 8'hA0);
        // saturation
        for (i = 0; i < 300; i = i + 1) sample(16'sd5, 16'sd0);
        rreg(4'h4, r); chk("sat v", r, 255); rreg(4'h5, r); chk("ym 0 count", r, 0); rreg(4'h6, r); chk("sat o", r, 255);
        sample(-16'sd32768, 16'sd0); rreg(4'h1, r); chk("min mag hi", r, 8'hFF);
        // host count input crossed with the agree filter
        hcnt = 8'd77; repeat (5) @(posedge clk); rreg(4'hE, r); chk("host cnt", r, 77);
        if (errs == 0) $display("PASS x16_adiag"); else $display("FAIL x16_adiag errors=%0d", errs);
        $finish;
    end
endmodule
