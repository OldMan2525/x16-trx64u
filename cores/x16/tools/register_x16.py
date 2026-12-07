#!/usr/bin/env python3
"""Registers the Commander X16 core in the TRX64U-MultiCore 0.2.0 tree (docs/dev/core-app-guide.md, "Registering the core: the checklist").
Run from the fork's repo root:  python3 cores/x16/tools/register_x16.py
Idempotent: every edit is skipped when its marker is already there, and must otherwise match its anchor exactly once (else the script stops
with the file and the anchor, nothing half-written for that file). Large core: follows c64scpu and snes.
Not done here (outside the app side): cores/x16/mono/core.toml (id x16, name "Commander X16", app = "blueprint", delivery = "cfw"),
the logo assets (committed in cores/x16/logo, made with the build.py edit below), tools/d24_ledger.txt (the D24 gate: no ledger line is added)."""
import os
import re
import sys

changed = []


def rw(path, fn):
    """Read `path`, let fn(text) return the new text, write when it differs; remembers what changed."""
    with open(path, encoding="utf-8") as f:
        old = f.read()
    new = fn(old)
    if new != old:
        with open(path, "w", encoding="utf-8") as f:
            f.write(new)
        changed.append(path)


def once(text, path, marker, anchor, new, after=True):
    """Insert `new` after (or before) the one occurrence of `anchor`; nothing when `marker` is in the text already."""
    if marker in text:
        return text
    n = text.count(anchor)
    if n != 1:
        sys.exit("register_x16: %s: anchor matched %d times (want 1): %r" % (path, n, anchor[:70]))
    i = text.index(anchor)
    j = i + len(anchor) if after else i
    return text[:j] + new + text[j:]


def _touch(path):
    open(path, "a").close()
    return path


def edit(path, marker, anchor, new, after=True):
    rw(path, lambda t: once(t, path, marker, anchor, new, after))


def sub(path, marker, old, new):
    """Replace the one occurrence of `old` by `new` (a widened list); nothing when `marker` is in the text already."""
    def f(t):
        if marker in t:
            return t
        if t.count(old) != 1:
            sys.exit("register_x16: %s: %r matched %d times (want 1)" % (path, old[:70], t.count(old)))
        return t.replace(old, new)
    rw(path, f)


if not os.path.isdir("coreapp/cores") or not os.path.isfile("tools/check_core_id.py"):
    sys.exit("register_x16: run from the fork's repo root")

# 1. declare, table, Makefile (SRCS_CC; the render bench reads the same variable)
edit("coreapp/cores/cores.h", "x16_desc", "extern const CoreDesc snes_desc;\n", "extern const CoreDesc x16_desc;\n")
edit("coreapp/src/table.cc", "&x16_desc", "    &snes_desc,\n", "    &x16_desc,\n")
edit("host-app/target/u64ii/riscv/coreapp/Makefile", "x16.cc", "\t\t\tsnes_rom.cc \\\n", "\t\t\tx16.cc \\\n")

# 2. identity check: x16_regs.v answers "X16 " byte by byte (the c128 form check_core_id.py reads)
edit("tools/check_core_id.py", "x16_regs.v", '         ("cores/c64scpu/c64scpu_regs.v", "coreapp/cores/c64scpu.cc"),\n',
     '         ("cores/x16/rtl/trx/x16_regs.v", "coreapp/cores/x16.cc"),\n')

# 3. image names: build_coreapp.sh and ci/trxapps.sh (both copy the same coreapp.bin to dist/coreapps/<core>.app)
def add_blueprint(path):
    """Append x16 to the default list of ${BLUEPRINT_CORES:-...} (exactly one such list; works whatever other cores the checkout has)."""
    def f(t):
        ms = list(re.finditer(r"BLUEPRINT_CORES:-([^}]*)\}", t))
        if len(ms) != 1:
            sys.exit("register_x16: %s: BLUEPRINT_CORES default list matched %d times (want 1)" % (path, len(ms)))
        m = ms[0]
        if "x16" in m.group(1).split():
            return t
        return t[:m.end(1)] + " x16" + t[m.end(1):]
    rw(path, f)


add_blueprint("tools/build_coreapp.sh")
add_blueprint("ci/trxapps.sh")

# 4. tests: cores.txt group, run.sh (every unit list that links c64scpu.cc links x16.cc, plus the x16 unit), test_desc.cc table and golden
edit("tests/coreapp/cores.txt", "\nx16:", "snes: snes.cc snes_regs.h snes_rom.cc snes_rom.h\n", "x16: x16.cc x16_regs.h\n")


def run_sh(t):
    out = []
    for line in t.split("\n"):
        if " c64scpu.cc " in line and " x16.cc " not in line and not line.startswith("C64SCPU="):
            line = line.replace(" c64scpu.cc ", " c64scpu.cc x16.cc ", 1)
        out.append(line)
    t = "\n".join(out)
    return once(t, "run.sh", "run x16 test_x16.cc", "run c64scpu test_c64scpu.cc $C64SCPU\n",
                "# the Commander X16 descriptor: the ROM through the 8 KiB slots and read back, the CTRL bits, the pad map\n"
                "X16=\"x16.cc cbm_prg.cc $BASEL $DRV\"\n"
                "run x16 test_x16.cc $X16\n"
                "control x16_verify x16.cc 's/if (memcmp(back, p + k \\* X16_SLOT_BYTES, X16_SLOT_BYTES)) {/if (false) {/' test_x16.cc $X16\n"
                "control x16_slot x16.cc 's/uint32_t wb = slot \\* X16_SLOT_WB;/uint32_t wb = slot;/' test_x16.cc $X16\n"
                "control x16_release x16.cc 's/^    s->hold = false;$/    (void)0;/' test_x16.cc $X16\n")


