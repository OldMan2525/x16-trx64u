#!/bin/sh
# app window into RAM bench (see tb_x16_wram.v): low RAM, zero page, banked RAM coherent with the running CPU. usage: run_wram.sh [+cpu_sel=1] [+speed=2]
set -e
cd "$(dirname "$0")"
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
R=../rtl/src
iverilog -g2012 -o /tmp/tb_x16_wram.vvp tb_x16_wram.v ddr2_model.v ../rtl/trx/x16_bus.v ../rtl/trx/x16_clk.v ../rtl/trx/x16_cpu.v ../rtl/trx/x16_cache.v ../rtl/trx/x16_ddrx.v ../rtl/trx/x16_win.v ../rtl/cpu65c02/cpu_65c02_x16.v $R/cpu65c02/ALU.v gen/s816.v
vvp /tmp/tb_x16_wram.vvp "$@" | grep -v '^VCD' | tail -${TAIL:-30}
