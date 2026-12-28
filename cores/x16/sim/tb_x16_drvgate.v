// tb_x16_drvgate (issue #10): a 1541's pulls as c1541's cpu_part_1541 makes them (port bits read 1 while they are inputs: CLK and DATA low from power-on until the ROM has set up VIA 1;
// afterwards DATA = its own bit or ATNA xor ATN) behind x16_drvgate, against the KERNAL's autoboot attempt: ATN low while the drive is still in its self test.
`timescale 1ns / 1ps
module tb_x16_drvgate;
    reg clk = 0; always #5 clk = ~clk;
    reg rst = 1, power = 0, dreset = 1, fw = 0, atn = 1, b_clk = 0, b_data = 0, atna = 0; integer errs = 0;
    // fw = 0: the ports are inputs (CLK and DATA bits read 1, ATNA reads 1); power = 0: nothing pulls
    wire p_clk = fw ? b_clk : 1'b1, p_data = fw ? b_data : 1'b1, p_atna = fw ? atna : 1'b1;
    wire d_clk = !power | !p_clk, d_data = !power | (!p_data & !(p_atna ^ !atn));
    wire o_clk, o_data;
    x16_drvgate #(.SETTLE(100)) g (.clk(clk), .rst(rst), .power(power), .drv_reset(dreset), .clk_o(d_clk), .data_o(d_data), .bus_clk_o(o_clk), .bus_data_o(o_data));
    task want(input c, input d, input [8*48-1:0] what); begin @(negedge clk); if (o_clk !== c || o_data !== d) begin errs = errs + 1; $display("  %0s: CLK %b DATA %b, expected %b %b", what, o_clk, o_data, c, d); end end endtask
    task boot(input [8*16-1:0] n); begin       // a power-on or reset, the KERNAL's ATN in the self test, the firmware's start
        fw = 0; b_clk = 0; b_data = 0; atna = 0; dreset = 1; #1000 dreset = 0; #1000;
        if (d_data !== 1'b0 || d_clk !== 1'b0) begin errs = errs + 1; $display("  the model does not pull"); end
        want(1, 1, "self test, ATN high"); atn = 0; #3000; want(1, 1, "self test, ATN low: no device");
        if (n == "late") begin fw = 1; #5000; want(1, 1, "firmware starts under ATN: still off"); end
        atn = 1; #3000; fw = 1; #5000; want(1, 1, "ready");
        atn = 0; #100; want(1, 0, "ATN: the drive's logic answers at once"); atna = 1; b_data = 1; #100; want(1, 0, "firmware holds DATA");
        b_data = 0; #100; want(1, 1, "ready for the byte"); atn = 1; atna = 0; #100; b_clk = 1; #100; want(0, 1, "talker: CLK"); b_data = 1; #100; want(0, 0, "both bits (fast loader)"); b_clk = 0; b_data = 0; #100; want(1, 1, "idle");
    end endtask
    initial begin
        #200 rst = 0; #5000; want(1, 1, "no power"); power = 1; boot("first"); boot("reset"); boot("late"); power = 0; #100; want(1, 1, "power off"); power = 1; fw = 0; #3000; want(1, 1, "power on again without a reset pulse");
        if (errs == 0) $display("PASS tb_x16_drvgate"); else $display("FAIL tb_x16_drvgate: %0d", errs); $finish;
    end
endmodule
