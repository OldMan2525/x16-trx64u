#!/bin/sh
# effective-MHz bench (see tb_x16_perf.v). usage: [PARAMS='-Ptb_x16_perf.NLP=2 -Ptb_x16_perf.L0P=0 -Ptb_x16_perf.ZPP=0'] run_perf.sh [+cpu_sel=1]
set -e
cd "$(dirname "$0")"
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
R=../rtl/src
iverilog -g2012 ${PARAMS} -o /tmp/tb_x16_perf.vvp tb_x16_perf.v ddr2_model.v ../rtl/trx/x16_bus.v ../rtl/trx/x16_clk.v ../rtl/trx/x16_cpu.v ../rtl/trx/x16_cache.v ../rtl/trx/x16_ddrx.v ../rtl/cpu65c02/cpu_65c02_x16.v $R/cpu65c02/ALU.v gen/s816.v
vvp /tmp/tb_x16_perf.vvp "$@" | grep -v '^VCD' | tail -${TAIL:-20}
