#!/bin/sh
set -e
cd "$(dirname "$0")"
iverilog -g2012 -o /tmp/tb_x16_clk.vvp tb_x16_clk.v ../rtl/trx/x16_clk.v
vvp /tmp/tb_x16_clk.vvp | tail -12
