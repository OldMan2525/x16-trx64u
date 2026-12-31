#!/usr/bin/env bash
# The Commander X16 core v0.4.0.1: v0.4.0's two released bitstreams with a new app (the SD card's read-ahead). No Vivado run, a few minutes.
#   bash scripts/v04001.sh all      tree, app, build, pack -> ~/trx64-artifacts/x16-<commit>.cor and x16_100T-<commit>.cor
#   bash scripts/v04001.sh tree     v0.4.0 of the host + this repository's committed cores/x16 in ~/trx-x16-04001
#   bash scripts/v04001.sh app      the core's app from the published SDK 0.10.0 (the same for both FPGAs)
#   bash scripts/v04001.sh build    takes both bitstreams out of the released files of v0.4.0; stops when the gateware is not the one they were built from
#   bash scripts/v04001.sh pack     the two .cor files
# Every step stops with "STOP:" and the reason. Safe to run again. scripts/both.sh has the steps OldMan2525's cores share.
set -euo pipefail
ID=x16; REPO=x16-trx64u
W=$(cd "$(dirname "$0")/.." && pwd); T=${T:-$HOME/trx-$ID-04001}; TAG=v0.4.0; BR=$ID-0.4.0; OUT=${OUT:-$W/v04001_out}
UP=${UP:-git@github.com:Jondalar/TRX64U-MultiCore.git}
NEW50=0; REL50=v0.4.0; COM50=8a1679a9
COR50=00a46d75839bd6d1fcf76ed1b5038c2e091084c3cfa074330ffd3ee728f8b90a
COR100=992152c849c65154ac2879b2d42d8e9cfeb25e37197249253513f38a3a16e2da
GW50=81c26dfaa9d8bcc3
source "$W/scripts/both.sh"

tree() {
  T="$T" UP="$UP" bash "$W/tools/build_x16.sh" tree || stop "tools/build_x16.sh tree"
  [ "$(git -C "$T" merge-base HEAD "$TAG")" = "$(git -C "$T" rev-parse "$TAG^{commit}")" ] || stop "$BR is not based on $TAG"
}
# one released .cor: $OUT/<lane>.path = its bitstream (record 5 is the .bit file as it is)
bit_of() {   # <lane> <file in the release> <sha256> <idcode>
  local c="$OUT/$2-$REL50" b="$OUT/$1.bit"
  [ -s "$c" ] || curl -fsSL -o "$c" "https://github.com/OldMan2525/$REPO/releases/download/$REL50/$2" || stop "download of $2 $REL50"
  echo "$3  $c" | sha256sum -c --quiet || stop "$c is not the released file (delete it)"
  python3 -I - "$T/tools" "$c" "$b" "$ID" "$4" <<'PY' || stop "no bitstream in $2"
import hashlib, sys
sys.path.insert(0, sys.argv[1]); import cor_pack
m, recs = cor_pack.parse(open(sys.argv[2], "rb").read())[:2]
bit = bytes(recs[5]); assert m["id"] == sys.argv[4] and hashlib.sha256(bit).hexdigest() == m["bit_sha256"] and m["idcode"] == sys.argv[5]
open(sys.argv[3], "wb").write(bit); print(m["fpga"] if "fpga" in m else m["idcode"], "the released bitstream of", m["version"], m["bit_sha256"][:16])
PY
  echo "$(git rev-parse HEAD) $(sha256sum < "$b" | cut -d' ' -f1) $b" > "$OUT/$1.path"
}
build() {
  on_tree; [ "$(gateware_id)" = "$GW50" ] || stop "the gateware is not the one of release $REL50 ($(gateware_id), not $GW50): this needs Vivado (scripts/v0400.sh)"
  bit_of "$ID" "$ID.cor" "$COR50" 0362c093
  bit_of "${ID}_100t" "${ID}_100T.cor" "$COR100" 03631093
  echo "build: OK (no Vivado)"
}
pack() {
  on_tree; mkdir -p "$ART"; C=$(git rev-parse --short=8 HEAD)
  [ -s "$OUT/app/$ID.app" ] && [ "$(cat "$OUT/app.ok" 2>/dev/null)" = "$(git rev-parse HEAD)" ] || stop "no app of this tree: run app first"
  pack_one "${ID}_100t" xc7a100t "${ID}_100T-$C.cor" "$COM50"
  pack_one "$ID" xc7a50t "$ID-$C.cor" "$COM50"
  echo "pack: OK ($ID, both FPGAs)"
}
main "$@"
