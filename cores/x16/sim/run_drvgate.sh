#!/bin/sh
# the virtual 1541 stays off the IEC bus until its firmware runs (issue #10, tb_x16_drvgate.v), a second
set -e
cd "$(dirname "$0")"
iverilog -g2012 -o /tmp/tb_x16_drvgate.vvp -s tb_x16_drvgate tb_x16_drvgate.v ../rtl/trx/x16_drvgate.v && vvp /tmp/tb_x16_drvgate.vvp | grep -v finish
