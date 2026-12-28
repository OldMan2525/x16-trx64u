#!/usr/bin/env bash
# Builds x16.cor for MultiCore host 0.3.10 with SDK 0.9.0 in a tree of its own (~/trx-x16-0310; no other core's tree is touched). No tmux needed.
#   bash tools/build_x16.sh          tree, build, pack (about 45 minutes; one Vivado run at a time, it refuses to start beside another)
#   bash tools/build_x16.sh tree     host tag v0.3.10 + this repository's cores/x16, registered, checked and committed there
#   bash tools/build_x16.sh build    the bitstream (build_core.sh), then the core's own app and the .cor (cores/x16/tools/build_ownapp.sh) -> ~/trx64-artifacts
# Only the committed state of this repository is built. Every step stops with "STOP:" and the reason. Safe to run again.
set -euo pipefail
W=$(cd "$(dirname "$0")/.." && pwd); T=${T:-$HOME/trx-x16-0310}; TAG=v0.3.10; BR=x16-0.3.10
UP=${UP:-https://github.com/Jondalar/TRX64U-MultiCore.git}
stop() { echo "STOP: $*" >&2; exit 1; }
g() { git -c user.name=OldMan2525 -c user.email=81668787+OldMan2525@users.noreply.github.com "$@"; }

tree() {
  [ -z "$(git -C "$W" status --short)" ] || stop "$W has uncommitted changes"
  [ -d "$T/.git" ] || git -c advice.detachedHead=false clone -q --branch "$TAG" "$UP" "$T" || stop "clone of $UP"
  cd "$T"
  # gen_mono.py reads the model of the host copy from the tag v0.3.7 (MultiCore 0.3.8 moved the cores out of its tree)
  git rev-parse -q --verify refs/tags/v0.3.7 >/dev/null || git fetch -q --depth 1 "$UP" refs/tags/v0.3.7:refs/tags/v0.3.7 || stop "tag v0.3.7"
  [ -z "$(git status --short)" ] || stop "$T has uncommitted changes (git -C $T status --short)"
  if git rev-parse -q --verify "refs/heads/$BR" >/dev/null; then git checkout -q "$BR"; else git checkout -q -b "$BR" "$TAG"; fi
  mkdir -p cores/x16
  git rm -rq --cached --ignore-unmatch cores/x16
  find cores/x16 -mindepth 1 -delete
  git -C "$W" archive HEAD cores/x16 | tar x -C "$T"
  python3 cores/x16/tools/register.py || stop "register.py"
  python3 cores/x16/tools/gen_mono.py --check || stop "the generated files are not gen_mono.py's"
  python3 tools/toml_a_list.py check x16 | tail -1
  git add -A
  [ -z "$(git status --short --ignored cores/x16 | grep '^!!' || true)" ] || stop ".gitignore hides a file of cores/x16"
  python3 tools/core_toml.py --check || stop "core_toml.py"
  bash ci/layers_check.sh || stop "layers_check.sh"
  git diff --cached --quiet || g commit -q -m "x16: Commander X16 on MultiCore 0.3.10 (x16-trx64u $(git -C "$W" rev-parse --short=8 HEAD))"
  echo "tree: OK $(git log --oneline -1)"
}
build() {
  [ "$(git -C "$T" branch --show-current 2>/dev/null)" = "$BR" ] || stop "$T is not on $BR: run 'tree' first"
  export PATH="$HOME/bin:$PATH"
  bash "$T/cores/x16/tools/build_ownapp.sh" x16 "$T"
}
case "${1:-all}" in all) tree; build;; tree|build) "$1";; *) sed -n '2,7p' "$0"; exit 2;; esac
