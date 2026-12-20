// the idle raster of x16_top (what the host's A/V port and menu lock to, rix notes/large-core-60hz-menu-recipe.md): sys_clk cycles per frame, measured at the frame start
// (pix_x = pix_y = 0), for VID (0A3) b0 = 1 (reset): 501 x 263 dots x 4 = 527,052 and for b0 = 0: 504 x 312 dots x 4 = 628,992; av_v60 follows the bit; the counters are 10 bit
// (pix_x reaches 500 / 503), the line count stays below 288 at 60 Hz (T259 D38) and above at 50 Hz. The machine stays in reset: only the register block and the raster run.
`timescale 1ns / 1ps
module tb_x16_raster;
    integer errs = 0;
    reg clk = 0, ui = 0, cpu = 0, mclk = 0, sys = 0;
    always #20 clk = ~clk; always #6.667 ui = ~ui; always #5 cpu = ~cpu; always #40.7 mclk = ~mclk; always #15.8 sys = ~sys;
    reg rst_c = 1, rst_u = 1;
    reg [16:0] cw_addr = 0; reg cw_we = 0, cw_re = 0; reg [7:0] cw_wdata = 0;
    wire [7:0] cw_rdata; wire cw_ack; wire [26:0] e_addr, c_addr; wire [2:0] e_cmd, c_cmd; wire e_en, c_en;
    wire [127:0] e_wd, c_wd; wire [15:0] e_mask, c_mask; wire e_wren, c_wren;
    wire [9:0] pix_x; wire [8:0] pix_y; wire av_v60; wire halted, running; wire signed [23:0] al, ar; wire [31:0] jr; wire px_we, px_re;
    x16_top top (.iec_clk_i(1'b1), .iec_data_i(1'b1), .sys_clk(sys), .sys_rst(rst_c), .cpu_clk(cpu), .cpu_rst(rst_c), .clk_m(clk), .mclk(mclk), .ui_clk(ui), .ui_rst(rst_u),
        .reset_req(1'b0), .halt_req(1'b0), .halted(halted), .running(running), .c64_keys(64'd0), .pix_x(pix_x), .pix_y(pix_y), .av_v60(av_v60),
        .audio_sample_en(1'b0), .audio_l(al), .audio_r(ar),
        .cw_we(cw_we), .cw_re(cw_re), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(cw_rdata), .cw_ack(cw_ack),
        .px_we(px_we), .px_re(px_re), .px_rdata(8'h00), .build(32'd0), .ddr_cal(64'd0),
        .dma_req_tgl(1'b0), .dma_addr(16'd0), .dma_we(1'b0), .dma_wdata(8'd0), .dma_rom(1'b0), .dma_done_tgl(), .dma_rdata_q(), .j_rdata(jr),
        .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(1'b1), .e_wdf_data(e_wd), .e_wdf_mask(e_mask), .e_wdf_wren(e_wren),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(1'b1), .c_wdf_data(c_wd), .c_wdf_mask(c_mask), .c_wdf_wren(c_wren),
        .c_rd_data(128'd0), .c_rd_valid(1'b0));
    task wr(input [16:0] a, input [7:0] d);
        begin @(posedge cpu); #1 cw_addr = a; cw_wdata = d; cw_we = 1; @(posedge cpu); #1 cw_we = 0; end
    endtask
    // frame length in sys_clk between two frame starts (the first clock of the dot 0,0)
    reg zq = 0; integer cnt = 0, flen = 0, nfr = 0; integer maxx = 0, maxy = 0, line_max = 0;
    wire z = (pix_x == 0) && (pix_y == 0);
    always @(posedge sys) begin
        zq <= z; cnt <= cnt + 1;
        if (z && !zq) begin flen <= cnt + 1; cnt <= 0; nfr <= nfr + 1; end
        if (pix_x > maxx) maxx = pix_x;
        if (pix_y > maxy) maxy = pix_y;
    end
    integer n0;
    initial begin
        #200 rst_c = 0; rst_u = 0;
        wait (nfr >= 3);
        n0 = nfr;
        if (flen !== 527052 || av_v60 !== 1'b1 || maxx != 500 || maxy != 262) begin errs = errs + 1; $display("RASTER FAIL 60 Hz: %0d clk/frame (exp 527052), av_v60 %b, max x %0d y %0d", flen, av_v60, maxx, maxy); end
        else $display("raster 60 Hz: %0d sys_clk per frame, max x %0d y %0d, av_v60 1", flen, maxx, maxy);
        wr(17'h0A3, 8'h00);
        maxx = 0; maxy = 0;
        wait (nfr >= n0 + 3);
        if (flen !== 628992 || av_v60 !== 1'b0 || maxx != 503 || maxy != 311) begin errs = errs + 1; $display("RASTER FAIL 50 Hz: %0d clk/frame (exp 628992), av_v60 %b, max x %0d y %0d", flen, av_v60, maxx, maxy); end
        else $display("raster 50 Hz: %0d sys_clk per frame, max x %0d y %0d, av_v60 0", flen, maxx, maxy);
        wr(17'h0A3, 8'h01);
        n0 = nfr; maxx = 0; maxy = 0;
        wait (nfr >= n0 + 3);
        if (flen !== 527052 || av_v60 !== 1'b1) begin errs = errs + 1; $display("RASTER FAIL back to 60 Hz: %0d", flen); end
        if (errs == 0) $display("TB_X16_RASTER PASS"); else $display("TB_X16_RASTER FAIL (%0d)", errs);
        $finish;
    end
    initial begin #200000000; $display("TB_X16_RASTER FAIL timeout"); $finish; end
endmodule
