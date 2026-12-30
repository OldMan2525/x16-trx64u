#!/usr/bin/env bash
# The Commander X16 core on MultiCore v0.4.0 / SDK 0.10.0 for both FPGAs, in a build tree of its own (~/trx-x16-040; no other core's tree is touched).
#   bash scripts/v0400.sh all      tree, app, build, pack (one Vivado run at a time: it refuses to start beside another)
#   bash scripts/v0400.sh tree     v0.4.0 + this repository's committed cores/x16, registered and checked; one commit (tools/build_x16.sh tree)
#   bash scripts/v0400.sh app      the core's app from the published SDK 0.10.0 (the same for both FPGAs)
#   bash scripts/v0400.sh build    two Vivado runs, the XC7A100T's bitstream and then the XC7A50T's (the 65C02 changed after v0.3.10.2: no older bitstream fits)
#   bash scripts/v0400.sh pack     ~/trx64-artifacts/x16-<commit>.cor and x16_100T-<commit>.cor
# Every step stops with "STOP:" and the reason. Safe to run again: a finished bitstream comes from the build cache. scripts/both.sh has the steps OldMan2525's cores share.
set -euo pipefail
ID=x16; REPO=x16-trx64u
W=$(cd "$(dirname "$0")/.." && pwd); T=${T:-$HOME/trx-$ID-040}; TAG=v0.4.0; BR=$ID-0.4.0
UP=${UP:-git@github.com:Jondalar/TRX64U-MultiCore.git}
NEW50=1
source "$W/scripts/both.sh"

tree() {
  T="$T" UP="$UP" bash "$W/tools/build_x16.sh" tree || stop "tools/build_x16.sh tree"
  [ "$(git -C "$T" merge-base HEAD "$TAG")" = "$(git -C "$T" rev-parse "$TAG^{commit}")" ] || stop "$BR is not based on $TAG"
}
main "$@"
