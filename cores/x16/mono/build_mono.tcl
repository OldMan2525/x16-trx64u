# X16: the Commander X16 as a LARGE core - one full bitstream of the XC7A50T, no partition. Derived from cores/snes/mono/build_mono.tcl by cores/x16/tools/gen_mono.py
# (flow of cores/zxnext/mono/build_mono.tcl): the host top (mono/host/top.v, the SNES copy + clk_m = 25 MHz from mmcm_ddr CLKOUT3) and layer2_x16 (as the module "layer2"
# top.v instantiates) in ONE design. Pins and timing constraints are the host's own (mono/host/*.xdc, clk_m in its asynchronous clock groups); the machine needs no
# multicycle paths (everything runs on clk_m, 40 ns). Nothing under host/ is edited: Vivado's working directory is host/ and this script is read from cores/x16/mono/.
#
# Environment (all optional): TRX_BUILD output directory under host/ (default build_mono); TRX_STOP synth | place | route (default route = also writes the bitstream);
#   TRX_FEATURES host blocks (default jtag); TRX_DEFS extra Verilog defines (NO_NET NO_C64VIDEO: no Ethernet, no VIC path, no C64 text);
#   TRX_STUB host modules replaced by a port-compatible stub (cores/x16/mono/stubs): overlay (the menu overlay, 3.5 RAMB36; the generic core app draws on the pixel layer).
# The host files this build reads are this core's OWN COPY in cores/x16/mono/host/ ($hd; mono/host/FROM). Where a comment below says host/X, it means mono/host/X.
set part xc7a50tfgg484-1
set bdir build_mono
if {[info exists ::env(TRX_BUILD)] && $::env(TRX_BUILD) ne ""} { set bdir $::env(TRX_BUILD) }
set stop route
if {[info exists ::env(TRX_STOP)] && $::env(TRX_STOP) ne ""} { set stop $::env(TRX_STOP) }
set fpga_type 2
set core ../vendor/icepi
source ../tools/vivado_lib.tcl
set common ../cores/common
set hd     ../cores/x16/mono/host
set x16    ../cores/x16
file mkdir $bdir
set ::trx_build $bdir
set ::env(TRX_MONO) 1


# the host's VHDL list (Gideon's blocks, the RISC-V with its caches)
source $hd/gideon_vhdl.tcl

# Defines: the host's switches from TRX_FEATURES (as the reference core derives them) and the variant's
set trx_on {jtag}
if {[info exists ::env(TRX_FEATURES)] && $::env(TRX_FEATURES) ne ""} { set trx_on [split $::env(TRX_FEATURES) ", "] }
set defs {}
if {"uci" ni $trx_on}     { lappend defs NO_UCI }
if {"jtag" ni $trx_on}    { lappend defs NO_JTAG_DBG }
if {"streams" ni $trx_on} { lappend defs NO_STREAMS }
if {[info exists ::env(TRX_DEFS)]} { foreach d $::env(TRX_DEFS) { lappend defs $d } }
set defs [lsort -unique $defs]
set synth_defs {}
foreach d $defs { lappend synth_defs -verilog_define $d }
puts "=== x16 mono: defines $defs"

create_project -in_memory -part $part
set_property target_language Verilog [current_project]
set_msg_config -id {Project 1-486} -new_severity INFO

trx_ip gt_hdmi xilinx.com:ip:gtwizard [list \
  CONFIG.identical_val_tx_line_rate {1.5} \
  CONFIG.identical_val_tx_reference_clock {150.000} \
  CONFIG.identical_val_rx_line_rate {1.5} \
  CONFIG.identical_val_rx_reference_clock {150.000} \
  CONFIG.identical_val_no_rx {true} \
  CONFIG.gt0_val {true} CONFIG.gt1_val {true} CONFIG.gt2_val {true} CONFIG.gt3_val {true} \
  CONFIG.gt0_val_tx_refclk {REFCLK0_Q0} CONFIG.gt1_val_tx_refclk {REFCLK0_Q0} \
  CONFIG.gt2_val_tx_refclk {REFCLK0_Q0} CONFIG.gt3_val_tx_refclk {REFCLK0_Q0} \
  CONFIG.gt0_val_encoding {None} CONFIG.gt0_val_tx_data_width {20} CONFIG.gt0_val_tx_int_datawidth {20} \
  CONFIG.gt0_val_txbuf_en {true} CONFIG.gt0_usesharedlogic {1} CONFIG.gt_val_drp {false} \
]

