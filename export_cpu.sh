#!/usr/bin/env bash
# Exports the finished circuit of the X16's CPU from the last x16 build (nothing is built or changed): netlists and timing reports -> ~/x16-netlist.tar.gz
# One Vivado run, about 5 minutes. Safe to run again.
set -euo pipefail
stop() { trap - ERR; echo "STOP: $*" >&2; exit 1; }
trap 'echo "STOP: line $LINENO failed: $BASH_COMMAND" >&2' ERR
T=${T:-$HOME/trx-x16-0310}; O=$HOME/x16-netlist
if docker ps --format '{{.Image}} {{.Status}}' | grep vivado; then stop "another Vivado is running"; fi
[ -f "$T/cores/x16/rtl/trx/x16_cpu.v" ] || stop "$T is not the x16 build tree"
rm -rf "$O"; mkdir -p "$O"
echo "1/3 looking for the finished design of the last build"
dcp=$( { find ${ROOTS:-/srv/trx64-build "$T"} -type f -name routed.dcp -path '*build_mono_x16*' -printf '%T@ %p\n' 2>/dev/null || true; } | sort -rn | head -1 | cut -d' ' -f2-)
log=$( { find ${ROOTS:-/srv/trx64-build "$T"} -type f \( -name 'x16_mono.vivado.log.gz' -o -path '*build_mono_x16/vivado.log' \) -printf '%T@ %p\n' 2>/dev/null || true; } | sort -rn | head -1 | cut -d' ' -f2-)
if [ -n "$dcp" ]; then echo "    $dcp ($(date -r "$dcp" '+%d %b %H:%M'))"; cp "$dcp" "$O/routed.dcp"; else echo "    not kept: only the CPU is synthesized again, alone"; fi
if [ -n "$log" ]; then echo "    log $log"; case "$log" in *.gz) zcat "$log";; *) cat "$log";; esac | grep -i "65c02\|x16_cpu\|u02\|s816\|x16_bus\|Synth 8-3295\|Synth 8-327\|Synth 8-6859\|CRITICAL" | head -400 > "$O/synth_log.txt" || true; fi
cp "$T"/cores/x16/rtl/trx/x16_cpu.v "$T"/cores/x16/rtl/cpu65c02/cpu_65c02_x16.v "$T"/cores/x16/rtl/src/cpu65c02/ALU.v "$O/"; mkdir -p "$O/s816"; cp "$T"/cores/x16/rtl/src/s816/*.vhd "$O/s816/"
cat > "$O/export.tcl" <<'EOF'
cd /o
if {[file exists routed.dcp]} {
  open_checkpoint routed.dcp
  foreach {n m} {x16_cpu cpu x16_machine machine} {
    set c [lindex [get_cells -quiet -hierarchical -filter "ORIG_REF_NAME == $n || REF_NAME == $n"] 0]
    puts "=== export $n: '$c'"
    if {$c eq ""} { continue }
    if {[catch { write_verilog -force -mode funcsim -cell $c ${m}_netlist.v } e]} { puts "=== export $n failed: $e" }
    if {$m eq "cpu"} {
      set s [get_cells -quiet -hierarchical -filter "NAME =~ $c/* && IS_SEQUENTIAL"]
      puts "=== export: [llength $s] registers in the CPU"
      catch { report_timing -setup -from $s -max_paths 10 -file cpu_from_setup.rpt }
      catch { report_timing -setup -to $s -max_paths 10 -file cpu_to_setup.rpt }
      catch { report_timing -hold -to $s -max_paths 10 -file cpu_to_hold.rpt }
    }
  }
  catch { check_timing -verbose -file check_timing.rpt }
  catch { report_methodology -file methodology.rpt }
  catch { report_exceptions -file exceptions.rpt }
  catch { report_clocks -file clocks.rpt }
} else {
  read_verilog {x16_cpu.v cpu_65c02_x16.v ALU.v}
  read_vhdl -vhdl2008 [list s816/s816_pkg.vhd s816/s816_bcdadder.vhd s816/s816_addsubbcd.vhd s816/s816_alu.vhd s816/s816_addrgen.vhd s816/s816_mcode.vhd s816/s816_cpu.vhd]
  synth_design -mode out_of_context -top x16_cpu -part xc7a50tfgg484-1
  opt_design
  write_verilog -force -mode funcsim cpu_netlist.v
}
puts "=== export: done"
EOF
echo "2/3 Vivado exports it (a few minutes)"
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$O":/o -w /o vivado-env:2024.1 vivado -mode batch -nojournal -log /o/export.log -source /o/export.tcl 2>&1 | grep -E "^ERROR|=== export" || true
[ -s "$O/cpu_netlist.v" ] || { tail -15 "$O/export.log" 2>/dev/null; stop "no netlist"; }
echo "3/3 packing"
rm -f "$O/routed.dcp"
tar czf "$HOME/x16-netlist.tar.gz" -C "$HOME" x16-netlist
ls -l "$HOME/x16-netlist.tar.gz" "$O"/*_netlist.v
echo "DONE. On the Mac:  scp multicore:x16-netlist.tar.gz ~/Downloads/   and attach that file in the chat"
