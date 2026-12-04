// x16_clk: NCO clock enables on clk (clk_m). inc = round(f * 2^32 / CLK_HZ); one-clock-wide enables from the accumulator carry.
// cpu_ce: 8 MHz (speed=0), 10 MHz (speed=1) or 20 MHz (speed=2/3, experimental), switchable live. ym_ce: 3.579545 MHz. Both are held off while hold=1
// (the accumulators freeze, so no burst of catch-up enables after hold is released).
`timescale 1ns/1ps
module x16_clk #(
  parameter integer CLK_HZ  = 25000000,
  parameter integer F_SLOW  = 8000000,
  parameter integer F_FAST  = 10000000,
  parameter integer F_TURBO = 20000000,
  parameter integer F_YM    = 3579545
) (
  input  wire clk,
  input  wire reset,
  input  wire [1:0] speed, // 0 = F_SLOW, 1 = F_FAST, 2/3 = F_TURBO
  input  wire hold,       // 1 = pause (no enables)
  output reg  cpu_ce,
  output reg  ym_ce
);
localparam [63:0] INC_SLOW = ((64'd1 * F_SLOW << 32) + CLK_HZ / 2) / CLK_HZ;
localparam [63:0] INC_FAST = ((64'd1 * F_FAST << 32) + CLK_HZ / 2) / CLK_HZ;
localparam [63:0] INC_TURBO = ((64'd1 * F_TURBO << 32) + CLK_HZ / 2) / CLK_HZ;
localparam [63:0] INC_YM   = ((64'd1 * F_YM   << 32) + CLK_HZ / 2) / CLK_HZ;

reg [31:0] acc_cpu = 32'd0, acc_ym = 32'd0;
wire [31:0] inc_cpu = speed[1] ? INC_TURBO[31:0] : speed[0] ? INC_FAST[31:0] : INC_SLOW[31:0];
wire [32:0] sum_cpu = {1'b0, acc_cpu} + {1'b0, inc_cpu};
wire [32:0] sum_ym  = {1'b0, acc_ym}  + INC_YM[32:0];

always @(posedge clk) begin
  cpu_ce <= 1'b0;
  ym_ce  <= 1'b0;
  if (reset) begin
    acc_cpu <= 32'd0; acc_ym <= 32'd0;
  end else if (!hold) begin
    acc_cpu <= sum_cpu[31:0]; cpu_ce <= sum_cpu[32];
    acc_ym  <= sum_ym[31:0];  ym_ce  <= sum_ym[32];
  end
end
endmodule
