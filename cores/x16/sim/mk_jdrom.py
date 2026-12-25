#!/usr/bin/env python3
"""mk_jdrom.py <rom.bin> [--plain]: rom/rom_iec.hex for tb_x16_jiffy from the real ROM (LOCAL only, never committed): the KERNAL bank with the core's JiffyDOS patch (made by the app's own code,
app/lib/x16_jiffy.cc, through a small host program; --plain: without it) and a start stub in place of the reset routine: LISTEN 9, SECOND $F0, eleven bytes, UNLISTEN, TALK 9, TKSA $60, bytes until the
status is not 0, UNTALK. Every byte received goes to VIA2 ORB ($9F10), the status to $9F1A (VIA2 SR), $9F1B marks the end. All through the KERNAL's serial routines, whose places are fixed relative to
serial_init (kernal/cbm/serial.s is the same from R43 on)."""
import os, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__))
plain = "--plain" in sys.argv
src = [a for a in sys.argv[1:] if a[0] != "-"][0]
rom = bytearray(open(src, "rb").read())
if not plain:
    with tempfile.TemporaryDirectory() as t:
        open(t + "/p.cc", "w").write('#include "x16_jiffy.h"\n#include <stdio.h>\n#include <string.h>\nint main() { static unsigned char r[16384]; static X16JiffyPatch p; if (fread(r, 1, 16384, stdin) != 16384 || !x16_jiffy_find(r, &p)) return 1; '
                                     'for (int i = 0; i < X16_JD_PIECES; i++) { if (memcmp(r + p.p[i].at, p.p[i].old_, p.p[i].len)) return 2; memcpy(r + p.p[i].at, p.p[i].new_, p.p[i].len); } return fwrite(r, 1, 16384, stdout) != 16384; }\n')
        lib = os.path.join(here, "../app/lib")
        subprocess.check_call(["g++", "-I" + lib, "-o", t + "/p", t + "/p.cc", os.path.join(lib, "x16_jiffy.cc")])
        rom[:16384] = subprocess.run([t + "/p"], input=bytes(rom[:16384]), stdout=subprocess.PIPE, check=True).stdout
rom += bytes(524288 - len(rom))
sig = bytes.fromhex("AD009F29C78D009FAD029F293F09388D029FA9408D0B9F60")
i = rom[:16384].find(sig); assert i > 0
S = 0xC000 + i
talk, listn, secnd, tksa, ciout, untlk, unlsn, acptr = (S + o for o in (0x18, 0x1C, 0xD8, 0xE7, 0xFE, 0x113, 0x123, 0x13E))
a = acptr - 0xC000
assert rom[a:a + 4] == bytes.fromhex("78A9008D") and rom[a + 6] == 0x8D
st = rom[a + 7] | rom[a + 8] << 8
w = lambda v: bytes([v & 255, v >> 8])
data = bytes([0x54, 0x2C, 0x00, 0xFF, 0x55, 0xAA, 0x0F, 0xF0, 0x81, 0x7E, 0x0D])
c = bytes([0x78, 0xD8, 0xA2, 0xFF, 0x9A, 0x20]) + w(S) + b"\x9C" + w(st)
c += b"\xA9\x09\x20" + w(listn) + b"\xA9\xF0\x20" + w(secnd)
c += b"\xA2\x00"
loop = 0xC010 + len(c)
tab = loop + 9 + 2 + 200                                    # the bytes follow far behind the code
c += b"\xBD" + w(tab) + b"\x20" + w(ciout) + b"\xE8\xE0" + bytes([len(data)]) + b"\xD0" + bytes([256 - 11 + 0])
assert 0xC010 + len(c) - loop == 11
c += b"\x20" + w(unlsn) + b"\xA9\x09\x20" + w(talk) + b"\xA9\x60\x20" + w(tksa)
g = len(c)
c += b"\x20" + w(acptr) + b"\x8D\x10\x9F\xAD" + w(st) + b"\xF0"
c += bytes([256 - (len(c) + 1 - g)])
c += b"\x8D\x1A\x9F\x20" + w(untlk) + b"\x8D\x1B\x9F"
end = 0xC010 + len(c)
c += b"\x4C" + w(end)
rom[0x10:0x10 + len(c)] = c
rom[tab - 0xC000:tab - 0xC000 + len(data)] = data
os.makedirs(os.path.join(here, "rom"), exist_ok=True)
with open(os.path.join(here, "rom/rom_iec.hex"), "w") as f:
    for j in range(0, len(rom), 16):
        f.write(rom[j:j + 16][::-1].hex() + "\n")
