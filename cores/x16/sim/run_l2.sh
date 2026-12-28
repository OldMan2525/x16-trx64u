#!/bin/sh
# layer2_x16.v (the generated layer-2 shell) elaborated with the real x16_top, the host's iec_bus (default: the tree this core lies in; REF=<checkout> names another) and drive_leds_map, and drive_l2 as the
# stub drive_l2_empty.v (iverilog cannot read Gideon's VHDL): checks every port name of the drive_l2 / iec_bus instances of the 1541 wiring and the module's own ports (iverilog -Wall
# is not used: only errors and unresolved modules count). No simulation. Needs gen/s816.v (sh gen816.sh).
set -e
cd "$(dirname "$0")"
REF=${REF:-../../..}
[ -f "$REF/cores/common/iec_bus.v" ] || { echo "l2: FAIL, no host tree at $REF (REF=<checkout of the release>)"; exit 1; }
rm -f /tmp/x16_l2.vvp
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
iverilog -g2012 -o /tmp/x16_l2.vvp -s layer2_x16 ../layer2_x16.v $REF/cores/common/iec_bus.v $REF/cores/common/drive_l2_empty.v ../mono/drive_leds_map.v ../rtl/trx/x16_drvgate.v \
  ../rtl/trx/x16_top.v ../rtl/trx/x16_pixw.v ../rtl/trx/x16_regs.v -c machine.f 2>&1 | grep -v "timescale\|sorry\|^$" | head -20
[ -s /tmp/x16_l2.vvp ] || { echo "l2: FAIL, does not elaborate"; exit 1; }
echo "l2: elaborated (layer2_x16 + drive_l2 stub): $(ls -la /tmp/x16_l2.vvp | awk '{print $5}') bytes, pass"
