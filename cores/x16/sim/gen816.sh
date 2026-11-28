#!/bin/sh
# Regenerate sim/gen/s816.v (Verilog) from the vendored VHDL with GHDL. Needs ghdl.
set -e
cd "$(dirname "$0")/../rtl/src/s816"
mkdir -p ../../../sim/gen
ghdl -a --std=08 -frelaxed -fsynopsys s816_pkg.vhd s816_bcdadder.vhd s816_addsubbcd.vhd s816_addrgen.vhd s816_alu.vhd s816_mcode.vhd s816_cpu.vhd
ghdl --synth --std=08 -frelaxed -fsynopsys --out=verilog s816_cpu > ../../../sim/gen/s816.v
rm -f *.cf
