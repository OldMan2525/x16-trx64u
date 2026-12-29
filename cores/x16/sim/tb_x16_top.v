// step 10 bench: (A) x16_pixw alone with a synthetic 648x484 raster (640x480 active) (640x480 active) into a 4 MiB DDR2 frame-buffer model: every pixel of buffers 0 and 1
// is compared with the documented address  FB_BASE + b*FB_STRIDE + y*1280 + x*2  (RGB565 little endian), FB_LATEST / FRAME_SEQ checked;
// (B) the whole x16_top (machine + ddrx + pixw + regs + audio) elaborated and run ~1.3 frames with VERA's palette entry 0 forced to a colour: the
// frame buffer must hold that colour at the corners and the middle, regs read back ID / FB_BASE / FB_STRIDE / CAPS, no DDR2 write outside the
// frame-buffer window. Prints "TB_X16_TOP PASS" or FAIL lines.
`timescale 1ns / 1ps
module fbmodel #(parameter [31:0] BASE = 32'h01900000) (
    input wire ui_clk, input wire [26:0] e_addr, input wire [2:0] e_cmd, input wire e_en, output reg e_rdy, input wire [127:0] e_wdf_data, input wire e_wdf_wren);
    reg [127:0] fb [0:262143];                                   // 4 MiB
    integer writes = 0, bad = 0, seed = 3, k;
    wire [31:0] byte_addr = {e_addr, 1'b0};
    wire [31:0] off = byte_addr - BASE;
    initial begin e_rdy = 0; for (k = 0; k < 262144; k = k + 1) fb[k] = 128'd0; end
    always @(posedge ui_clk) begin
        e_rdy <= (($random(seed) & 3) != 0);
        if (e_en && e_rdy && e_cmd == 3'b000 && e_wdf_wren) begin
            if (byte_addr < BASE || off >= 32'h400000 || byte_addr[3:0] != 0) bad <= bad + 1;
            else fb[off >> 4] <= e_wdf_data;
            writes <= writes + 1;
        end
    end
    function [15:0] px(input integer b, input integer x, input integer y);   // byte address FB_BASE + b*0x100000 + y*1280 + x*2
        reg [31:0] a; reg [127:0] w;
        begin a = b * 32'h100000 + y * 1280 + x * 2; w = fb[a >> 4]; px = w[(a[3:0] * 8) +: 16]; end
    endfunction
endmodule

module tb_x16_top;
    integer errs = 0;
    reg clk = 0, ui = 0, cpu = 0, mclk = 0, sys = 0;
    always #20 clk = ~clk; always #6.667 ui = ~ui; always #5 cpu = ~cpu; always #40.7 mclk = ~mclk; always #15.8 sys = ~sys;

    // ------------------------------------------------------------ A: pixw alone
    reg [9:0] hx = 0, vy = 0;
    wire h_act = hx < 640, v_act = vy < 480;
    wire a_de = h_act & v_act;
    wire a_ls = a_de && hx == 0;
    wire a_fs = a_ls && vy == 0;
    function [15:0] pat(input integer x, input integer y);      // 12 bit colour from position, as RGB565
        reg [3:0] r, g, b;
        begin r = x[3:0] ^ y[7:4]; g = x[7:4] + y[3:0]; b = x[9:6] ^ y[8:5] ^ 4'h5; pat = {r, r[3], g, g[3:2], b, b[3]}; end
    endfunction
    reg [3:0] a_r, a_g, a_b;
    always @(posedge clk) begin
        hx <= (hx == 647) ? 0 : hx + 1;
        if (hx == 647) vy <= (vy == 483) ? 0 : vy + 1;
    end
    wire [3:0] cr = hx[3:0] ^ vy[7:4], cg = hx[7:4] + vy[3:0], cb = hx[9:6] ^ vy[8:5] ^ 4'h5;
    // pixw takes the pixel with its de / strobes in the same clock
    wire [26:0] ae_addr; wire [2:0] ae_cmd; wire ae_en, ae_rdy; wire [127:0] ae_wd; wire [15:0] ae_mask; wire ae_wren;
    wire [7:0] a_lat, a_seq; wire [15:0] a_ov; wire a_q, a_ft;
    x16_pixw pw (.clk(clk), .rst(1'b0), .vr(a_de ? cr : 4'd0), .vg(a_de ? cg : 4'd0), .vb(a_de ? cb : 4'd0), .de(a_de), .line_start(a_ls), .frame_start(a_fs),
        .quiet(a_q), .frame_tgl(a_ft), .latest(a_lat), .seq(a_seq), .overruns(a_ov), .ui_clk(ui), .ui_rst(1'b0),
        .e_addr(ae_addr), .e_cmd(ae_cmd), .e_en(ae_en), .e_rdy(ae_rdy), .e_wdf_data(ae_wd), .e_wdf_mask(ae_mask), .e_wdf_wren(ae_wren));
    fbmodel fa (.ui_clk(ui), .e_addr(ae_addr), .e_cmd(ae_cmd), .e_en(ae_en), .e_rdy(ae_rdy), .e_wdf_data(ae_wd), .e_wdf_wren(ae_wren));
    integer x, y, n0, n1;
    reg doneA = 0;
    initial begin : testA
        // frame 0 -> buffer 0 (starts at first frame_start), frame 1 -> buffer 1; wait for two complete pictures
        wait (a_seq == 8'd2);
        #50000;
        n0 = 0; n1 = 0;
        for (y = 0; y < 480; y = y + 1) for (x = 0; x < 640; x = x + 1) begin
            // the colour of pixel (x,y) is the same in every frame (pattern depends on x,y only)
            if (fa.px(0, x, y) !== pat(x, y)) begin n0 = n0 + 1; if (n0 < 4) $display("A FAIL buf0 (%0d,%0d): %h exp %h", x, y, fa.px(0, x, y), pat(x, y)); end
            if (fa.px(1, x, y) !== pat(x, y)) begin n1 = n1 + 1; if (n1 < 4) $display("A FAIL buf1 (%0d,%0d): %h exp %h", x, y, fa.px(1, x, y), pat(x, y)); end
        end
        $display("A: seq=%0d latest=%h overruns=%0d writes=%0d bad=%0d mismatches buf0=%0d buf1=%0d", a_seq, a_lat, a_ov, fa.writes, fa.bad, n0, n1);
        if (n0 != 0 || n1 != 0 || fa.bad != 0 || a_ov != 0 || a_lat[7] !== 1'b1) errs = errs + 1;
        // spot checks at documented byte addresses: buffer 1, pixel (7,3) = FB_BASE + 0x100000 + 3*1280 + 14
        if (fa.fb[(32'h100000 + 3 * 1280 + 14) >> 4][(14 % 16) * 8 +: 16] !== pat(7, 3)) begin errs = errs + 1; $display("A FAIL spot address"); end
        doneA = 1;
    end

    // ------------------------------------------------------------ B: whole x16_top
    reg rst_c = 1, rst_u = 1;
    reg [16:0] cw_addr = 0; reg cw_we = 0, cw_re = 0; reg [7:0] cw_wdata = 0;
    wire [7:0] cw_rdata; wire cw_ack; wire [26:0] e_addr, c_addr; wire [2:0] e_cmd, c_cmd; wire e_en, c_en, e_rdy, c_rdy;
    wire [127:0] e_wd, c_wd, c_rd; wire [15:0] e_mask, c_mask; wire e_wren, c_wren, c_rdv;
    wire [9:0] pix_x; wire [8:0] pix_y; wire av_v60; wire halted, running; wire signed [23:0] al, ar; wire [31:0] jr; wire px_we, px_re;
    reg [4:0] asen_div = 0; reg asen = 0;
    always @(posedge mclk) begin asen_div <= (asen_div == 255 % 32) ? 0 : asen_div + 1; asen <= (asen_div == 0); end
    x16_top top (.iec_clk_i(1'b1), .iec_data_i(1'b1), .sys_clk(sys), .sys_rst(rst_c), .cpu_clk(cpu), .cpu_rst(rst_c), .clk_m(clk), .mclk(mclk), .ui_clk(ui), .ui_rst(rst_u),
        .reset_req(1'b0), .halt_req(1'b0), .halted(halted), .running(running), .c64_keys(64'd0), .pix_x(pix_x), .pix_y(pix_y), .av_v60(av_v60),
        .audio_sample_en(asen), .audio_l(al), .audio_r(ar),
        .cw_we(cw_we), .cw_re(cw_re), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(cw_rdata), .cw_ack(cw_ack),
        .px_we(px_we), .px_re(px_re), .px_rdata(8'h5A), .build(32'hCAFE0001), .ddr_cal(64'h0123456789ABCDEF),
        .dma_req_tgl(1'b0), .dma_addr(16'd0), .dma_we(1'b0), .dma_wdata(8'd0), .dma_rom(1'b0), .dma_done_tgl(), .dma_rdata_q(), .j_rdata(jr),
        .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wd), .e_wdf_mask(e_mask), .e_wdf_wren(e_wren),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wd), .c_wdf_mask(c_mask), .c_wdf_wren(c_wren),
        .c_rd_data(c_rd), .c_rd_valid(c_rdv));
    fbmodel fb (.ui_clk(ui), .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wd), .e_wdf_wren(e_wren));
    snes_ddr2c #(.BASE(32'h01000000)) ddr (.ui_clk(ui), .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wd),
        .c_wdf_mask(c_mask), .c_wdf_wren(c_wren), .c_rd_data(c_rd), .c_rd_valid(c_rdv));
    task rd(input [16:0] a, output [7:0] d);
        begin @(posedge cpu); #1 cw_addr = a; cw_re = 1; @(posedge cpu); #1 cw_re = 0; @(posedge cpu); #1 d = cw_rdata; end
    endtask
    task wr(input [16:0] a, input [7:0] d);
        begin @(posedge cpu); #1 cw_addr = a; cw_wdata = d; cw_we = 1; @(posedge cpu); #1 cw_we = 0; end
    endtask
    reg [7:0] v; reg [15:0] exp565; reg [31:0] base_r;
    integer i, nbad;
    initial begin : testB
        #200 rst_c = 0; rst_u = 0;
        #100 top.mach.vera.palette_ram.mem[0] = 16'h0ABC;
        rd(17'h000, v); if (v !== "X") begin errs = errs + 1; $display("B FAIL ID0 %h", v); end
        rd(17'h004, v); if (v !== 8'hC0) begin errs = errs + 1; $display("B FAIL CAPS %h", v); end
        base_r = 0;
        for (i = 0; i < 4; i = i + 1) begin rd(17'h0C4 + i, v); base_r[8*i +: 8] = v; end
        if (base_r !== 32'h01900000) begin errs = errs + 1; $display("B FAIL FB_BASE %h", base_r); end
        for (i = 0; i < 4; i = i + 1) begin rd(17'h0C8 + i, v); base_r[8*i +: 8] = v; end
        if (base_r !== 32'h00100000) begin errs = errs + 1; $display("B FAIL FB_STRIDE %h", base_r); end
        rd(17'h00B, v); if (v !== 8'hCA) begin errs = errs + 1; $display("B FAIL BUILD %h", v); end
        rd(17'h6010, v); if (v !== 8'h5A) begin errs = errs + 1; $display("B FAIL page6 %h", v); end
        // release the machine reset, run ~1.4 frames
        wr(17'h0A0, 8'h10);
        #(1400 * 1000 * 14);
        rd(17'h0C0, v); $display("B: FB_LATEST=%h", v);
        if (v[7] !== 1'b1) begin errs = errs + 1; $display("B FAIL no frame complete"); end
        rd(17'h0C1, v); if (v == 0) begin errs = errs + 1; $display("B FAIL FRAME_SEQ 0"); end
        exp565 = {4'hA, 1'b1, 4'hB, 2'b10, 4'hC, 1'b1};
        nbad = 0;
        begin : chk
            integer bb, xx, yy;
            for (bb = 0; bb < 1; bb = bb + 1) for (yy = 0; yy < 480; yy = yy + 1) for (xx = 0; xx < 640; xx = xx + 1)
                if (fb.px(bb, xx, yy) !== exp565) begin nbad = nbad + 1; if (nbad < 4) $display("B FAIL buf%0d (%0d,%0d) = %h exp %h", bb, xx, yy, fb.px(bb, xx, yy), exp565); end
        end
        $display("B: buffer 0 pixels != %h: %0d, e_ writes %0d, outside window %0d, c_ writes %0d", exp565, nbad, fb.writes, fb.bad, ddr.writes);
        if (nbad != 0 || fb.bad != 0) errs = errs + 1;
        // audio level: the machine's 16 bit samples fill the 24 bit output, sign and both ends right
        begin : lev
            integer t; reg signed [15:0] sl, sr;
            for (t = 0; t < 5; t = t + 1) begin
                case (t) 0: begin sl = 16'sh7FFF; sr = 16'sh8000; end 1: begin sl = 16'sh8000; sr = 16'sh7FFF; end 2: begin sl = 1; sr = -1; end 3: begin sl = -12345; sr = 23456; end default: begin sl = 0; sr = 0; end endcase
                force top.hl = sl; force top.hr = sr; #20000;
                if (al !== sl * 256 || ar !== sr * 256) begin errs = errs + 1; $display("B FAIL audio level: %0d %0d gives %0d %0d", sl, sr, al, ar); end
            end
            release top.hl; release top.hr;
        end
        wait (doneA);
        if (errs == 0) $display("TB_X16_TOP PASS"); else $display("TB_X16_TOP FAIL (%0d)", errs);
        $finish;
    end
    initial begin #800000000; $display("TB_X16_TOP FAIL timeout"); $finish; end
endmodule
