// x16_adiag: TEMPORARY audio diagnostic I/O device at $9F60-$9F6F (clk_m). Bisects the idle hum on hardware from X16 BASIC (POKE/PEEK).
//  $60 W/R ctl: b0 mute VERA into mix, b1 mute YM into mix, b2 force out_l/out_r = 0, b3 force host audio_l/audio_r = 0 (x16_top, mclk),
//               b4 (write 1) clears all peak/count latches (self-clearing, reads 0). Reset 0.
//  $61/$62/$63 max|VERA L| / max|YM L| / max|out_l| HIGH byte (16 bit magnitude, clamped to $FFFF)   $67/$68/$69 same, LOW byte
//  $64/$65/$66 count (sat. 255) of samples with VERA L / YM L / out_l != 0
//  $6A/$6B last raw YM L (lo/hi)   $6C/$6D last raw VERA L (lo/hi)   $6E host-side count (mclk) of audio_l != 0   $6F = $A5
// Sampled at each va_strobe (one clk). Reads have no side effects.
`timescale 1ns / 1ps
module x16_adiag (
    input  wire        clk, rst,
    input  wire        cs, wr,
    input  wire [3:0]  a,
    input  wire [7:0]  wdata,
    output reg  [7:0]  rdata,
    input  wire        strobe,
    input  wire signed [15:0] vera_l, ym_l, out_l,
    input  wire [7:0]  host_cnt,        // from the mclk side (crossed here by 'two reads agree')
    output wire        mute_vera, mute_ym, force_out, force_host,
    output reg         clr_tgl          // toggles on every clear (crossed to mclk by x16_top)
);
    reg [3:0] ctl = 4'd0;
    assign {force_host, force_out, mute_ym, mute_vera} = ctl;
    wire clr = cs & wr & (a == 4'h0) & wdata[4];
    function [15:0] mag(input signed [15:0] x);
        mag = x[15] ? (x == 16'sh8000 ? 16'hFFFF : -x) : x;
    endfunction
    reg [15:0] pv = 0, py = 0, po = 0, lv = 0, ly = 0;
    reg [7:0]  cv = 0, cy = 0, co = 0;
    wire [15:0] mv = mag(vera_l), my = mag(ym_l), mo = mag(out_l);
    always @(posedge clk) begin
        if (rst) begin ctl <= 4'd0; clr_tgl <= 1'b0; end
        else if (cs & wr & (a == 4'h0)) ctl <= wdata[3:0];
        if (rst | clr) begin
            pv <= 0; py <= 0; po <= 0; cv <= 0; cy <= 0; co <= 0;
            if (clr & !rst) clr_tgl <= ~clr_tgl;
        end else if (strobe) begin
            if (mv > pv) pv <= mv;
            if (my > py) py <= my;
            if (mo > po) po <= mo;
            if (vera_l != 0 && cv != 8'hFF) cv <= cv + 1'b1;
            if (ym_l   != 0 && cy != 8'hFF) cy <= cy + 1'b1;
            if (out_l  != 0 && co != 8'hFF) co <= co + 1'b1;
        end
        if (strobe) begin lv <= vera_l; ly <= ym_l; end   // raw last samples (not cleared)
    end
    // host count: two successive samples agree (the count is monotonic and saturating)
    reg [7:0] h_a = 0, h_b = 0, h_q = 0;
    always @(posedge clk) begin h_a <= host_cnt; h_b <= h_a; if (h_a == h_b) h_q <= h_b; end
    always @* case (a)
        4'h0: rdata = {4'd0, ctl};
        4'h1: rdata = pv[15:8];  4'h2: rdata = py[15:8];  4'h3: rdata = po[15:8];
        4'h4: rdata = cv;        4'h5: rdata = cy;        4'h6: rdata = co;
        4'h7: rdata = pv[7:0];   4'h8: rdata = py[7:0];   4'h9: rdata = po[7:0];
        4'hA: rdata = ly[7:0];   4'hB: rdata = ly[15:8];
        4'hC: rdata = lv[7:0];   4'hD: rdata = lv[15:8];
        4'hE: rdata = h_q;       default: rdata = 8'hA5;
    endcase
endmodule
