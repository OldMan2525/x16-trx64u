#!/bin/sh
# VERA access stress (see tb_x16_vstress.v): real CPU + bus + cache + vera_x16, ideal VERA model. usage: run_vstress.sh [+cpu_sel=0|1] [+speed=0|1|2] [+seed=N] [+n=blocks] [+verbose=1]
# no arguments: both CPUs at speeds 0, 1, 2 (prints one PASS/FAIL line each).
set -e
cd "$(dirname "$0")"
[ -f gen/s816.v ] || sh gen816.sh >/dev/null 2>&1
R=../rtl/src; S=../rtl/src/vera; V=../rtl/vera
SRC="$V/vera_x16.v $V/main_ram_bram.v $V/sprite_ram.v $V/palette_ram.v $V/video_vga_x16.v $V/audio_x16.v $V/mult_accum.v $S/addr_data.v \
 $S/vram_if.v $S/reset_sync.v $S/spi/spictrl.v $S/audio/psg.v $S/audio/pcm.v $S/audio/audio_fifo.v \
 $S/graphics/composer.v $S/graphics/layer_renderer.v $S/graphics/layer_line_buffer.v \
 $S/graphics/sprite_renderer.v $S/graphics/sprite_line_buffer.v $S/dpram.v"
iverilog -g2012 ${PARAMS} -o /tmp/tb_x16_vstress.vvp tb_x16_vstress.v ddr2_model.v ../rtl/trx/x16_bus.v ../rtl/trx/x16_clk.v ../rtl/trx/x16_cpu.v ../rtl/trx/x16_cache.v ../rtl/trx/x16_ddrx.v ../rtl/cpu65c02/cpu_65c02_x16.v $R/cpu65c02/ALU.v gen/s816.v $SRC
if [ $# -gt 0 ]; then vvp /tmp/tb_x16_vstress.vvp "$@" | grep -v '^VCD'; exit 0; fi
rm -f /tmp/vstress_all.txt
for c in 0 1; do for s in 0 1 2; do vvp /tmp/tb_x16_vstress.vvp +cpu_sel=$c +speed=$s | grep -E '^vstress|^  (READ|VRAM|RAM|ROM|BANKED)' | head -${HEAD:-12} | tee -a /tmp/vstress_all.txt; done; done
# a deterministic program must leave the same RAM and VRAM at every speed and on both CPUs
nh=$(grep '^vstress HASH' /tmp/vstress_all.txt | sed 's/.*: RAM //; s/ (.*//' | sort -u | wc -l)
nf=$(grep -c '^vstress FAIL' /tmp/vstress_all.txt || true)
if [ "$nf" = 0 ] && [ "$nh" = 1 ]; then echo "vstress ALL PASS (6 runs, one RAM/VRAM hash)"; else echo "vstress ALL FAIL ($nf failing runs, $nh distinct hashes)"; fi
