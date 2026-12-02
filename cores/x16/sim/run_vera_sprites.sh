#!/bin/sh
# "sh run_vera_sprites.sh ref" swaps main_ram_bram.v for ref_main_ram_upstream.v (upstream SPRAM-model timing, index bug fixed) and diffs the frame dumps.
# Run from anywhere: iverilog -g2012 bench for vera_x16.
cd "$(dirname "$0")" || exit 1
S=../rtl/src/vera; V=../rtl/vera
SRC="$V/vera_x16.v $V/main_ram_bram.v $V/sprite_ram.v $V/palette_ram.v $V/video_vga_x16.v $V/audio_x16.v $V/mult_accum.v $S/addr_data.v \
 $S/vram_if.v $S/reset_sync.v $S/spi/spictrl.v $S/audio/psg.v $S/audio/pcm.v $S/audio/audio_fifo.v \
 $S/graphics/composer.v $S/graphics/layer_renderer.v $S/graphics/layer_line_buffer.v \
 $S/graphics/sprite_renderer.v $S/graphics/sprite_line_buffer.v $S/dpram.v"

iverilog -g2012 -o /tmp/tb_vera_sprites.vvp -s tb_vera_sprites tb_vera_sprites.v $SRC && vvp /tmp/tb_vera_sprites.vvp | tail -25
if [ "$1" = ref ]; then
  cp /tmp/spr_frame.txt /tmp/spr_ours.txt
  iverilog -g2012 -o /tmp/tb_vera_sprites_ref.vvp -s tb_vera_sprites tb_vera_sprites.v $(echo $SRC | sed "s#$V/main_ram_bram.v#ref_main_ram_upstream.v#") && vvp /tmp/tb_vera_sprites_ref.vvp | tail -3
  cmp /tmp/spr_frame.txt /tmp/spr_ours.txt && echo "ref-vs-bram frames IDENTICAL"
fi
