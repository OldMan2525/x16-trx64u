#!/usr/bin/env python3
"""gen.py [--check]: app/lib/x16_jiffy_code.h from x16_jiffy.s (ca65 and ld65 of cc65). The code is linked twice at different addresses and with different KERNAL addresses: what differs is a
place the app has to fill in; everything else must not differ (position independent)."""
import os, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "lib", "x16_jiffy_code.h")
SYM = ["datahi", "clkhi", "serial_delay", "udst", "dladlh", "csberr", "bsour", "r2d2", "count", "debpia"]
ENT = ["jd_new", "jd_bit", "jd_tk", "jd_tx", "jd_rx", "jd_end"]


def link(tmp, base, syms):
    cfg = os.path.join(tmp, "l.cfg")
    open(cfg, "w").write("MEMORY { M: start = $%04X, size = $0400; }\nSEGMENTS { CODE: load = M, type = ro; }\nSYMBOLS { %s }\n" % (base, " ".join("%s: type = export, value = $%04X;" % s for s in syms.items())))
    subprocess.check_call(["ld65", "-C", cfg, "-o", os.path.join(tmp, "o.bin"), "-Ln", os.path.join(tmp, "o.lbl"), os.path.join(tmp, "o.o")])
    lab = {l.split()[2][1:]: int(l.split()[1], 16) - base for l in open(os.path.join(tmp, "o.lbl")) if l.split()[2][1:] in ENT}
    return open(os.path.join(tmp, "o.bin"), "rb").read(), lab


def main():
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.check_call(["ca65", "-o", os.path.join(tmp, "o.o"), os.path.join(HERE, "x16_jiffy.s")])
        a, lab = link(tmp, 0xD000, {s: 0x1111 + 0x0101 * i for i, s in enumerate(SYM)})
        b, _ = link(tmp, 0xE321, {s: 0x5252 + 0x0101 * i for i, s in enumerate(SYM)})
    assert len(a) == len(b) == lab["jd_end"]
    fix, i = [], 0
    while i < len(a):
        if a[i] == b[i]:
            i += 1
            continue
        v, w = a[i] | a[i + 1] << 8, b[i] | b[i + 1] << 8
        k = (v - 0x1111) // 0x0101
        if 0 <= k < len(SYM) and v == 0x1111 + 0x0101 * k and w == 0x5252 + 0x0101 * k:
            fix.append((i, k))
        else:                                    # a reference into the code itself: the same distance from both bases
            assert v - 0xD000 == w - 0xE321 and 0 <= v - 0xD000 < len(a), "byte %d is not position independent" % i
            fix.append((i, len(SYM)))
        i += 2
    t = "// Made by app/jiffy/gen.py from app/jiffy/x16_jiffy.s: do not edit.\n#ifndef X16_JIFFY_CODE_H\n#define X16_JIFFY_CODE_H\n#include <stdint.h>\n"
    t += "enum { " + ", ".join("JS_%s" % s.upper() for s in SYM) + ", JS_SELF, JS_N = JS_SELF };\n"
    t += "enum { " + ", ".join("%s = %d" % (e.upper(), lab[e]) for e in ENT) + " };\n"
    t += "static const uint8_t jd_code[JD_END] = {\n" + "".join("    " + ", ".join("0x%02X" % (0 if any(j in (f, f + 1) and k < len(SYM) for f, k in fix) else (((a[j] | a[j + 1] << 8) - 0xD000) & 255 if (j, len(SYM)) in fix else ((a[j - 1] | a[j] << 8) - 0xD000) >> 8 if (j - 1, len(SYM)) in fix else a[j])) for j in range(r, min(r + 16, len(a)))) + ",\n" for r in range(0, len(a), 16)) + "};\n"
    t += "static const struct { uint8_t at, sym; } jd_fix[] = { " + ", ".join("{ %d, %d }" % f for f in fix) + " };\n#endif\n"
    if "--check" in sys.argv:
        ok = open(OUT).read() == t
        print("x16_jiffy_code.h: " + ("fresh" if ok else "STALE, run app/jiffy/gen.py"))
        return 0 if ok else 1
    open(OUT, "w").write(t)
    print("x16_jiffy_code.h: %d bytes, %d places to fill in" % (len(a), len(fix)))
    return 0


sys.exit(main())
