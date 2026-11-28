#!/usr/bin/env python3
# mkrom.py [rom.bin]  -> rom/rom.hex (one 16-byte DDR2 line per row, byte 0 = least significant). Without an argument a tiny
# self-made smoke-test ROM is written (VIA/VERA writes + a DATA0 stream); with the real x16 rom.bin (512 KB, LOCAL use only) the real one.
import sys, os
d = os.path.join(os.path.dirname(os.path.abspath(__file__)), "rom"); os.makedirs(d, exist_ok=True)
if len(sys.argv) > 1: rom = bytearray(open(sys.argv[1], "rb").read()); rom += bytes(524288 - len(rom))
else:
    rom = bytearray(524288)
    code = bytes([0x78, 0xA2, 0xFF, 0x9A,              # SEI LDX #$FF TXS
                  0xA9, 0xFF, 0x8D, 0x03, 0x9F,        # LDA #$FF STA $9F03 (VIA1 DDRA)
                  0xA9, 0x10, 0x8D, 0x22, 0x9F,        # VERA ADDR_H incr 1
                  0x9C, 0x20, 0x9F, 0x9C, 0x21, 0x9F,  # ADDR_L/M = 0
                  0xA2, 0x00, 0xA0, 0x20,              # LDX #0 LDY #$20  (8192 bytes)
                  0xA9, 0x20, 0x8D, 0x23, 0x9F,        # loop: LDA #$20 STA $9F23
                  0xE8, 0xD0, 0xF8, 0x88, 0xD0, 0xF5,  # INX BNE loop; DEY BNE loop
                  0x20, 0x80, 0xC0,                    # JSR $C080
                  0x8D, 0x00, 0x02, 0x4C, 0x1E, 0xC0]) # STA $0200  JMP self(*) fixed below
    rom[0:len(code)] = code
    # sub at $C080: LDA $9F23 ; RTS   (bank 0 offset 0x20)
    rom[0x80:0x84] = bytes([0xAD, 0x23, 0x9F, 0x60])
    # fix the final JMP to point at itself
    j = len(code) - 3; rom[j:j + 3] = bytes([0x4C, j & 0xFF, 0xC0 + (j >> 8)])
    rom[0x3FFC:0x3FFE] = bytes([0x00, 0xC0])           # reset vector $C000
with open(os.path.join(d, "rom.hex"), "w") as f:
    for i in range(0, len(rom), 16): f.write(rom[i:i + 16][::-1].hex() + "\n")
print("rom.hex written", len(rom))