# host (the file list of host/build.tcl as in cores/amiga1200/mono/build_mono.tcl)
read_verilog -sv $hd/hdmi_gtp.v
# T164 G4: the encoder is mono/host/hdmi_enc (six forked files); the three unforked ones come from the vendor tree
read_verilog -sv [list {*}[glob $hd/hdmi_enc/*.sv] $hd/hdmi_enc/hdmi.v $core/hdmi/audio_sample_packet.sv $core/hdmi/audio_info_frame.sv \
  $core/hdmi/source_product_description_info_frame.sv]
set host_v [list $hd/top.v $hd/vic_scaler.v $hd/pal_ram.v $hd/hdmi_out.v $hd/hdmi_timing.v $hd/mode_req.v $hd/cdce_mode.v $hd/tmds_rep.v $hd/mode_ctl.v $hd/c64u_keyboard.v $hd/bling_keyboard.v $hd/jtag_dbg.v $hd/ddr2_port.v $hd/ddr2_ctrl.v $hd/ddr2_lean.v $hd/cal_seq.v $hd/i2s_out.v $hd/trx_gain.v $hd/trx_tone.v $hd/portlock_clk.v $hd/esp_ctl.v $hd/ui_buttons.v \
  $hd/con_ring.v $hd/pktport_host.v $hd/app_i2c.v $hd/overlay.v $hd/usb_phy.v $common/iec_bus.v \
  $hd/cart_fill.v $common/trx_io.v $common/trx_sys.v $common/dma_win.v $hd/pix_layer.v $hd/av_rgb.v $hd/c64_text.v $common/trx_engine.v \
  $common/drv_dbg.v $hd/app_input.v $hd/rv_dbg.v $hd/bling_io.v $hd/case_leds.v $hd/reu_ddr_map.v $hd/dfx_decouple.v]
# a variant may leave a host block out: its file is replaced by a stub with the same ports (cores/x16/mono/stubs), mono/host stays as it is
if {[info exists ::env(TRX_STUB)]} {
  foreach m $::env(TRX_STUB) {
    set k [lsearch -exact $host_v $hd/$m.v]
    if {$k < 0} { error "TRX_STUB: no host file $m.v" }
    set host_v [lreplace $host_v $k $k $x16/mono/stubs/${m}_stub.v]
    puts "=== x16 mono: host block $m stubbed"
  }
}
read_verilog $host_v
# the 1541's LED map (the drive itself, drive_l2 / drive_unit / drive_mem and Gideon's 1541, is in $gvhdl above; iec_bus.v is in host_v)
read_verilog ../cores/c1541/drive_leds_map.v
read_vhdl -library work $gvhdl
# T259 D30: the A/V port's DAC block (the scan-out av_rgb.v is in hdmi_out.v's list above)
read_verilog [list $common/av_port.v]

# layer 2: the X16 (core_sources.tcl: rtl/trx glue, VERA, CPUs, jt51, VIA); layer2_x16.v becomes the module "layer2" that top.v instantiates
set x16_out $bdir
source $x16/core_sources.tcl
x16_read
set fh [open $x16/layer2_x16.v]; set txt [read $fh]; close $fh
set n [regsub {module layer2_x16 } $txt {module layer2 } txt]
if {$n != 1} { error "layer2_x16.v: 'module layer2_x16 ' not found exactly once" }
set fh [open $bdir/layer2_mono.v w]; puts -nonewline $fh $txt; close $fh
read_verilog $bdir/layer2_mono.v

read_xdc $hd/ddr2_pins.xdc
read_xdc $hd/pins.xdc
read_xdc $hd/gtp_pins.xdc
read_xdc $hd/usb_pins.xdc
read_xdc ../cores/x16/mono/avid_pins.xdc   ;# T259 P6: the A/V port's balls

set incs [list $core $hd]
synth_design -top top -part $part -generic FPGA_TYPE=$fpga_type -include_dirs $incs {*}$synth_defs
report_utilization -file $bdir/utilization_synth.rpt
report_utilization -hierarchical -hierarchical_depth 8 -file $bdir/utilization_hier_synth.rpt
write_checkpoint -force $bdir/synth.dcp
puts "=== x16 mono: synthesis done"
if {$stop eq "synth"} { return }

opt_design
opt_design -control_set_merge
trx_mtim_static   ;# T259 D31: tools/vivado_lib.tcl
write_checkpoint -force $bdir/opt.dcp
report_utilization -file $bdir/utilization_opt.rpt

proc impl_pass {place_dir} {
  place_design -directive $place_dir
  phys_opt_design -directive AggressiveExplore
  if {$::stop eq "place"} { return 1000.0 }
  route_design -directive Explore
  phys_opt_design -directive AggressiveExplore
  set p [get_timing_paths -setup -max_paths 1]
  if {[llength $p] == 0} { return 1000.0 }
  foreach d {AlternateReplication AggressiveFanoutOpt} {
    if {[get_property SLACK $p] >= 0} break
    phys_opt_design -directive $d
    set p [get_timing_paths -setup -max_paths 1]
    puts "=== post-route phys_opt $d: WNS [get_property SLACK $p] ns"
  }
  return [get_property SLACK $p]
}
# pass 1 is the C128's flat flow
set wns [impl_pass ExtraTimingOpt]
puts "=== impl pass 1 (ExtraTimingOpt): WNS $wns ns"
if {$wns < 0 && $stop eq "route"} {
  write_checkpoint -force $bdir/routed_pass1.dcp
  set best $wns; set best_dcp $bdir/routed_pass1.dcp
  foreach dir {AltSpreadLogic_high} {
    open_checkpoint $bdir/opt.dcp
    set w [impl_pass $dir]
    puts "=== impl pass ($dir): WNS $w ns"
    if {$w > $best} { set best $w; write_checkpoint -force $bdir/routed_alt.dcp; set best_dcp $bdir/routed_alt.dcp }
  }
  open_checkpoint $best_dcp
  puts "=== kept: $best_dcp (WNS $best ns)"
}
write_checkpoint -force $bdir/routed.dcp
report_utilization -file $bdir/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 8 -file $bdir/utilization_hier.rpt
report_timing_summary -max_paths 5 -file $bdir/timing.rpt
report_route_status -file $bdir/route_status.rpt
report_design_analysis -congestion -file $bdir/congestion.rpt
puts "=== x16 mono: reports written"
if {$stop eq "route"} {
  write_bitstream -force $bdir/x16_mono.bit
  puts "=== bitstream: $bdir/x16_mono.bit [file size $bdir/x16_mono.bit] bytes"
}
