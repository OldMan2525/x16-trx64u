#!/bin/sh
# SD card bench (tb_x16_sd): x16_sdif + VERA's spictrl + DDR2 model + app model. Usage: run_sd.sh [+badtag=1] [+ag=N] [+gap=N]
set -e
cd "$(dirname "$0")"
IMG=${SD_IMG:-/tmp/x16_sd_test.img}
[ -f "$IMG" ] || python3 -c "
import random; r=random.Random(7); open('$IMG','wb').write(bytes(r.randrange(256) for _ in range(2*1024*1024)))"
S=../rtl/src/vera; V=../rtl/vera; T=../rtl/trx
iverilog -g2012 ${PARAMS} -o /tmp/tb_x16_sd.vvp -s tb_x16_sd tb_x16_sd.v sd_app.v ddr2_model.v $T/x16_regs.v $T/x16_sdif.v $T/x16_sd.v $T/x16_sdmv.v $T/x16_ddrx.v \
 $V/vera_x16.v $V/main_ram_bram.v $V/sprite_ram.v $V/palette_ram.v $V/video_vga_x16.v $V/audio_x16.v $V/mult_accum.v $S/addr_data.v \
 $S/vram_if.v $S/reset_sync.v $S/spi/spictrl.v $S/audio/psg.v $S/audio/pcm.v $S/audio/audio_fifo.v \
 $S/graphics/composer.v $S/graphics/layer_renderer.v $S/graphics/layer_line_buffer.v $S/graphics/sprite_renderer.v $S/graphics/sprite_line_buffer.v $S/dpram.v
W=$(mktemp -d); cp $S/palette_ram.mem "$W"/
if [ $# -gt 0 ] || [ -n "$PARAMS" ]; then cd "$W"; vvp /tmp/tb_x16_sd.vvp +sd=$IMG "$@" | grep -v '^VCD' | tail -${TAIL:-40}; exit 0; fi
(cd "$W"; vvp /tmp/tb_x16_sd.vvp +sd=$IMG | grep -v '^VCD' | tail -${TAIL:-40})
# answers after 1 ms: the machine runs on (a write waits for a given-up read); the same with GRACE = 40 us: the machine is held
PARAMS="-Ptb_x16_sd.LAT=100000" sh ./run_sd.sh | grep -E "FAIL|PASS"
PARAMS="-Ptb_x16_sd.LAT=100000 -Ptb_x16_sd.GRACE=1000" sh ./run_sd.sh | grep -E "FAIL|PASS"
