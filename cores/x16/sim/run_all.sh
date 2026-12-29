#!/bin/sh
# every bench of the core in turn (about 10 min): prints one result line per bench. run_boot is not part of it (long).
cd "$(dirname "$0")" || exit 1
for t in cpu cpu02 bus pace drvgate regs raster top smc audio vera vgap vstress mem wram sd clk pad iec iecdrv jiffy l2; do
  [ -f run_$t.sh ] || { echo "$t: (no run_$t.sh)"; continue; }
  echo "== $t: $(TAIL=40 sh run_$t.sh 2>&1 | grep -i -E 'pass|fail|error' | grep -v '^ok' | tail -3 | tr '\n' ' ')"
done
