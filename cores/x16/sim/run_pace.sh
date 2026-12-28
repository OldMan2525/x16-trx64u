#!/bin/sh
# CPU clock kept over DDR2 misses, I/O spacing never below a machine that never waits (tb_x16_pace.v, issues #9 and #11). No arguments: both CPUs at 8 and 10 MHz.
set -e
cd "$(dirname "$0")"
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
R=../rtl/src
iverilog -g2012 ${PARAMS} -o /tmp/tb_x16_pace.vvp -s tb_x16_pace tb_x16_pace.v ddr2_model.v ../rtl/trx/x16_bus.v ../rtl/trx/x16_clk.v ../rtl/trx/x16_cpu.v ../rtl/trx/x16_cache.v ../rtl/trx/x16_ddrx.v ../rtl/cpu65c02/cpu_65c02_x16.v $R/cpu65c02/ALU.v gen/s816.v
if [ $# -gt 0 ]; then vvp /tmp/tb_x16_pace.vvp "$@" | grep -v finish; exit 0; fi
for c in 0 1; do for s in 0 1; do vvp /tmp/tb_x16_pace.vvp +cpu_sel=$c +speed=$s +seed=$((c * 2 + s + 1)) | grep -v finish; done; done
