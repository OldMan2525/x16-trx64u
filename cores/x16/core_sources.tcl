# Commander X16 core: the source list of the core-side top x16_top (rtl/trx/x16_top.v). Sourced from host/ (Vivado's working directory) by mono/build_mono.tcl and by
# synth_check.tcl, so the paths are relative to host/. Caller sets x16_out (a directory that exists; this script writes vera_x16_mono.v there).
#   no ROM, no generated file in the repo: rom.bin comes from the user through the app (docs/DEVELOPMENT.md).
# Unmodified upstream: rtl/src (fvdhoef/vera-module MIT, hoglet67 cpu_65c02 ALU, jt51 GPL-3, via6522 BSD, s816 GPL-3: rtl/NOTICE); glue and patched copies: rtl/trx, rtl/vera,
# rtl/cpu65c02. NOT read: rtl/src/vera/top.v (the iCE40 top), rtl/src/vera/main_ram.v (SPRAM; rtl/vera/main_ram_bram.v replaces it), rtl/src/vera/video/* (rtl/vera/video_vga_x16.v).
if {![info exists x16]} { set x16 ../cores/x16 }
set src $x16/rtl/src
set x16_vlist [concat \
  [lsort [glob $x16/rtl/trx/*.v]] \
  [lsort [glob $x16/rtl/vera/*.v]] \
  [list $src/vera/addr_data.v $src/vera/dpram.v $src/vera/vram_if.v $src/vera/reset_sync.v $src/vera/spi/spictrl.v \
        $src/vera/audio/psg.v $src/vera/audio/pcm.v $src/vera/audio/audio_fifo.v \
        $src/vera/graphics/composer.v $src/vera/graphics/layer_renderer.v $src/vera/graphics/layer_line_buffer.v \
        $src/vera/graphics/sprite_renderer.v $src/vera/graphics/sprite_line_buffer.v] \
  [list $x16/rtl/cpu65c02/cpu_65c02_x16.v $src/cpu65c02/ALU.v $src/via/via6522.v] \
  [lsort [glob $src/jt51/*.v]]]
# The design is one flat namespace: the host reads Gideon's VHDL entities `dpram` and `via6522`, which our upstream VERA (dpram.v) and VIA (via6522.v) also define. Every Verilog
# file of the list is copied into $x16_out/rn with those two names made x16_dpram / x16_via6522 (whole words only; instances and definitions alike, rtl/src stays pristine).
# vera_x16.v also reads palette_ram.mem with $readmemh from the working directory: its default gets the absolute path of the vendored image (one more patched text).
set x16_pal [file normalize $src/vera/palette_ram.mem]
file mkdir $x16_out/rn
set x16_rn {}
set x16_i 0
foreach f $x16_vlist {
  set fh [open $f]; set t [read $fh]; close $fh
  regsub -all {\mdpram\M} $t x16_dpram t
  regsub -all {\mvia6522\M} $t x16_via6522 t
  if {[file tail $f] eq "vera_x16.v"} {
    if {[regsub -all {parameter PALETTE_INIT = "palette_ram.mem"} $t "parameter PALETTE_INIT = \"$x16_pal\"" t] != 1} { error "vera_x16.v: PALETTE_INIT default not found exactly once" }
  }
  set o [format "%s/rn/%03d_%s" $x16_out $x16_i [file tail $f]]
  set fh [open $o w]; puts -nonewline $fh $t; close $fh
  lappend x16_rn $o
  incr x16_i
}
# the 65C816 (VHDL-2008 as GHDL was run in sim/gen816.sh; package first)
set x16_vhdl [list $src/s816/s816_pkg.vhd $src/s816/s816_bcdadder.vhd $src/s816/s816_addsubbcd.vhd $src/s816/s816_alu.vhd \
                   $src/s816/s816_addrgen.vhd $src/s816/s816_mcode.vhd $src/s816/s816_cpu.vhd]
proc x16_read {} {
  global x16_rn x16_vhdl
  read_verilog $x16_rn
  read_vhdl -vhdl2008 -library work $x16_vhdl
}
