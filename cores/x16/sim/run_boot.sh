#!/bin/sh
# boot bench. usage: run_boot.sh [rom.bin] [+cpu_sel=1] [+maxms=N] ...   (rom.bin: real X16 ROM, LOCAL only, converted by mkrom.py)
set -e
cd "$(dirname "$0")"
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
case "$1" in *.bin) python3 mkrom.py "$1"; shift;; *) [ -f rom/rom.hex ] || python3 mkrom.py;; esac
iverilog -g2012 -o ${VVP:-/tmp/tb_x16_boot.vvp} -s tb_x16_boot tb_x16_boot.v ddr2_model.v -c machine.f
vvp ${VVP:-/tmp/tb_x16_boot.vvp} "$@" | grep -v '^VCD' | tail -${TAIL:-60}
