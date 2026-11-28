# Standalone out-of-context synthesis of x16_top (the core side of the large build) on the XC7A50T, to read LUT / FF / BRAM / DSP before the 30 minute flat build.
# Run from host/ (the working directory the skill command uses), e.g. on the VM:
#   docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v ~/TRX64U-MultiCore:/w -w /w/host vivado-env:2024.1 vivado -mode batch -nojournal -nolog -source /w/cores/x16/synth_check.tcl 2>&1 | grep -E "ERROR|CRITICAL|=== |Finished Synth"
# Output: ../x16-synth-out/{utilization.rpt,utilization_hier.rpt}; delete that directory afterwards. The top's ports are left as ports (no I/O buffers).
set part xc7a50tfgg484-1
set x16 ../cores/x16
set x16_out ../x16-synth-out
file mkdir $x16_out
source $x16/core_sources.tcl
create_project -in_memory -part $part
set_property target_language Verilog [current_project]
x16_read
synth_design -top x16_top -part $part -mode out_of_context
report_utilization -file $x16_out/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 3 -file $x16_out/utilization_hier.rpt
set fh [open $x16_out/utilization.rpt]; set u [read $fh]; close $fh
puts "=== x16_top OOC utilisation (full report: $x16_out/utilization.rpt)"
foreach l [split $u "\n"] {
  if {[regexp {^\| (Slice LUTs|LUT as Logic|LUT as Memory|Slice Registers|Block RAM Tile|\s+RAMB36/FIFO\*|\s+RAMB18|DSPs)\s*\|} $l]} { puts "=== $l" }
}
set fh [open $x16_out/utilization_hier.rpt]; set h [read $fh]; close $fh
puts "=== hierarchical (Instance | Module | Total LUTs | Logic LUTs | LUTRAMs | SRLs | FFs | RAMB36 | RAMB18 | DSP Blocks):"
foreach l [split $h "\n"] { if {[string match "| *" $l]} { puts "=== $l" } }
puts "=== synth_check done"
