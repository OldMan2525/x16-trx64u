#!/bin/sh
# IEC drive bench: the real KERNAL's LISTEN to device 9 on the CPU, through x16_machine + the host's iec_bus + a behavioural 1541 on the board pins (tb_x16_iecdrv),
# device present and absent, at 10 and 8 MHz. Needs the real ROM at sim/rom/rom.bin (LOCAL) and the host's iec_bus ($IEC_BUS: cores/common/iec_bus.v of a TRX64U-MultiCore checkout).
# Default: --fast (no boot, a few seconds each). FULL=1: the real boot (ioinit, ramtas, cint, ...) then LISTN through CBDOS' unit check, ~145 ms simulated (~12 min each).
set -e
cd "$(dirname "$0")"
[ -f rom/rom.bin ] || { echo "iecdrv: skipped (no rom/rom.bin)"; exit 0; }
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
if [ -n "$FULL" ]; then python3 mk_iecrom.py rom/rom.bin >/dev/null; MS=${MAXMS:-220}; else python3 mk_iecrom.py --fast rom/rom.bin >/dev/null; MS=${MAXMS:-30}; fi
iverilog -g2012 -o /tmp/tb_x16_iecdrv.vvp -s tb_x16_iecdrv tb_x16_iecdrv.v sd_app.v ddr2_model.v ../rtl/trx/x16_regs.v ${IEC_BUS:?set IEC_BUS to cores/common/iec_bus.v of a TRX64U-MultiCore checkout} -c machine.f
if [ $# -gt 0 ]; then vvp /tmp/tb_x16_iecdrv.vvp +maxms=$MS "$@" | grep -v '^VCD'; exit 0; fi
for a in "+speed=1" "+speed=0" "+speed=1 +nodev=1" "+speed=0 +nodev=1"; do
  echo "$a: $(vvp /tmp/tb_x16_iecdrv.vvp +maxms=$MS $a | grep -E 'status|PASS|FAIL' | tr '\n' ' ')"
done
