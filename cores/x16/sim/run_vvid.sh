#!/bin/sh
# tb_vera_vid: picture stays intact while the CPU side hammers VRAM (see the header of tb_vera_vid.v). usage: run_vvid.sh [+g=5]   (~100 s; +g=3 shows the starvation)
cd "$(dirname "$0")" || exit 1
S=../rtl/src/vera; V=../rtl/vera
SRC="$V/vera_x16.v $V/main_ram_bram.v $V/sprite_ram.v $V/palette_ram.v $V/video_vga_x16.v $V/audio_x16.v $V/mult_accum.v $S/addr_data.v \
 $S/vram_if.v $S/reset_sync.v $S/spi/spictrl.v $S/audio/psg.v $S/audio/pcm.v $S/audio/audio_fifo.v \
 $S/graphics/composer.v $S/graphics/layer_renderer.v $S/graphics/layer_line_buffer.v \
 $S/graphics/sprite_renderer.v $S/graphics/sprite_line_buffer.v $S/dpram.v"
iverilog -g2012 -o /tmp/tb_vera_vid.vvp -s tb_vera_vid tb_vera_vid.v $SRC && vvp /tmp/tb_vera_vid.vvp ${@:-+g=5} | grep -E '^frame|^vvid'
