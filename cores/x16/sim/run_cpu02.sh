#!/bin/sh
# the 65C02 as a WDC part (WAI, D and B on interrupts, device accesses, vector pull), both CPUs. V=<directory with x16_cpu.v and cpu_65c02_x16.v> tests another version.
set -e
cd "$(dirname "$0")"
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
iverilog -g2012 -o /tmp/tb_x16_cpu02.vvp tb_x16_cpu02.v ${V:-../rtl/trx}/x16_cpu.v ${V:-../rtl/cpu65c02}/cpu_65c02_x16.v ../rtl/src/cpu65c02/ALU.v gen/s816.v
vvp -n /tmp/tb_x16_cpu02.vvp | grep -v '^VCD' | tail -${TAIL:-40}
