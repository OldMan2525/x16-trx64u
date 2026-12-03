#!/usr/bin/env python3
# mk_kmouse_rom.py rom.bin  -> rom/rom_kmouse.hex : the REAL KERNAL (LOCAL rom.bin, never committed) with its cold start ($C010) replaced by a stub that runs the
# KERNAL's own mouse path: ps2data_init, mouse_config (A=1: what MOUSE 1 does), then forever ps2data_fetch + mouse_scan + mouse_get (what the 60 Hz IRQ does) and
# reports the pointer (VIA2 ORA $9F11; marker $EE, buttons, x lo/hi, y lo/hi, then $EF).
# Addresses (KERNAL prerelease 50 bank 0, found by byte pattern; the script checks them): ps2data_init $D045, ps2data_fetch $D116, mouse_scan $D71F,
# jump table mouse_config $FF68, mouse_get $FF6B.
import sys, os
rom = bytearray(open(sys.argv[1], "rb").read())
assert len(rom) in (262144, 524288)
b0 = rom[:0x4000]
def at(a, pat): assert bytes(b0[a - 0xC000:a - 0xC000 + len(pat)]) == bytes(pat), "ROM does not match at %04X" % a
at(0xD045, [0x08, 0x78, 0x8D, 0x51, 0x02])            # ps2data_init: KVARS_START
at(0xD71F, [0x08, 0x78, 0x8D, 0x51, 0x02])            # mouse_scan wrapper
at(0xD116 , [0x08, 0x78])                              # ps2data_fetch
at(0xFF68, [0x4C]); at(0xFF6B, [0x4C])
code = bytearray(); lab = {}
def emit(*b): code.extend(b)
def here(): return 0xC010 + len(code)
def jsr(a): emit(0x20, a & 255, a >> 8)
OUT = 0x9F11                                          # VIA2 ORA ($9F10 + 1): not used by this stub
def out_a(): emit(0x8D, OUT & 255, OUT >> 8)
emit(0x78, 0xD8, 0xA2, 0xFF, 0x9A)                    # sei cld ldx #$ff txs
emit(0x64, 0x00, 0x64, 0x01)                          # stz $00 (ram bank), stz $01 (rom bank)
emit(0xA2, 0x02, 0xA9, 0x00, 0x95, 0x00, 0xE8, 0xD0, 0xFB)   # clear zp 2..ff (sta $00,x ; inx ; bne)
emit(0x64, 0x02, 0xA9, 0xA8, 0x85, 0x03, 0xA0, 0x00, 0xA9, 0x00)   # ptr $A800, y 0, a 0
l = here(); emit(0x91, 0x02, 0xC8, 0xD0, 0xFB, 0xE6, 0x03, 0xA6, 0x03, 0xE0, 0xB0, 0xD0, 0xF3)  # sta (2),y; iny; bne; inc 3; ldx 3; cpx #$B0; bne
# clear $0200-$03FF (KERNAL low vars) the same way
emit(0x64, 0x02, 0xA9, 0x02, 0x85, 0x03, 0xA0, 0x00, 0xA9, 0x00)
emit(0x91, 0x02, 0xC8, 0xD0, 0xFB, 0xE6, 0x03, 0xA6, 0x03, 0xE0, 0x04, 0xD0, 0xF3)
jsr(0xD045)                                           # ps2data_init
emit(0xA9, 0x01, 0xA2, 0x50, 0xA0, 0x3C); jsr(0xFF68) # mouse_config(A=1, X=80, Y=60)
loop = here()
jsr(0xD116); jsr(0xD71F)                              # ps2data_fetch, mouse_scan
emit(0xA2, 0x10); jsr(0xFF6B)                         # mouse_get: X = zp offset 0x10 -> A buttons, $10/$11 x, $12/$13 y
emit(0x48, 0xA9, 0xEE); out_a(); emit(0x68); out_a()
for z in (0x10, 0x11, 0x12, 0x13): emit(0xA5, z); out_a()
emit(0xA9, 0xEF); out_a()
# delay ~ 1 ms (8 MHz): y*x loop
emit(0xA0, 0x08, 0xA2, 0x00, 0xCA, 0xD0, 0xFD, 0x88, 0xD0, 0xF8)
rel = (loop - (here() + 2)) & 255
emit(0x80, rel) if (here() + 2 - loop) < 126 else emit(0x4C, loop & 255, loop >> 8)
assert len(code) < 0xA0, len(code)
rom[0x10:0x10 + len(code)] = code
rom += bytes(524288 - len(rom))
d = os.path.join(os.path.dirname(os.path.abspath(__file__)), "rom"); os.makedirs(d, exist_ok=True)
with open(os.path.join(d, "rom_kmouse.hex"), "w") as f:
    for i in range(0, len(rom), 16): f.write(rom[i:i + 16][::-1].hex() + "\n")
print("rom_kmouse.hex written, stub", len(code), "bytes")
