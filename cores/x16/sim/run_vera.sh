#!/bin/sh
# Run from anywhere: iverilog -g2012 bench for vera_x16.
cd "$(dirname "$0")" || exit 1
S=../rtl/src/vera; V=../rtl/vera
SRC="$V/vera_x16.v $V/main_ram_bram.v $V/sprite_ram.v $V/palette_ram.v $V/video_vga_x16.v $V/audio_x16.v $V/mult_accum.v $S/addr_data.v \
 $S/vram_if.v $S/reset_sync.v $S/spi/spictrl.v $S/audio/psg.v $S/audio/pcm.v $S/audio/audio_fifo.v \
 $S/graphics/composer.v $S/graphics/layer_renderer.v $S/graphics/layer_line_buffer.v \
 $S/graphics/sprite_renderer.v $S/graphics/sprite_line_buffer.v $S/dpram.v"
[ "$1" = lint ] && { iverilog -g2012 -Wall -o /tmp/vera_lint.vvp -s vera_x16 $SRC 2>&1 | grep -v "timescale\|sensitive" | head -20; exit 0; }
iverilog -g2012 -o /tmp/tb_vera.vvp -s tb_vera tb_vera.v $SRC && vvp /tmp/tb_vera.vvp | tail -20
