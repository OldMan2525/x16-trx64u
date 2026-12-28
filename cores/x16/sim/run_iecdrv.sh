#!/bin/sh
# IEC drive bench: the real KERNAL's LISTEN to device 9 on the CPU, through x16_machine + the host's iec_bus + a behavioural 1541 on the board pins (tb_x16_iecdrv),
# device present and absent, at 10 and 8 MHz. Needs the real ROM at sim/rom/rom.bin (LOCAL) and the host's iec_bus ($IEC_BUS, default: the tree this core lies in).
# Default: --fast (no boot, a few seconds each). FULL=1: the real boot (ioinit, ramtas, cint, ...) then LISTN through CBDOS' unit check, ~145 ms simulated (~12 min each).
set -e
cd "$(dirname "$0")"
[ -f rom/rom.bin ] || { echo "iecdrv: skipped (no rom/rom.bin)"; exit 0; }
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
if [ -n "$FULL" ]; then python3 mk_iecrom.py rom/rom.bin >/dev/null; MS=${MAXMS:-220}; else python3 mk_iecrom.py --fast rom/rom.bin >/dev/null; MS=${MAXMS:-30}; fi
iverilog -g2012 -o /tmp/tb_x16_iecdrv.vvp -s tb_x16_iecdrv tb_x16_iecdrv.v sd_app.v ddr2_model.v ../rtl/trx/x16_regs.v ../rtl/trx/x16_drvgate.v ${IEC_BUS:-../../common/iec_bus.v} -c machine.f
if [ $# -gt 0 ]; then vvp /tmp/tb_x16_iecdrv.vvp +maxms=$MS "$@" | grep -v '^VCD'; exit 0; fi
for a in "+speed=1" "+speed=0" "+speed=1 +nodev=1" "+speed=0 +nodev=1" "+speed=0 +selftest=1"; do
  echo "$a: $(vvp /tmp/tb_x16_iecdrv.vvp +maxms=$MS $a | grep -E 'status|PASS|FAIL' | tr '\n' ' ')"
done
# issue #10: without the gate the same call never returns (the bench must see it)
vvp /tmp/tb_x16_iecdrv.vvp +maxms=$MS +speed=0 +selftest=1 +nogate=1 | grep -q 'timeout' && echo "+selftest=1 +nogate=1: hangs, as it must: PASS" || echo "+selftest=1 +nogate=1: FAIL, the hang is not seen"
# issue #4: device 8 through the real boot (CMDR-DOS sdcard_check): no card -> the KERNAL sends it to the IEC bus; card -> DOS takes it. Needs FULL=1 (long: ~150 ms of simulation each).
if [ -n "$FULL" ] || [ -n "$DEV8" ]; then
  python3 mk_iecrom.py --dev=8 rom/rom.bin >/dev/null
  [ -f /tmp/iecdrv_sd.img ] || python3 mk_sdimg.py /tmp/iecdrv_sd.img 16 >/dev/null
  iverilog -g2012 -o /tmp/tb_x16_iecdrv.vvp -s tb_x16_iecdrv tb_x16_iecdrv.v sd_app.v ddr2_model.v ../rtl/trx/x16_regs.v ../rtl/trx/x16_drvgate.v ${IEC_BUS:-../../common/iec_bus.v} -c machine.f
  echo "dev8 nocard: $(vvp /tmp/tb_x16_iecdrv.vvp +maxms=${MAXMS:-260} +dev=8 | grep -E 'status|PASS|FAIL' | tr '\n' ' ')"
  echo "dev8 card:   $(vvp /tmp/tb_x16_iecdrv.vvp +maxms=${MAXMS:-260} +dev=8 +sd=/tmp/iecdrv_sd.img | grep -E 'status|PASS|FAIL' | tr '\n' ' ')"
fi
