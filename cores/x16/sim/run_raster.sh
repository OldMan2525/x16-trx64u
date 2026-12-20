#!/bin/sh
# the idle raster of x16_top: 527,052 / 628,992 sys_clk per frame (60 / 50 Hz, VID 0A3 b0). Needs gen/s816.v (sh gen816.sh) and iverilog.
set -e
cd "$(dirname "$0")"
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
iverilog -g2012 -o /tmp/tb_x16_raster.vvp -s tb_x16_raster tb_x16_raster.v ../rtl/trx/x16_top.v ../rtl/trx/x16_pixw.v ../rtl/trx/x16_regs.v -c machine.f
W=$(mktemp -d); cp ../rtl/src/vera/palette_ram.mem "$W"/
cd "$W"
vvp /tmp/tb_x16_raster.vvp | grep -v '^VCD' | tail -${TAIL:-12}
