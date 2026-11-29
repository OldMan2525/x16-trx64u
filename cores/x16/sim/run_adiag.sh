#!/bin/sh
# audio diagnostic ($9F60-$9F6F) bench on x16_machine. Needs gen/s816.v (sh gen816.sh).
set -e
cd "$(dirname "$0")"
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
iverilog -g2012 -o /tmp/tb_x16_adiag.vvp -s tb_x16_adiag tb_x16_adiag.v -c machine.f
W=$(mktemp -d); cp ../rtl/src/vera/palette_ram.mem "$W"/
cd "$W"
vvp /tmp/tb_x16_adiag.vvp | grep -v '^VCD' | tail -${TAIL:-30}