rw("tests/coreapp/run.sh", run_sh)
# the unit's test program travels with the overlay (cores/x16/tools/test_x16.cc) and is installed beside the other tests
here = os.path.dirname(os.path.abspath(__file__))
if os.path.isfile(os.path.join(here, "test_x16.cc")):
    rw("tests/coreapp/test_x16.cc" if os.path.isfile("tests/coreapp/test_x16.cc") else _touch("tests/coreapp/test_x16.cc"),
       lambda t: open(os.path.join(here, "test_x16.cc"), encoding="utf-8").read())
sub("tests/coreapp/test_desc.cc", "&x16_desc", "&c64scpu_desc, &amiga_desc,", "&c64scpu_desc, &x16_desc, &amiga_desc,")
edit("tests/coreapp/test_desc.cc", 'golden(&x16_desc, "x16");', '    golden(&c64scpu_desc, "c64scpu");\n', '    golden(&x16_desc, "x16");\n')

# 5. ROM table for the host (gen_romreq's line: core name, id, role, names, sizes, required, set)
def romreq(t):
    if '"x16"' in t:
        return t
    lines = t.split("\n")
    last = [i for i, l in enumerate(lines) if '"c64scpu"' in l]
    if not last:
        sys.exit("register_x16: romreq_table.inc: no c64scpu line to follow")
    lines.insert(last[-1] + 1, '    { "Commander X16", "x16", "ROM", "rom.bin", { 262144, 524288, 0 }, 1, 0 },')
    return "\n".join(lines)


rw("host-app/software/hostapp/romreq_table.inc", romreq)

# 6. icon and release text
P = "tools/core_logos/build.py"
edit(P, '"x16": "Commander X16"', '"zx": "ZX Spectrum", "zxnext": "ZX Spectrum Next",\n', '        "x16": "Commander X16",\n')
edit(P, 'identity == "x16"', '        centred_text(draw, "SNES", 70, y_adjust=-2)\n', '    elif identity == "x16":\n        centred_text(draw, "X16", 93, y_adjust=-2)\n')
sub(P, '"snes", "x16"', '"nes", "snes", "zx", "zxnext"]', '"nes", "snes", "x16", "zx", "zxnext"]')
R = "tools/release_notes_mc.py"
edit(R, 'id="x16"', '    dict(id="snes", match=("super nintendo",)',
     '    dict(id="x16", match=("commander x16", "x16"), title="Commander X16", folder="x16",\n'
     '         files="`rom.bin`, the X16 system ROM, 262,144 bytes (the current releases; 524,288 also accepted)", needed="the ROM",\n'
     '         sources="coreapp/cores/x16.cc (roms[]); cores/x16/rtl/trx/x16_win.v"),\n', after=False)
edit(R, '    "x16": "rom.bin', '    "zxnext": "next.img (a whole SD card image)",\n', '    "x16": "rom.bin (262,144 bytes, the X16 system ROM)",\n')
edit(R, '    "x16": [', '    "snes": [\n',
     '    "x16": [\n'
     '        "Needs the X16 system ROM in `cores/x16/roms/` as `rom.bin` (262,144 bytes; 524,288 also accepted). It is not shipped. The application writes it into the core in 8 KiB steps and reads every step back; a mismatch stops the start with a message.",\n'
     '        "Settings: **CPU** (65C02 or 65C816, applied at a reset) and **Speed** (8 MHz, 10 MHz, or Fast: 20 MHz clock enables, about 16 MHz effective; IEC traffic always runs at 8 MHz). USB pads are the two SNES pads of the joystick port; the keyboard is the C64 keyboard (SMC model).",\n'
     '    ],\n', after=False)
edit(R, '    "x16": "No media', '    "snes": "`.sfc` `.smc`', '    "x16": "No media in this version (the SD card of the X16 comes later); pads and keyboard only.",\n', after=False)
edit(R, '    "x16": "**Commander X16', '    "snes": "**Super Nintendo (large core)',
     '    "x16": "**Commander X16 (large core):** not on the board yet; both CPUs boot to BASIC in simulation only. No SD card, no sound check yet.",\n', after=False)

# 7. licences, provenance, status, ROM manual
edit("LICENSING.md", "Commander X16", "| Super Nintendo (SNES_MiSTer) |", "| Commander X16 (vera-module, jt51, MiSTer P65C816, verilog-6502) | `cores/x16/rtl` | GPL-3.0 overall (jt51, s816); VERA MIT; 65C02 permissive; see NOTICE | |\n", after=False)
edit("PROVENANCE.md", "| `x16` (Commander X16)", "| `snes` (Super Nintendo) |", "| `x16` (Commander X16) | X16Community/vera-module 48.0.1 (MIT, VGA path), hoglet67/verilog-6502 `cpu_65c02.v`, MiSTer P65C816 (`s816_*`, from c64scpu), jotego/jt51 (GPL-3.0); upstream commits and sha256 in `cores/x16/rtl/NOTICE` | see `cores/x16/rtl/NOTICE` |\n", after=False)
edit("CORES.md", "| Commander X16 |", "| Neo Geo | SNK Neo Geo MVS / AES |", "| Commander X16 | Commander X16, 65C02 or 65C816 | Boots to BASIC in simulation, USB pads; needs your own `rom.bin` | Not on the board; no SD card yet | alpha | in progress |\n", after=False)
edit("docs/manual/12-roms.md", "| Commander X16 |", "| C64 with SuperCPU (11.20) |", "| Commander X16 | `cores/x16/roms/` | `rom.bin` 262,144 (or 524,288) bytes | The ROM |\n", after=False)

print("changed:" if changed else "no changes", *changed, sep="\n  ")
