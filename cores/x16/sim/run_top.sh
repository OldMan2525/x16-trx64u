#!/bin/sh
# step 10 bench: x16_pixw frame addresses + the whole x16_top (~3 min). Needs gen/s816.v (sh gen816.sh, needs ghdl) and iverilog.
set -e
cd "$(dirname "$0")"
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
iverilog -g2012 -o /tmp/tb_x16_top.vvp -s tb_x16_top tb_x16_top.v ddr2_model.v ../rtl/trx/x16_top.v ../rtl/trx/x16_pixw.v ../rtl/trx/x16_regs.v -c machine.f
W=$(mktemp -d); cp ../rtl/src/vera/palette_ram.mem "$W"/      # VERA reads palette_ram.mem from the working directory
cd "$W"
vvp /tmp/tb_x16_top.vvp | grep -v '^VCD' | tail -${TAIL:-30}
