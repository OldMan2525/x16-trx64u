#!/bin/sh
# x16_cpu bench: generates the 816 Verilog with GHDL if missing, then iverilog.
set -e
cd "$(dirname "$0")"
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
R=../rtl/src
iverilog -g2005 -o /tmp/tb_x16_cpu.vvp tb_x16_cpu.v ../rtl/trx/x16_cpu.v ../rtl/cpu65c02/cpu_65c02_x16.v $R/cpu65c02/ALU.v gen/s816.v
vvp /tmp/tb_x16_cpu.vvp | grep -v '^VCD' | tail -${TAIL:-30}
