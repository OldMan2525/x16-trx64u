#!/usr/bin/env python3
# mk_iecrom.py [--fast] [rom.bin]: rom/rom_iec.hex from the real ROM (LOCAL only, never committed) for tb_x16_iecdrv. The KERNAL boots as it does on the board
# (ioinit -> serial_init + clklo, ramtas, ..., cli); the only change is the entry of enter_basic (the target of the last jmp of 'start', bank 0), which
# becomes a stub that runs what BASIC's LOAD"$",9 starts with: LDA #9, JSR LISTN ($FFB1: the KERNAL's own listn -> CBDOS check (unit 8 only) -> serial_listn),
# then STA the status byte ($0287) to VIA2 ORB ($9F10, which the bench logs) and loops.
# --fast: no boot (about 3 ms of simulation instead of 145): the reset routine becomes SEI/CLD/TXS, JSR serial_init (found by its byte signature), STZ status,
# LDA #9, JSR serial_listn (the KERNAL's IEC listen, found by signature; the CBDOS check of listn is skipped), then the same STA/JMP.
import sys, os
fast = "--fast" in sys.argv; sys.argv = [a for a in sys.argv if a != "--fast"]
dev = 9   # --dev N: the device number LISTENed (full boot only: only the KERNAL's own listn consults CMDR-DOS, which owns unit 8 when an SD card is there)
for a in list(sys.argv):
    if a.startswith("--dev="): dev = int(a[6:]); sys.argv.remove(a)
assert not (fast and dev != 9), "--dev needs the full boot (the fast stub skips the CBDOS check of listn)"
here = os.path.dirname(os.path.abspath(__file__))
rom = bytearray(open(sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "rom/rom.bin"), "rb").read()); rom += bytes(524288 - len(rom))
def put(addr, code):
    rom[addr - 0xC000:addr - 0xC000 + len(code)] = code
if fast:
    sig = bytes.fromhex("AD009F29C78D009FAD029F293F09388D029FA9408D0B9F60"); si = 0xC000 + rom[:16384].find(sig); assert si > 0xC000, "serial_init not found"
    k = [x for x in range(16384 - 9) if rom[x:x + 6] == bytes.fromhex("092048A90220") and rom[x + 8] == 0x2C]; assert len(k) == 1, "serial_listn not found"; sl = 0xC000 + k[0]
    pre = bytes([0x78, 0xD8, 0xA2, 0xFF, 0x9A, 0x20, si & 255, si >> 8, 0x9C, 0x87, 0x02, 0xA9, 0x09, 0x20, sl & 255, sl >> 8])
    post = bytes([0xAD, 0x87, 0x02, 0x8D, 0x10, 0x9F]); end = 0xC010 + len(pre) + len(post)
    put(0xC010, pre + post + bytes([0x4C, end & 255, end >> 8])); print("fast stub at C010"); eb = None
if not fast:
  i = rom[:0x80].find(bytes([0x58, 0x38, 0x4C])); assert i >= 0, "cli/sec/jmp enter_basic not found in 'start'"
  eb = rom[i + 3] | rom[i + 4] << 8; assert 0xC000 <= eb < 0x10000 - 32
  stub = bytes([0x9C, 0x87, 0x02,                  # STZ $0287 (status)
                0xA9, dev, 0x20, 0xB1, 0xFF,      # LDA #dev  JSR LISTN
                0xAD, 0x87, 0x02, 0x8D, 0x10, 0x9F, # LDA $0287  STA $9F10
                0x4C, (eb + 14) & 255, (eb + 14) >> 8])   # JMP *
  put(eb, stub)
d = os.path.join(here, "rom"); os.makedirs(d, exist_ok=True)
with open(os.path.join(d, "rom_iec.hex"), "w") as f:
    for j in range(0, len(rom), 16): f.write(rom[j:j + 16][::-1].hex() + "\n")
print("rom_iec.hex written" + ("" if eb is None else ", enter_basic at %04X" % eb))
