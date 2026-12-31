#!/usr/bin/env bash
# TEST BUILD, not for release: the XC7A100T file of the X16 core with the keyboard fix (a forced SHIFT ends when the next key goes down, rtl/trx/x16_keys.v).
#   bash scripts/t100keys.sh all    tree, app, one Vivado run (about 40 minutes), pack -> ~/trx64-artifacts/x16_100T-keys-<commit>.cor
#   bash scripts/t100keys.sh tree | app | build | pack     one step; safe to run again
set -euo pipefail
ID=x16; REPO=x16-trx64u
W=$(cd "$(dirname "$0")/.." && pwd); T=${T:-$HOME/trx-$ID-t100keys}; TAG=v0.4.0; BR=$ID-0.4.0; OUT=${OUT:-$W/t100keys_out}
UP=${UP:-git@github.com:Jondalar/TRX64U-MultiCore.git}
NEW50=1
source "$W/scripts/both.sh"

tree() {
  T="$T" UP="$UP" bash "$W/tools/build_x16.sh" tree || stop "tools/build_x16.sh tree"
  [ "$(git -C "$T" merge-base HEAD "$TAG")" = "$(git -C "$T" rev-parse "$TAG^{commit}")" ] || stop "$BR is not based on $TAG"
}
build() { lane "${ID}_100t"; }
pack() {
  on_tree; mkdir -p "$ART"; C=$(git rev-parse --short=8 HEAD)
  [ -s "$OUT/app/$ID.app" ] && [ "$(cat "$OUT/app.ok" 2>/dev/null)" = "$(git rev-parse HEAD)" ] || stop "no app of this tree: run app first"
  pack_one "${ID}_100t" xc7a100t "${ID}_100T-keys-$C.cor" "$C"
  echo "pack: OK ($ID, XC7A100T test build)"
}
main "$@"
