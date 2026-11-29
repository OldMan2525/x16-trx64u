#!/bin/sh
cd "$(dirname "$0")" || exit 1
S=../rtl/src
iverilog -g2012 -o /tmp/tb_audio.vvp -s tb_audio tb_audio.v ../rtl/vera/audio_x16.v $S/vera/audio/psg.v $S/vera/audio/pcm.v $S/vera/audio/audio_fifo.v $S/vera/dpram.v $S/jt51/jt51*.v && vvp /tmp/tb_audio.vvp | tail -${TAIL:-40}
