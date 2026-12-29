#!/usr/bin/env bash
# One-off: publishes v0.3.10 of the Commander X16 core from the first build (75befce3) and corrects the comments on #9, #10, #11. Safe to run again.
set -euo pipefail
export GH_PROMPT_DISABLED=1 GH_PAGER=cat GIT_PAGER=cat
stop() { trap - ERR; echo "STOP: $*" >&2; exit 1; }
trap 'echo "STOP: line $LINENO failed: $BASH_COMMAND" >&2' ERR
R=OldMan2525/x16-trx64u; T=$HOME/trx-x16-0310; REL=d65bc5430593bd7ab4912a109751120a5863b0ae
echo "1/5 looking for the first build"
[ -d "$T/.git" ] || stop "$T is not there"
sha=$(git -C "$T" log --all -1 --abbrev=8 --format=%h --grep='x16-trx64u 75befce3')
[ -n "$sha" ] || stop "no build of 75befce3 in $T: $(git -C "$T" log --all --oneline -5)"
cor=$HOME/trx64-artifacts/x16-$sha-ownapp.cor
[ -f "$cor" ] || stop "$cor is not there. Packages: $(ls -lt "$HOME"/trx64-artifacts/x16-* 2>/dev/null | head -8)"
info=$(python3 "$T/tools/cor_pack.py" check "$cor") || stop "$cor does not pass the check"
[[ $info == *"\"bit_commit\": \"$sha\""* ]] || stop "$cor is not the bitstream of $sha"
echo "    $cor ($(date -r "$cor" '+%d %b %H:%M'))"
echo "2/5 release files"
D=$HOME/x16-release-v0.3.10; mkdir -p "$D"; cd "$D"
cp "$cor" x16.cor; sha256sum x16.cor > SHA256SUMS; sum=$(cut -d' ' -f1 SHA256SUMS); echo "    $sum"
cat > notes.md <<'EOF'
Commander X16 core for the C64 Ultimate, built from TRX64U-MultiCore 0.3.10 with SDK 0.9.0. Tested on a C64U with host 0.3.9.

- **READY with the drive enabled** (#10): the core now starts to READY with the virtual 1541 on and no SD card mounted.
- **CPU speed** (#9, #11): 8 and 10 MHz are now kept in ordinary code. Before, 8 MHz was really about 7.5 MHz, and less in code that draws a lot. **VERA pacing** stays off by default, because it only slows programs down.
- **SD card** (#9): each sector is answered sooner (a wait of at most 5 ms before the app looks, was up to 20).
- *Reset* and *Restart Core* are the first two rows of the Home page. *Restart Core* also loads the ROM files again.

**Second Reality X16** played through on a C64 Ultimate. Still being worked on (#9):

- The spaceship scene may still stutter slightly.
- In the end credits the music slows down and sounds rough while pictures load.
- Loading the demo sometimes ends in a black screen. If a reset does not help, switch the C64U off completely and start again.

Testers: if you know the demo well, please report anything that looks or sounds wrong in #9, with the CPU speed and whether the SD card is an image or a folder.

Not yet reported on hardware for this version: mandelbr8 at 8 MHz, JiffyDOS, mouse, USB pads, saving to the SD card.

You still need the X16 system ROM as `rom.bin`. Instructions are in the README.

EOF
printf 'Build: public source 75befce3 (the tag adds only documentation), bitstream and app %s.\n`x16.cor` sha256 `%s`\n' "$sha" "$sum" >> notes.md
echo "3/5 main branch"
gh api -X PATCH "repos/$R/git/refs/heads/main" -f sha="$REL" -q '"    main is at " + .object.sha'
echo "4/5 release"
if gh release view v0.3.10 -R "$R" --json url -q '"    already there: " + .url' 2>/dev/null; then :
else gh release create v0.3.10 x16.cor SHA256SUMS -R "$R" --target "$REL" --latest --title "Commander X16 v0.3.10" --notes-file notes.md; fi
echo "5/5 comments on #9, #10, #11: the host requirement goes"
for id in 8169131416 8169131813 8169132396; do
  gh api "repos/$R/issues/comments/$id" -q .body > c.md
  sed -i 's/ (it needs host 0\.3\.10)//' c.md
  gh api -X PATCH "repos/$R/issues/comments/$id" -F body=@c.md -q '"    " + .html_url'
done
echo "DONE"
