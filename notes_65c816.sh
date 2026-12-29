#!/usr/bin/env bash
# One-off: corrects the notes of v0.3.10.2 (the 65C02 still crashes in Second Reality) and tells #9 and #11. Safe to run again.
set -euo pipefail
export GH_PROMPT_DISABLED=1 GH_PAGER=cat
trap 'echo "STOP: line $LINENO failed: $BASH_COMMAND" >&2' ERR
R=OldMan2525/x16-trx64u; V=v0.3.10.2; D=$(mktemp -d); cd "$D"
echo "1/2 release notes"
gh release view $V -R $R --json body -q .body > old.md
python3 - <<'E'
s = open('old.md').read()
a = s.find('**Second Reality X16:**'); b = s.find('Not yet reported on hardware')
if a < 0 or b < a: raise SystemExit('the notes are not as expected')
s = s[:a] + '''**For Second Reality X16, set CPU to 65C816** (8 MHz, VERA pacing off), then choose *Restart Core*. Tested on a C64 Ultimate: the demo runs well with the 65C816. **With the 65C02 it still crashes**, sometimes with a red screen "HW FAULT B0" at the next start. If that happens, set CPU to 65C816 and choose *Restart Core*, or switch the C64U off and on. The 65C02 is being worked on.

Testers: please run the demo with the 65C816 and report anything that looks or sounds wrong in #9.

''' + s[b:]
open('new.md', 'w').write(s)
E
gh release edit $V -R $R --notes-file new.md
echo "2/2 comments"
cat > c9.md <<'EOF'
Update on v0.3.10.2: Second Reality runs well here with the **65C816**, but still crashes with the 65C02, so please only test it with the 65C816 for now (8 MHz, VERA pacing off, then Restart Core).

If a crash leaves you with a black screen or a red "HW FAULT B0" screen, set CPU to 65C816 and choose Restart Core, or switch the C64U off and on. I've found the cause of the red screen. I'm still working on the crash.
EOF
cat > c11.md <<'EOF'
Update on v0.3.10.2: the 65C02 still crashes in Second Reality, so please test only with the **65C816** for now (8 MHz, VERA pacing off, then Restart Core).
EOF
for n in 9 11; do
  if gh api --paginate "repos/$R/issues/$n/comments" -q '.[].body' | grep -q "^Update on $V"; then echo "    #$n: already told"
  else gh issue comment $n -R $R --body-file c$n.md; fi
done
echo DONE
