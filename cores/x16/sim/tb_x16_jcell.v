// The JiffyDOS byte engine alone (x16_jiffy.v) against the drive's side of the cells (sd2iec lpc17xx/fastloader-ll.c, jiffy_receive / jiffy_send): 200 random bytes each way, EOI or not, for a drive
// that sees the starting edge up to 4 us late and whose clock is up to 1 % off; lines with 0.6 us of rise time; the no-answer case; no byte is skipped or doubled by a busy drive.
`timescale 1ns / 1ps
module tb_x16_jcell;
    reg clk = 0; always #20 clk = ~clk;
    reg rst = 1, wr = 0; reg [1:0] a = 2; reg [7:0] wd = 0; wire [7:0] rd; wire own, co, dor;
    reg vclk = 1, vdata = 1, dclk = 1, ddata = 1;                    // the VIA's and the drive's side, 1 = released
    wire hc = own ? co : vclk, hd = own ? dor : vdata;
    wire #(600, 50) bclk = hc & dclk, bdata = hd & ddata;            // open collector: slow up, fast down
    reg [1:0] sc = 3, sd = 3; always @(posedge clk) begin sc <= {sc[0], bclk}; sd <= {sd[0], bdata}; end
    x16_jiffy dut (.clk(clk), .rst(rst), .wr(wr), .a(a), .wdata(wd), .rdata(rd), .own(own), .clk_o(co), .data_o(dor), .clk_i(sc[1]), .data_i(sd[1]));
    task cpu(input [1:0] r, input [7:0] v); begin @(posedge clk); #1 a = r; wd = v; wr = 1; @(posedge clk); #1 wr = 0; a = 2; end endtask
    integer late, slow, i, bad = 0, seed = 7; reg [7:0] v, x; reg last, e;
    task us(input real d); #(d * (1000.0 + slow)); endtask
    initial begin
        #1000 rst = 0;
        cpu(2, 8'h80); #100 if (rd !== 8'h40) begin bad = bad + 1; $display("bad: status %02h", rd); end
        for (slow = -10; slow <= 10; slow = slow + 10) for (late = 0; late <= 4000; late = late + 1000) begin
            vclk = 0; vdata = 1; dclk = 1; ddata = 0; #20000;                            // the host talks; the drive is busy
            for (i = 0; i < 200; i = i + 1) begin
                x = $random(seed); last = $random(seed);
                fork
                    begin cpu(last ? 1 : 0, x); #200; while (rd[7]) #200; end
                    begin
                        #($unsigned($random(seed)) % 60000); ddata = 1;
                        wait (bclk); #(late);
                        us(17); v[4] = !bclk; v[5] = !bdata; us(13); v[6] = !bclk; v[7] = !bdata; us(11); v[3] = !bclk; v[1] = !bdata; us(13); v[2] = !bclk; v[0] = !bdata;
                        us(13); e = bclk; us(6); ddata = 0;
                    end
                join
                if (v !== x || e !== last) begin bad = bad + 1; if (bad < 9) $display("bad: sent %02h eoi %b, the drive got %02h eoi %b (late %0d slow %0d)", x, last, v, e, late, slow); end
                if (bclk !== 0) begin bad = bad + 1; $display("bad: CLK not low after a byte"); end
            end
            vclk = 1; vdata = 0; dclk = 0; ddata = 1; #20000;                            // the host listens; sd2iec waits 3 us before it looks (2 us after the edge): 2 us more are 4 after the edge
            for (i = 0; i < 200 && late <= 2000; i = i + 1) begin
                x = $random(seed); last = $random(seed);
                fork
                    begin cpu(2, 8'h01); #200; while (rd[7]) #200; a = 0; #100 v = rd; a = 2; #100 e = rd[0]; if (rd[1]) begin bad = bad + 1; $display("bad: no answer reported"); end end
                    begin
                        #($unsigned($random(seed)) % 60000); dclk = 1; ddata = 1; #3000 wait (bdata); #(late);
                        us(10); dclk = x[0]; ddata = x[1]; us(10); dclk = x[2]; ddata = x[3]; us(11); dclk = x[4]; ddata = x[5]; us(10); dclk = x[6]; ddata = x[7];
                        us(11); dclk = last; ddata = !last; #30000; ddata = 1; wait (!bdata); us(10); dclk = 0;
                    end
                join
                if (v !== x || e !== last) begin bad = bad + 1; if (bad < 9) $display("bad: the drive sent %02h eoi %b, received %02h eoi %b (late %0d slow %0d)", x, last, v, e, late, slow); end
            end
        end
        dclk = 1; ddata = 1; #5000 cpu(2, 8'h01); #200; while (rd[7]) #200;               // nobody sends
        if (rd[1:0] !== 2'b10) begin bad = bad + 1; $display("bad: no answer not seen, status %02h", rd); end
        dclk = 0; cpu(2, 8'h01); #300000 if (!rd[7]) begin bad = bad + 1; $display("bad: did not wait for the drive"); end
        cpu(2, 8'h00); #100 if (own || rd !== 8'h00) begin bad = bad + 1; $display("bad: not ended by a new command, status %02h", rd); end
        $display("%s tb_x16_jcell", bad ? "FAIL" : "PASS"); $finish;
    end
endmodule
