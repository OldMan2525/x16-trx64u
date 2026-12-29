#!/usr/bin/env bash
# One-off: publishes v0.3.10.1 of the Commander X16 core from the second build (ce1dcb09, x16-2046fc0b) and tells #9 and #11. Safe to run again.
REL=c8b7e88ce2b68ed15e882f69d5f61895b0b034e1
set -euo pipefail
export GH_PROMPT_DISABLED=1 GH_PAGER=cat GIT_PAGER=cat
stop() { trap - ERR; echo "STOP: $*" >&2; exit 1; }
trap 'echo "STOP: line $LINENO failed: $BASH_COMMAND" >&2' ERR
R=OldMan2525/x16-trx64u; T=$HOME/trx-x16-0310; V=v0.3.10.1; sha=2046fc0b
echo "1/5 the build"
cor=$HOME/trx64-artifacts/x16-$sha-ownapp.cor
[ -f "$cor" ] || stop "$cor is not there. Packages: $(ls -lt "$HOME"/trx64-artifacts/x16-* 2>/dev/null | head -8)"
[[ $(git -C "$T" log -1 --format=%s "$sha") == *"x16-trx64u ce1dcb09"* ]] || stop "$sha is not the build of ce1dcb09"
info=$(python3 "$T/tools/cor_pack.py" check "$cor") || stop "$cor does not pass the check"
[[ $info == *"\"bit_commit\": \"$sha\""* ]] || stop "$cor is not the bitstream of $sha"
echo "    $cor ($(date -r "$cor" '+%d %b %H:%M'))"
echo "2/5 release files"
D=$HOME/x16-release-$V; mkdir -p "$D"; cd "$D"
cp "$cor" x16.cor; sha256sum x16.cor > SHA256SUMS; sum=$(cut -d' ' -f1 SHA256SUMS); echo "    $sum"
cat > notes.md <<'EOF'
Commander X16 core for the C64 Ultimate, built from TRX64U-MultiCore 0.3.10 with SDK 0.9.0. Tested on a C64U with host 0.3.9.

**For Second Reality X16, set CPU to 65C816** (8 MHz, VERA pacing off), then choose *Restart Core*. With the 65C02 the demo often ends in a black screen while it loads, or stops early in the intro. A fix for the 65C02 is being tested and will come in a later release.

New since v0.3.10:

- **SD card** (#9): the X16 keeps running while it waits for the SD card, as with a real card. Before, it stood still for every sector, which slowed the music down while files loaded. Sectors are also answered faster, one right after the other.

With the 65C816, Second Reality loaded and ran to the end without the stutter and the slow credits music of v0.3.10.

Testers: please run the demo with the 65C816 and report anything that still looks or sounds wrong in #9.

Not yet reported on hardware for this version: mandelbr8 at 8 MHz, JiffyDOS, mouse, USB pads, saving to the SD card.

The core still calls itself 0.3.10 inside; the checksum below tells the two apart. You still need the X16 system ROM as `rom.bin`. Instructions are in the README.

EOF
printf 'Build: public source ce1dcb09 (the tag adds only documentation), bitstream and app %s (WNS +0.187 ns).\n`x16.cor` sha256 `%s`\n' "$sha" "$sum" >> notes.md
echo "3/5 main branch"
gh api -X PATCH "repos/$R/git/refs/heads/main" -f sha="$REL" -q '"    main is at " + .object.sha'
echo "4/5 release"
if gh release view $V -R "$R" --json url -q '"    already there: " + .url' 2>/dev/null; then :
else gh release create $V x16.cor SHA256SUMS -R "$R" --target "$REL" --latest --title "Commander X16 $V" --notes-file notes.md; fi
echo "5/5 comments on #9 and #11"
cat > c9.md <<'EOF'
v0.3.10.1 is out: https://github.com/OldMan2525/x16-trx64u/releases/tag/v0.3.10.1

**Please run Second Reality with CPU set to 65C816** (8 MHz, VERA pacing off), then choose Restart Core. With the 65C02 it often fails to load or stops in the intro. I'm testing a fix for that.

The X16 now keeps running while it waits for the SD card. With the 65C816 the demo ran to the end here, without the stutter and without the music slowing down in the end credits. Please tell me what still looks or sounds wrong to you.
EOF
cat > c11.md <<'EOF'
v0.3.10.1 is out: https://github.com/OldMan2525/x16-trx64u/releases/tag/v0.3.10.1

Please use this one for Second Reality, with CPU set to 65C816, 8 MHz and VERA pacing off. Does the timing look right to you now?
EOF
for n in 9 11; do
  if gh api --paginate "repos/$R/issues/$n/comments" -q '.[].body' | grep -q "releases/tag/$V"; then echo "    #$n: already told"
  else gh issue comment $n -R "$R" --body-file c$n.md; fi
done
echo "DONE"
