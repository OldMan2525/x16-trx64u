`timescale 1ns/1ps
module tb_x16_clk;
reg clk = 0; always #20 clk = ~clk;      // 25.000 MHz
reg reset = 1, hold = 0; reg [1:0] speed = 0;
wire cpu_ce, ym_ce;
x16_clk dut (.clk(clk), .reset(reset), .speed(speed), .hold(hold), .cpu_ce(cpu_ce), .ym_ce(ym_ce));
integer ncpu = 0, nym = 0, errs = 0;
always @(posedge clk) begin if (cpu_ce) ncpu = ncpu + 1; if (ym_ce) nym = nym + 1; end

task measure(input [255:0] name, input real fcpu);     // 20 ms window = 500000 clocks
  real rc, ry, ec, ey;
  begin
    ncpu = 0; nym = 0;
    repeat (500000) @(posedge clk);
    rc = ncpu / 0.020; ry = nym / 0.020;
    ec = (rc - fcpu) / fcpu * 100.0; if (ec < 0) ec = -ec;
    ey = (ry - 3579545.0) / 3579545.0 * 100.0; if (ey < 0) ey = -ey;
    $display("%0s: cpu %0.1f Hz (err %0.5f %%)  ym %0.1f Hz (err %0.5f %%)", name, rc, ec, ry, ey);
    if (ec > 0.01 || ey > 0.01) begin errs = errs + 1; $display("  FAIL rate"); end
  end
endtask

integer a, b;
initial begin
  repeat (4) @(negedge clk); reset = 0;
  measure("8 MHz ", 8000000.0);
  speed = 1;  measure("10 MHz", 10000000.0);
  speed = 2;  measure("20 MHz", 20000000.0);
  // live switch mid-run: 10 ms at 10 MHz then 10 ms at 8 MHz = 180000 enables
  ncpu = 0; speed = 1; repeat (250000) @(posedge clk); speed = 0; repeat (250000) @(posedge clk);
  $display("live switch: %0d enables in 20 ms (want 180000)", ncpu);
  if (ncpu < 179990 || ncpu > 180010) begin errs = errs + 1; $display("  FAIL live switch"); end
  // hold
  hold = 1; repeat (3) @(posedge clk); a = ncpu; b = nym; repeat (10000) @(posedge clk);
  if (ncpu != a || nym != b) begin errs = errs + 1; $display("  FAIL enables during hold"); end
  hold = 0; ncpu = 0; repeat (2500) @(posedge clk);
  $display("after hold: %0d cpu enables in 100 us (want 800)", ncpu);
  if (ncpu < 799 || ncpu > 801) begin errs = errs + 1; $display("  FAIL resume"); end
  if (errs == 0) $display("PASS"); else $display("FAIL (%0d)", errs);
  $finish;
end
endmodule
