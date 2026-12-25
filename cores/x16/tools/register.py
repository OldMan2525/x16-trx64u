#!/usr/bin/env python3
"""Applies the registration of the Commander X16 core to a TRX64U-MultiCore v0.3.7 checkout (every edit also applies to v0.3.5).

  python3 cores/x16/tools/register.py [--root <checkout>] [--no-logos]

What a v0.3.7 core needs outside its own folder: the row of tools/check_core_id.py, the logo text and contact sheet order of tools/core_logos/build.py, the rows of
tools/release_notes_mc.py, and the ROM rows of the host's table host/app/lib/romreq_table.inc (the unit x16_romreq of cores/x16/app/tests compares them with the
descriptor). Nothing in coreapp/ (D24: no per-core files there); the core's app is cores/x16/app.
Each edit is matched exactly once (the old text must occur once); an edit whose new text is already there is skipped, so a second run changes nothing.
A text that is found zero or several times stops the run with a non-zero status and nothing of that file is written.
Without --no-logos it also tries tools/core_logos/build.py (the contact sheet depends on the number of cores)."""
import argparse, os, subprocess, sys

X16_ROWS = '''    dict(id="x16", match=("commander x16",), title="Commander X16", folder="x16",
         files="`rom.bin`, the X16 system ROM, 262,144 bytes (524,288 also accepted); optional: the 1541 ROM (16,384 or 32,768)", needed="the ROM",
         sources="cores/x16/app/lib/x16.cc (roms[]); cores/x16/rtl/trx/x16_win.v"),
'''
ROMREQ = '''    { "Commander X16", "x16", "ROM", "rom.bin", { 262144, 524288, 0 }, 1, 0 },
    { "Commander X16", "x16", "1541 drive", "1541.rom|1541.bin|1541-ii.bin|1541-ii.rom|1541ii.rom|1541c.rom|dos1541.rom|dos1541-325302-01+901229-05.bin|dos1541ii-251968-03.bin", { 16384, 32768, 0 }, 2, 0 },
'''
# (file, old, new): `new` must contain `old` (an insertion) or replace it
EDITS = [
    ("tools/check_core_id.py",
     '         ("cores/snes/trx/snes_regs.v", "cores/snes/app/lib/snes.cc"),\n',
     '         ("cores/snes/trx/snes_regs.v", "cores/snes/app/lib/snes.cc"),\n'
     '         ("cores/x16/rtl/trx/x16_regs.v", "cores/x16/app/lib/x16.cc"),\n'),
    ("tools/core_logos/build.py",
     '"vc20": "VIC-20", "zx": "ZX Spectrum", "zxnext": "ZX Spectrum Next",\n',
     '"vc20": "VIC-20", "x16": "Commander X16", "zx": "ZX Spectrum", "zxnext": "ZX Spectrum Next",\n'),
    ("tools/core_logos/build.py",
     '    elif identity == "snes":\n        centred_text(draw, "SNES", 70, y_adjust=-2)\n',
     '    elif identity == "snes":\n        centred_text(draw, "SNES", 70, y_adjust=-2)\n'
     '    elif identity == "x16":\n        centred_text(draw, "X16", 93, y_adjust=-2)\n'),
    ("tools/core_logos/build.py",
     '"nes", "snes", "zx", "zxnext"]',
     '"nes", "snes", "x16", "zx", "zxnext"]'),
    ("tools/release_notes_mc.py",
     '    dict(id="snes", match=("super nintendo",), title="Super Nintendo", folder="snes",\n',
     X16_ROWS + '    dict(id="snes", match=("super nintendo",), title="Super Nintendo", folder="snes",\n'),
    ("tools/release_notes_mc.py",
     '    "zxnext": "next.img (a whole SD card image)",\n',
     '    "zxnext": "next.img (a whole SD card image)",\n    "x16": "rom.bin (262,144 bytes, the X16 system ROM)",\n'),
    ("tools/release_notes_mc.py",
     '    "snes": [\n        "Needs no ROM file',
     '    "x16": [\n'
     '        "Needs the X16 system ROM in `cores/x16/roms/` as `rom.bin` (262,144 bytes; 524,288 also accepted). It is not shipped. The application writes it into the core in 8 KiB steps and reads every step back; a mismatch stops the start with a message.",\n'
     '        "Settings: **CPU** (65C02 or 65C816, applied at a reset), **Speed** (8 MHz, 10 MHz, or Fast: 20 MHz clock enables, about 16 MHz effective; IEC traffic always runs at 8 MHz), **VERA pacing**, **High RAM** (512K, 1MB, 2MB), **Video system** (NTSC 60 Hz or PAL 50 Hz) and **JiffyDOS** (off by default; the fast serial protocol for a drive that has it: an SD2IEC, or a 1541 with a JiffyDOS ROM you supply; applied at a reset, your `rom.bin` is not changed).",\n'
     '        "The SD card of the X16 is an image file (Mount SD image) or a folder of the stick (Home, SD, Mount folder as SD card; what the X16 writes goes back into the folder; or Mount folder and run on a `.prg`). A folder can also be the disk in the 1541 (Mount folder as disk, read only, 664 blocks); the 1541 on the IEC bus has Bus ID 9 by default because the X16 keeps 8 for the SD card. USB pads are the two SNES pads of the joystick port, the keyboard is the C64 keyboard (SMC model), the USB mouse is the X16 mouse.",\n'
     '    ],\n    "snes": [\n        "Needs no ROM file'),
    ("tools/release_notes_mc.py",
     '    "snes": "`.sfc` `.smc` (Run;',
     '    "x16": "`.prg` `.p00` (Run PRG, Load PRG, Mount folder and run); `.img` `.bin` `.sdcard` (Mount SD image and reset, Mount SD image: a whole SD card image, written back into the file); `.d64` `.g64` (drive A on the IEC bus).",\n'
     '    "snes": "`.sfc` `.smc` (Run;'),
    ("tools/release_notes_mc.py",
     '    "snes": "**Super Nintendo (large core):**',
     '    "x16": "**Commander X16 (large core):** see the board test notes of this version; the machine runs from the DDR2 behind a cache and waits on a miss, so the speed of a program that does not fit the cache is below the real machine\'s.",\n'
     '    "snes": "**Super Nintendo (large core):**'),
    ("host/app/lib/romreq_table.inc",
     '    { "TRX64U", "c64", "BASIC",',
     ROMREQ + '    { "TRX64U", "c64", "BASIC",'),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")))
    ap.add_argument("--no-logos", action="store_true")
    a = ap.parse_args()
    texts, rc = {}, 0
    for f, old, new in EDITS:
        p = os.path.join(a.root, f)
        t = texts.get(f)
        if t is None:
            t = texts[f] = open(p, encoding="utf-8").read()
        if new in t:
            print("register: %s: already there: %s" % (f, old.strip().splitlines()[0][:60]))
        elif t.count(old) == 1:
            texts[f] = t.replace(old, new)
            print("register: %s: edited: %s" % (f, old.strip().splitlines()[0][:60]))
        else:
            print("register: %s: FAIL, the old text occurs %d times: %s" % (f, t.count(old), old.strip().splitlines()[0][:60]))
            rc = 1
    if rc:
        return rc
    for f, t in texts.items():
        p = os.path.join(a.root, f)
        if open(p, encoding="utf-8").read() != t:
            open(p, "w", encoding="utf-8").write(t)
    if not a.no_logos:
        r = subprocess.run([sys.executable, "-I", "tools/core_logos/build.py"], cwd=a.root).returncode
        if r:
            print("register: note: core_logos/build.py is red in the tree itself; the contact sheet was not regenerated")
    return rc


if __name__ == "__main__":
    sys.exit(main())
