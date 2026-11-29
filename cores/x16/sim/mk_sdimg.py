#!/usr/bin/env python3
"""mk_sdimg.py <out.img> [MB]: a small FAT32 SD image for the boot bench: MBR, one partition (type 0x0C, start LBA 2048), AUTOBOOT.X16 = tokenised BASIC
`10 PRINT "SD OK"` (PRG, load address $0801). Needs mkfs.fat (dosfstools) and mcopy (mtools). Nothing from the X16 ROM; no loop device."""
import os, struct, subprocess, sys, tempfile
out = sys.argv[1]; mb = int(sys.argv[2]) if len(sys.argv) > 2 else 64
total = mb * 2048; start = 2048; size = total - start
with open(out, "wb") as f: f.truncate(total * 512)
mbr = bytearray(512)
mbr[446:462] = struct.pack("<B3sB3sII", 0x00, b"\x00\x00\x00", 0x0C, b"\xFE\xFF\xFF", start, size)
mbr[510:512] = b"\x55\xAA"
with open(out, "r+b") as f: f.write(mbr)
subprocess.check_call(["mkfs.fat", "-F", "32", "-n", "X16SD", "--offset", str(start), out, str(size // 2)], stdout=subprocess.DEVNULL)
text = b"SD OK"
body = b"\x99\x20\x22" + text + b"\x22\x00"
line = struct.pack("<HH", 0x0801 + 4 + len(body), 10) + body        # next-line link, line number, PRINT, space, "SD OK", end of line
prg = struct.pack("<H", 0x0801) + line + b"\x00\x00"
with tempfile.NamedTemporaryFile(suffix=".prg", delete=False) as t: t.write(prg); p = t.name
subprocess.check_call(["mcopy", "-i", out + "@@" + str(start * 512), p, "::AUTOBOOT.X16"])
os.unlink(p)
print("wrote", out, mb, "MB, AUTOBOOT.X16", len(prg), "bytes")
