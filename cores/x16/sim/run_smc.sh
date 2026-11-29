#!/bin/sh
set -e
cd "$(dirname "$0")"
iverilog -g2012 -o /tmp/tb_x16_smc.vvp tb_x16_smc.v ../rtl/trx/x16_keys.v ../rtl/trx/x16_smc.v
vvp /tmp/tb_x16_smc.vvp | tail -5
