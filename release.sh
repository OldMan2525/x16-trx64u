#!/usr/bin/env bash
# One-off: publishes v0.3.10.2 of the Commander X16 core from the third build (ee14f28e, x16-7e9b0fc5) and tells #9 and #11. Safe to run again.
REL=8034763bc359785eda517836544b6dae3158f968
set -euo pipefail
export GH_PROMPT_DISABLED=1 GH_PAGER=cat GIT_PAGER=cat
stop() { trap - ERR; echo "STOP: $*" >&2; exit 1; }
trap 'echo "STOP: line $LINENO failed: $BASH_COMMAND" >&2' ERR
R=OldMan2525/x16-trx64u; T=$HOME/trx-x16-0310; V=v0.3.10.2; sha=7e9b0fc5
echo "1/5 the build"
cor=$HOME/trx64-artifacts/x16-$sha-ownapp.cor
[ -f "$cor" ] || stop "$cor is not there. Packages: $(ls -lt "$HOME"/trx64-artifacts/x16-* 2>/dev/null | head -8)"
[[ $(git -C "$T" log -1 --format=%s "$sha") == *"x16-trx64u ee14f28e"* ]] || stop "$sha is not the build of ee14f28e"
info=$(python3 "$T/tools/cor_pack.py" check "$cor") || stop "$cor does not pass the check"
[[ $info == *"\"bit_commit\": \"$sha\""* ]] || stop "$cor is not the bitstream of $sha"
echo "    $cor ($(date -r "$cor" '+%d %b %H:%M'))"
echo "2/5 release files"
D=$HOME/x16-release-$V; mkdir -p "$D"; cd "$D"
cp "$cor" x16.cor; sha256sum x16.cor > SHA256SUMS; sum=$(cut -d' ' -f1 SHA256SUMS); echo "    $sum"
[ "$sum" = 5fbbbed0433e7d6d91858bc8308a7d7e982b5f2d52fe3d6e9f55374a0ac882c6 ] || stop "$cor is not the file the build printed"
cat > notes.md <<'EOF'
Commander X16 core for the C64 Ultimate, built from TRX64U-MultiCore 0.3.10 with SDK 0.9.0.

**Turn the volume down to 100% before you start this version.** The sound is now twice as loud: 100% is what 200% was before.

New since v0.3.10.1:

- **65C02** (#9): five differences from the chip in a real X16 are fixed. `WAI` now waits for an interrupt, interrupts clear decimal mode and can no longer be mistaken for a `BRK`, indexed instructions no longer touch device registers twice or by mistake, and only a real interrupt switches the ROM to bank 0.
- **Volume**: twice as loud (+6 dB), without added distortion at 100%.

**Second Reality X16:** v0.3.10 and v0.3.10.1 often failed to load it with the 65C02. The changes above are meant to fix that, but this is **not yet confirmed on hardware**. If it still fails, set CPU to 65C816, which ran the demo to the end in v0.3.10.1, and choose *Restart Core*.

Testers: please run the demo with the 65C02 and with the 65C816 (8 MHz, VERA pacing off), and report in #9 what happens with each.

Not yet reported on hardware for this version: mandelbr8 at 8 MHz, JiffyDOS, mouse, USB pads, saving to the SD card.

The core still calls itself 0.3.10 inside; the checksum below tells the versions apart. You still need the X16 system ROM as `rom.bin`. Instructions are in the README.

EOF
printf 'Build: public source ee14f28e (the tag adds only documentation), bitstream and app %s (WNS +0.184 ns).\n`x16.cor` sha256 `%s`\n' "$sha" "$sum" >> notes.md
echo "3/5 main branch"
gh api -X PATCH "repos/$R/git/refs/heads/main" -f sha="$REL" -q '"    main is at " + .object.sha'
echo "4/5 release"
if gh release view $V -R "$R" --json url -q '"    already there: " + .url' 2>/dev/null; then :
else gh release create $V x16.cor SHA256SUMS -R "$R" --target "$REL" --latest --title "Commander X16 $V" --notes-file notes.md; fi
echo "5/5 comments on #9 and #11"
cat > c9.md <<'EOF'
v0.3.10.2 is out: https://github.com/OldMan2525/x16-trx64u/releases/tag/v0.3.10.2

It has fixes for the 65C02 that are meant to stop Second Reality from failing to load. That is not confirmed on hardware yet, so please try the demo with the 65C02 and with the 65C816 (8 MHz, VERA pacing off, Restart Core after changing the CPU) and tell me what happens with each.

Turn the volume down to 100% first: the sound is now twice as loud.
EOF
cat > c11.md <<'EOF'
v0.3.10.2 is out: https://github.com/OldMan2525/x16-trx64u/releases/tag/v0.3.10.2

@0x444454 If you haven't started testing yet, please use this one instead of v0.3.10.1. The 65C816 at 8 MHz with VERA pacing off is still the safe choice for Second Reality. This version also has fixes meant to make the 65C02 work, so I'd like to know how both behave.

Turn the volume down to 100% first: the sound is now twice as loud.
EOF
for n in 9 11; do
  if gh api --paginate "repos/$R/issues/$n/comments" -q '.[].body' | grep -q "releases/tag/$V"; then echo "    #$n: already told"
  else gh issue comment $n -R "$R" --body-file c$n.md; fi
done
echo "DONE"
