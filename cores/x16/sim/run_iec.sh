#!/bin/sh
# IEC glue bench (tb_x16_iec): x16_iec + the real via6522.
cd "$(dirname "$0")" || exit 1
iverilog -g2012 -o /tmp/tb_x16_iec.vvp -s tb_x16_iec tb_x16_iec.v ../rtl/trx/x16_iec.v ../rtl/src/via/via6522.v && vvp /tmp/tb_x16_iec.vvp | grep -v '^VCD' | tail -${TAIL:-30}
