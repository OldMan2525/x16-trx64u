#!/usr/bin/env bash
# TEST BUILD, not for release: the XC7A100T file of the X16 core with the same sources and another placement (place_design Explore instead of ExtraTimingOpt), and Vivado's clock crossing
# report in the log. The 100T file of v0.4.0 types wrong characters and loads nothing on the user's board; the same sources work on the XC7A50T, and timing is met on both.
#   bash scripts/t100alt.sh all    tree, app, one Vivado run (about 40 minutes), pack -> ~/trx64-artifacts/x16_100T-alt-<commit>.cor and ~/x16-t100alt-reports.tgz
#   bash scripts/t100alt.sh tree | app | build | pack     one step; safe to run again
set -euo pipefail
ID=x16; REPO=x16-trx64u
W=$(cd "$(dirname "$0")/.." && pwd); T=${T:-$HOME/trx-$ID-t100alt}; TAG=v0.4.0; BR=$ID-0.4.0; OUT=${OUT:-$W/t100alt_out}
UP=${UP:-git@github.com:Jondalar/TRX64U-MultiCore.git}
NEW50=1
source "$W/scripts/both.sh"

tree() {
  T="$T" UP="$UP" bash "$W/tools/build_x16.sh" tree || stop "tools/build_x16.sh tree"
  python3 -I - "$T/cores/$ID/mono/build_mono.tcl" <<'PY' || stop "build_mono.tcl is not as expected"
import sys
p = sys.argv[1]; t = open(p).read()
for a, b in (("[impl_pass ExtraTimingOpt]", "[impl_pass Explore]"),
             ("write_checkpoint -force $bdir/routed.dcp\n", "write_checkpoint -force $bdir/routed.dcp\n"
              'puts "=== CDC REPORT BEGIN"\ncatch {report_cdc -details -severity Critical}\ncatch {report_cdc -details -severity Warning}\nputs "=== CDC REPORT END"\n')):
    if t.count(a) != 1: sys.exit("%d times: %s" % (t.count(a), a))
    t = t.replace(a, b)
open(p, "w").write(t)
PY
  g -C "$T" commit -qam "x16: test build, another placement for the XC7A100T"
  echo "tree: OK, placement Explore"
}
build() { lane "${ID}_100t"; }
pack() {
  on_tree; mkdir -p "$ART"; C=$(git rev-parse --short=8 HEAD)
  [ -s "$OUT/app/$ID.app" ] && [ "$(cat "$OUT/app.ok" 2>/dev/null)" = "$(git rev-parse HEAD)" ] || stop "no app of this tree: run app first"
  pack_one "${ID}_100t" xc7a100t "${ID}_100T-alt-$C.cor" "$C"
  local h s b; read -r h s b < "$OUT/${ID}_100t.path"
  tar czf "$HOME/x16-t100alt-reports.tgz" -C "$(dirname "$b")" --exclude='*.bit' . && ls -l "$HOME/x16-t100alt-reports.tgz"
  echo "pack: OK ($ID, XC7A100T test build)"
}
main "$@"
