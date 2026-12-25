#!/bin/sh
# JiffyDOS (issue #6). 1. the byte engine alone against a drive model with sd2iec's cell times, 200 random bytes each way for a late and an off-clock drive (seconds).
# 2. with the real ROM at sim/rom/rom.bin (LOCAL) and FULL=1: the KERNAL's own serial routines with the app's patch on the whole machine (tb_x16_jiffy, 2 minutes a run).
set -e
cd "$(dirname "$0")"
iverilog -g2012 -o /tmp/tb_x16_jcell.vvp -s tb_x16_jcell tb_x16_jcell.v ../rtl/trx/x16_jiffy.v && vvp /tmp/tb_x16_jcell.vvp | grep -E "PASS|FAIL|bad"
[ -n "$FULL" ] || exit 0
[ -f rom/rom.bin ] || { echo "jiffy: skipped (no rom/rom.bin)"; exit 0; }
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
IEC_BUS=${IEC_BUS:-../../common/iec_bus.v}
iverilog -g2012 -o /tmp/tb_x16_jiffy.vvp -s tb_x16_jiffy tb_x16_jiffy.v sd_app.v ddr2_model.v ../rtl/trx/x16_regs.v "$IEC_BUS" -c machine.f
run() { echo "$*: $(vvp /tmp/tb_x16_jiffy.vvp +n=16 "$@" | grep -E 'PASS|FAIL|byte|read|found' | tr '\n' ' ')"; }
python3 mk_jdrom.py --plain rom/rom.bin
run +speed=1 +jdrom=0
python3 mk_jdrom.py rom/rom.bin
run +speed=0; run +speed=1; run +speed=2; run +speed=1 +cpu_sel=1; run +speed=2 +cpu_sel=1; run +speed=1 +jd=0; run +speed=1 +nofile=1
run +speed=1 +j1541=1; run +speed=0 +j1541=1; run +speed=2 +j1541=1; run +speed=2 +cpu_sel=1 +j1541=1
run +speed=1 +late=2000; run +speed=0 +slow=10; run +speed=1 +slow=-10
