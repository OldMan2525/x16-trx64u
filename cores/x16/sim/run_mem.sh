#!/bin/sh
set -e
cd "$(dirname "$0")"
iverilog -g2012 -o /tmp/tb_x16_mem.vvp tb_x16_mem.v ddr2_model.v ../rtl/trx/x16_cache.v ../rtl/trx/x16_ddrx.v ../rtl/trx/x16_win.v
vvp /tmp/tb_x16_mem.vvp | tail -20
