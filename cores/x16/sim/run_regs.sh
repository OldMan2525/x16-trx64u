#!/bin/sh
set -e
cd "$(dirname "$0")"
iverilog -g2012 -o /tmp/tb_x16_regs.vvp tb_x16_regs.v ../rtl/trx/x16_regs.v
vvp /tmp/tb_x16_regs.vvp | tail -10
