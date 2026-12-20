`timescale 1ns/1ps
// Bench: replays joystick_scan (joystick.s): clk=1; latch+clk; ~delay; both low; 3 x 8 reads (clk low, read PA, clk high).
module tb_x16_pad;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1; reg [15:0] pad1 = 0, pad2 = 0; reg latch = 0, jclk = 0; wire [7:4] pa;
    x16_pad P(.clk(clk), .rst(rst), .pad1(pad1), .pad2(pad2), .latch_in(latch), .clk_in(jclk), .pa_data(pa));
    reg [7:0] j1 [0:2]; reg [7:0] j2 [0:2]; reg [7:0] j3 [0:2]; reg [7:0] j4 [0:2];
    integer errs = 0, n, k;
    task scan; reg [7:0] a; begin
        jclk = 1; #1000; latch = 1; jclk = 1; #5000; latch = 0; jclk = 0;
        for (n = 0; n < 3; n = n + 1) begin
            j1[n] = 0; j2[n] = 0; j3[n] = 0; j4[n] = 0;
            for (k = 0; k < 8; k = k + 1) begin
                jclk = 0; #1500; a = {pa, 4'b0};
                jclk = 1; #1500;
                j1[n] = {j1[n][6:0], a[7]}; j2[n] = {j2[n][6:0], a[6]}; j3[n] = {j3[n][6:0], a[5]}; j4[n] = {j4[n][6:0], a[4]};
            end
        end
    end endtask
    function [15:0] ser(input [15:0] p); // expected 16-bit serial word (first bit = MSB), active low
        ser = ~{p[4],p[5],p[6],p[7],p[0],p[1],p[2],p[3],p[8],p[9],p[10],p[11],4'b1111}; // ID bits read low
    endfunction
    task chk(input [15:0] a, input [15:0] b); reg [15:0] e1, e2; begin
        pad1 = a; pad2 = b; #1000; scan;
        e1 = ser(a); e2 = ser(b); // ID bits 0000 = standard pad, present
        if ({j1[0], j1[1]} !== e1 || j1[2] !== 8'hFF || {j2[0], j2[1]} !== e2 || j2[2] !== 8'hFF || j3[0] !== 8'hFF || j3[1] !== 8'hFF || j4[2] !== 8'hFF) begin
            errs = errs + 1; $display("FAIL pad1=%h got %h%h exp %h ; pad2=%h got %h%h exp %h", a, j1[0], j1[1], e1, b, j2[0], j2[1], e2);
        end
    end endtask
    initial begin
        #200 rst = 0;
        chk(16'h0000, 16'h0000);
        chk(16'h0010 | 16'h0080 | 16'h0001, 16'h0900);   // B+Start+Up ; X+R? (bit8 A, bit11 R)
        chk(16'h0FFF, 16'h0000);
        chk(16'h0000, 16'h0FFF);
        chk(16'h0408, 16'h0A22);
        // sanity: B pressed gives KERNAL byte0 bit7 = 0
        pad1 = 16'h0010; #1000; scan; if (j1[0][7] !== 1'b0) begin errs = errs + 1; $display("B bit"); end
        // KERNAL presence rule (joystick.s): present unless (byte1 & 15) == 15
        pad1 = 0; pad2 = 0; #1000; scan; if ((j1[1] & 8'h0F) == 8'h0F || (j2[1] & 8'h0F) == 8'h0F || (j3[1] & 8'h0F) != 8'h0F) begin errs = errs + 1; $display("presence"); end
        if (errs == 0) $display("PASS tb_x16_pad"); else $display("FAIL tb_x16_pad errs=%0d", errs);
        $finish;
    end
endmodule
