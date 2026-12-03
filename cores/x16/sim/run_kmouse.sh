#!/bin/sh
# real-KERNAL mouse bench (LOCAL: needs the real rom.bin; slow, ~5 min; not part of run_all). usage: run_kmouse.sh path/to/rom.bin [+maxms=N]
set -e
cd "$(dirname "$0")"
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
python3 mk_kmouse_rom.py "$1"; shift
iverilog -g2012 -o /tmp/tb_x16_kmouse.vvp -s tb_x16_kmouse tb_x16_kmouse.v ddr2_model.v ../rtl/trx/x16_regs.v -c machine.f
vvp /tmp/tb_x16_kmouse.vvp "$@" | grep -v '^VCD' | tail -${TAIL:-40}
