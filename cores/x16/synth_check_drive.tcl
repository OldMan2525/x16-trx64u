# Out-of-context synthesis of the virtual 1541 alone (Gideon's drive_l2 with drive_unit / drive_mem / floppy_param_mem, VHDL of mono/host/gideon_vhdl.tcl) on the XC7A50T,
# to read its LUT / FF / BRAM before the flat build (the 1541 is not in x16_top, so synth_check.tcl does not count it). Run from host/ like synth_check.tcl:
#   docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v ~/TRX64U-MultiCore:/w -w /w/host vivado-env:2024.1 vivado -mode batch -nojournal -nolog -source /w/cores/x16/synth_check_drive.tcl 2>&1 | grep -E "ERROR|CRITICAL|=== "
# Expected (estimate from the VHDL): about 2,000 LUT, 1,400 FF, 1 RAMB18 (floppy_param_mem 512 x 32); the 32-line cache of drive_mem is LUT RAM. Output: ../x16-synth-out/utilization_drive.rpt
set part xc7a50tfgg484-1
set hd ../cores/x16/mono/host
set out ../x16-synth-out
file mkdir $out
source $hd/gideon_vhdl.tcl
create_project -in_memory -part $part
set_property target_language Verilog [current_project]
read_vhdl -library work $gvhdl
synth_design -top drive_l2 -part $part -mode out_of_context
report_utilization -file $out/utilization_drive.rpt
report_utilization -hierarchical -hierarchical_depth 2 -file $out/utilization_drive_hier.rpt
set fh [open $out/utilization_drive.rpt]; set u [read $fh]; close $fh
foreach l [split $u "\n"] {
  if {[regexp {^\| (Slice LUTs|LUT as Logic|LUT as Memory|Slice Registers|Block RAM Tile|\s+RAMB36/FIFO\*|\s+RAMB18|DSPs)\s*\|} $l]} { puts "=== drive_l2 $l" }
}
puts "=== synth_check_drive done"
