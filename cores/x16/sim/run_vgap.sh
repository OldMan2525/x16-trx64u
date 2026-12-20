#!/bin/sh
# tb_vera_gap: minimum access spacing of vera_x16 against an ideal model (see the header of tb_vera_gap.v). ~1 min.
cd "$(dirname "$0")" || exit 1
S=../rtl/src/vera; V=../rtl/vera
SRC="$V/vera_x16.v $V/main_ram_bram.v $V/sprite_ram.v $V/palette_ram.v $V/video_vga_x16.v $V/audio_x16.v $V/mult_accum.v $S/addr_data.v \
 $S/vram_if.v $S/reset_sync.v $S/spi/spictrl.v $S/audio/psg.v $S/audio/pcm.v $S/audio/audio_fifo.v \
 $S/graphics/composer.v $S/graphics/layer_renderer.v $S/graphics/layer_line_buffer.v \
 $S/graphics/sprite_renderer.v $S/graphics/sprite_line_buffer.v $S/dpram.v"
iverilog -g2012 -o /tmp/tb_vera_gap.vvp -s tb_vera_gap tb_vera_gap.v $SRC && vvp /tmp/tb_vera_gap.vvp | grep -E '^gap|^vgap'
