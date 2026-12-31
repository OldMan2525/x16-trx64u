// A key with a forced SHIFT (the quote on the 2) that stays down must not shift the keys after it.  iverilog -g2012 -o t ../rtl/trx/x16_keys.v tb_x16_keys_force.v && vvp t
`timescale 1ns/1ps
module tb; reg clk=0; always #20 clk=~clk; reg rst=1; reg [63:0] k=0; wire [7:0] d; wire v; reg pop=0;
x16_keys u(.clk(clk),.rst(rst),.keys(k),.kb_data(d),.kb_valid(v),.kb_pop(pop));
reg s=0; integer bad=0; reg exp=0; // exp: SHIFT expected with the next H / RETURN
 reg [8*10:1] n;
always @(posedge clk) begin pop<=v&&!pop; if(v&&!pop) begin
 case(d[6:0]) 7'h2C:n="LSHIFT"; 7'h39:n="RSHIFT"; 7'h29:n="quote"; 7'h03:n="2"; 7'h24:n="H"; 7'h23:n="H"; 7'h2B:n="RETURN"; default:n="?"; endcase
 if(d[6:0]==7'h2C||d[6:0]==7'h39) s=!d[7];
 if(!d[7] && (d[6:0]==7'h24||d[6:0]==7'h2B) && s!=exp) begin bad=bad+1; $display("FAIL"); end
 if(!d[7] && d[6:0]==7'h29 && !s) begin bad=bad+1; $display("FAIL quote"); end
 $display("   %s %0s (%h)%0s", d[7]?"up  ":"down", n, d[6:0], (!d[7]&&d[6:0]!=7'h2C&&d[6:0]!=7'h39)?(s?"   <- X16 sees SHIFT":"   <- plain"):""); end end
task st(input [63:0] x); begin #1 k=x; repeat(1000) @(posedge clk); end endtask
localparam [63:0] SH=64'd1<<15, TWO=64'd1<<59, H=64'd1<<29, RET=64'd1<<1;
initial begin repeat(5)@(posedge clk); rst=0;
 $display("normal: shift+2, all up, H, RETURN"); st(SH); st(SH|TWO); st(SH); st(0); st(H); st(0); st(RET); st(0);
 $display("the 2 stays down: shift+2, shift up, H, RETURN"); st(SH); st(SH|TWO); st(TWO); st(TWO|H); st(TWO); st(TWO|RET); st(TWO); st(0);
 $display("the 2 bounces after shift is up"); st(SH); st(SH|TWO); st(TWO); st(0); st(TWO); st(0);
 $display("real shift held over quote and H"); st(SH); st(SH|TWO); st(SH); exp=1; st(SH|H); st(SH); st(0); exp=0; $display("two quotes, the first 2 still down with another forced key (@)"); st(SH); st(SH|TWO); st(TWO); st(TWO|(64'd1<<46)); st(0); st(H); st(0);
 if (s) begin bad=bad+1; $display("FAIL shift left down"); end
 if (bad!=0) $display("tb_x16_keys_force: FAIL %0d", bad); else $display("tb_x16_keys_force: PASS"); $finish; end endmodule
