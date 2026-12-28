#!/usr/bin/env python3
"""Registers the Commander X16 core in a TRX64U-MultiCore 0.3.10 checkout (0.3.8 and later: the cores have left that tree, so little is needed outside cores/x16).

  python3 cores/x16/tools/register.py [--root <checkout>]

 (a) host/layers.txt: every tracked file of cores/ is in exactly one section (ci/layers_check.sh); a large core is in ignore:.
 (b) host/app/lib/romreq_table.inc: the core's ROM rows, which the unit x16_romreq of cores/x16/app/tests compares with the descriptor. The host that is installed has a table of its own.
Each edit is matched exactly once; one whose text is already there is skipped, so a second run changes nothing. A text found zero or several times stops the run and nothing is written."""
import argparse, os, sys

ROMREQ = '''    { "Commander X16", "x16", "ROM", "rom.bin", { 262144, 524288, 0 }, 1, 0 },
    { "Commander X16", "x16", "1541 drive", "1541.rom|1541.bin|1541-ii.bin|1541-ii.rom|1541ii.rom|1541c.rom|dos1541.rom|dos1541-325302-01+901229-05.bin|dos1541ii-251968-03.bin", { 16384, 32768, 0 }, 2, 0 },
'''
EDITS = [      # file, anchor, the new text
    ("host/layers.txt", "\ncores/diag\n", "\ncores/diag\ncores/x16\n"),
    ("host/app/lib/romreq_table.inc", '    { "TRX64U", "c64", "BASIC",', ROMREQ + '    { "TRX64U", "c64", "BASIC",'),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")))
    a = ap.parse_args()
    if os.path.isdir(os.path.join(a.root, "cores/snes")):
        sys.exit("register: this tree has cores/snes: it is a MultiCore before 0.3.8 (use the core's tag v0.3.7)")
    out = {}
    for f, old, new in EDITS:
        t = open(os.path.join(a.root, f), encoding="utf-8").read()
        if new in t:
            print("register: %s: already there" % f)
        elif t.count(old) == 1:
            out[f] = t.replace(old, new)
        else:
            sys.exit("register: %s: the anchor occurs %d times: %s" % (f, t.count(old), old.strip()[:60]))
    for f, t in out.items():
        with open(os.path.join(a.root, f), "w", encoding="utf-8") as h:
            h.write(t)
        print("register: %s: edited" % f)


if __name__ == "__main__":
    main()
