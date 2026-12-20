#!/bin/sh
# SNES pad model bench (x16_pad.v): serial order, ID bits, KERNAL presence rule.
set -e
cd "$(dirname "$0")"
iverilog -g2012 -o /tmp/tb_x16_pad.vvp tb_x16_pad.v ../rtl/trx/x16_pad.v
vvp -n /tmp/tb_x16_pad.vvp | tail -${TAIL:-5}
