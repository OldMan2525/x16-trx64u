// The ID is "X16_": desc_check refuses a space (char < 33), so x16_regs.v must answer "X16_" (bytes 000-003), not "X16 ".
// The Commander X16 descriptor (a LARGE core, flat bitstream, generic application): the person supplies rom.bin (256 KiB in current releases, 512 KiB
// also accepted) and nothing else. The image goes into the core through the host's ROM aperture in 8 KiB slots (x16_win.v: the app writes each slot at
// offset 0 of the BASIC block, WBADD = slot * 0x20 places it at slot * 8 KiB of the core's DDR2 ROM area, coherent with the CPU's cache) with the machine
// held; every slot is read back and a mismatch fails the load. The register block is cores/x16/rtl/trx/x16_regs.v, the picture the core's own frame writer
// (640 x 480 RGB565, four buffers) which the host's pixel layer shows (x16_regs.h has the numbers the gateware must match). The USB pads are the register
// pair per player that the pad service writes (pad.h): the core's x16_pad turns them into the SNES pads on the joystick port.
// The settings CPU and Speed are bits of CTRL, but CTRL also holds the reset and run bits, so they are written by operations of this file from its own
// copy of the byte, not by the generic register-bit binding (that one would write the whole byte from the settings alone and release the machine).
#include "diag.h"
#include "hk_defaults.h"
#include "ctx.h"
#include "memops.h"
#include "boot.h"
#include "x16_regs.h"
#include "x16_fatdir.h"
#include "x16_dirdisk.h"
#include "x16_jiffy.h"
#include "x16_sdahead.h"
#include "cores.h"
#include "engines.h"
#include "pad.h"
#include "sectors.h"
#include "mousesink.h"
#include "cbm1541.h"
#include "cbm1541_desc.h"
#include "cbm_prg.h"
#include "fsif.h"
#include "picture.h"
#include <stdio.h>
#include <string.h>

// ---- Run PRG, Load PRG and the typed script ---------------------------------------------------------------------------------------------
// BASIC's pointers (x16-rom basic/declare.s): TXTTAB is in zero page ($DF, ZPBASIC from $D4; the layout is fixed by the .assert on TXTPTR = $EE), VARTAB / ARYTAB / STRNED are
// the first BVARS ($03E1, $03E3, $03E5: the .assert "cc65 depends on VARTAB = $03E1"). A BASIC program starts at TXTTAB = $0801 (the KERNAL's MEMBOT) and is relinked to it;
// other files go where their header says (above $03FF, below the I/O at $9F00) and are started with SYS.
#define X16_TXTTAB      0x00DF
#define X16_VARTAB      0x03E1
#define X16_ARYTAB      0x03E3
#define X16_STREND      0x03E5
#define X16_BASIC_START 0x0801
#define X16_LOW_END     0x9F00u                           // the first address that is not low RAM ($9F00 = I/O)
#define X16_PRG_MAX     (0x1A + 2 + (X16_LOW_END - X16_BASIC_START))
// READY. The screen is VERA's, which the application cannot read, and the X16 has no keyboard buffer in reach of the window. So READY is a time and BASIC's own state:
// not before READY_MS after the reset (the KERNAL's boot, the splash and the attempt to load AUTOBOOT.X16 from the SD card take that long), then BASIC's start pointer
// TXTTAB (zero page, through the window's zero page port) must be a plausible address ($0400-$9000; it is $0801) and VARTAB not 0 (BASIC's cold start has run), then SETTLE_MS more for the autoboot attempt.
// The machine's run time is counted (a gap of the menu is not counted); no READY by READY_MS + GIVEUP_MS: the job is dropped and the reason told.
#define X16_READY_MS    2000
#define X16_SETTLE_MS   1200
#define X16_GIVEUP_MS   12000
// Keys: the C64 matrix reaches the KERNAL through the SMC model; its IRQ scans 60 times a second, so a key is down 80 ms and up 80 ms (a repeated letter needs the gap);
// L SHIFT goes down 50 ms before the key it shifts.
#define X16_KEY_HOLD_MS 80
#define X16_KEY_GAP_MS  80
#define X16_SHIFT_LEAD_MS 50
#define X16_LOAD_MIN_MS 600                               // after a RETURN: the least before anything else is typed
#define X16_LOAD_MAX_MS 240000                            // ... and the most to wait for a LOAD to end (a real 1541 loads 38 KB in about 100 s)
#define X16_K_LSHIFT_IDX 15

struct X16Run {
    int job;                                              // 0 none, 1 a program waits for READY, 2 the script is being typed
    char script[64];                                      // job 2: the keys ('|' separators of the library's pieces are dropped)
    int pos;
    char name[56], program[56];
    bool p00;
    uint32_t size;
    uint32_t ran_ms, last_ms, ready_at, kt;
    uint8_t kidx, kphase;                                 // kphase 0 no key down, 1 L SHIFT alone, 2 the key (and L SHIFT) down
    bool kshift;
    int lwait;                                            // 0 nothing, 1 a LOAD line was just entered: wait for VARTAB to move, 2 a plain wait
    uint16_t vartab0;
    bool sd_off;                                          // Mount folder and run: the card is out until READY (an AUTOBOOT.X16 in the folder must not start instead)
};
// one buffer for the file, shared (one operation at a time): header + load address + the largest program
static uint8_t prgbuf[X16_PRG_MAX];

struct X16State {
    uint8_t cpu;            // 0 = 65C02, 1 = 65C816
    uint8_t speed;          // 0 = 8 MHz, 1 = 10 MHz, 2 = Fast (20 MHz enables, ~18 MHz effective)
    uint8_t hiram;          // 0 = 512K, 1 = 1MB, 2 = 2MB banked RAM (CTRL b6:5, applied at the core's reset)
    bool hold;              // the reset is held
    bool run;               // the ROM is in the core
    uint8_t jiffy;          // the setting JiffyDOS
    bool jd_in;             // the patch is in the ROM image in the core
    X16JiffyPatch *jd;      // for the ROM that was loaded last; null before the first
    X16Run job;
};

static X16State *x16_state(CoreCtx *c)
{
    if (!c->state) {
        X16State *s = new X16State();
        memset(s, 0, sizeof(X16State));
        s->hold = true;                                       // the register's value after reset: CTRL = 0x01
        c->state = s;
    }
    return (X16State *)c->state;
}

// CTRL is written whole from the state: reset hold, CPU, speed, run (pause is the host's and stays 0).
static void write_ctrl(CoreCtx *c)
{
    X16State *s = x16_state(c);
    c->io->wr(X16_CTRL, (uint8_t)((s->hold ? X16_CTRL_HOLD : 0) | (s->cpu ? X16_CTRL_CPU : 0) | (s->speed == 1 ? X16_CTRL_SPEED : 0) | (s->speed == 2 ? X16_CTRL_FAST : 0) | (s->run ? X16_CTRL_RUN : 0) | (uint8_t)((s->hiram & 3) << X16_CTRL_RAM_SHIFT)));
}

// ---- settings ----------------------------------------------------------------------------------------------------------------
static int op_cpu(CoreCtx *c, const OpArgs &a, OpOut &) { x16_state(c)->cpu = (uint8_t)a.i(0); write_ctrl(c); return OPE_OK; }
static int op_speed(CoreCtx *c, const OpArgs &a, OpOut &) { x16_state(c)->speed = (uint8_t)a.i(0); write_ctrl(c); return OPE_OK; }
static int op_vpace(CoreCtx *c, const OpArgs &a, OpOut &) { c->io->wr(X16_OPT, a.i(0) ? X16_OPT_VPACE : 0); return OPE_OK; }
// "Show frame stats": the frame writer's overrun counter (x16_pixw: a line that was still on its way to the DDR2 when the next one was complete). A count that grows
// while a program runs at 10 MHz / Fast means the picture lost lines (dashes, stray pixels) in the DDR2 path, not in VERA. The counter is 16 bit and wraps.
static int op_stats(CoreCtx *c, const OpArgs &, OpOut &o)
{
    unsigned n = (unsigned)(c->io->rd(X16_FB_OVERRUNS) | c->io->rd(X16_FB_OVERRUNS + 1) << 8);
    snprintf(o.msg, o.msglen, "Frame writer overruns: %u (16 bit counter, wraps at 65536; since the core was loaded). Pacing of VERA accesses: %s.",
             n, (c->io->rd(X16_OPT) & X16_OPT_VPACE) ? "on" : "off");
    return OPE_OK;
}
// Video system: the HDMI picture's 50 / 60 Hz family (picture_set_system only: no C64_VIDEOFORMAT write, which would move sys_clk, the HDMI synthesizer's reference) and the core's own
// "60 Hz raster" bit VID b0 (reset 1): the idle raster the host's A/V port and menu lock to is 501 x 263 at 60 Hz, 504 x 312 at 50 Hz, and av_v60 follows the same bit
// (rix notes/large-core-60hz-menu-recipe.md). PAL-60 is not offered: the X16's VERA picture is 60 Hz VGA. Appended as the LAST setting so the stored values keep their meaning.
static int op_video(CoreCtx *c, const OpArgs &a, OpOut &)
{
    int pal = a.i(0) ? 1 : 0;
    picture_set_system(c, pal ? VID_SYS_PAL50 : VID_SYS_NTSC60);
    c->io->wr(X16_VID, pal ? 0 : 1);
    return OPE_OK;
}
static int op_hiram(CoreCtx *c, const OpArgs &a, OpOut &) { x16_state(c)->hiram = (uint8_t)a.i(0); write_ctrl(c); return OPE_OK; }
static int op_jiffy(CoreCtx *c, const OpArgs &a, OpOut &o);
static const ArgSpec bit_arg[] = { ARG_INT("value", 0, 1) };
static const char *const cpu_names[] = { "65C02", "65C816" };
static const char *const speed_names[] = { "8 MHz", "10 MHz", "Fast (~18 MHz)" };   // Fast = 20 MHz clock enables; measured effective ~16.6 MHz (cores/x16/sim/run_perf.sh)
static const ArgSpec speed_arg[] = { ARG_INT("value", 0, 2) };
static const ArgSpec ram_arg[] = { ARG_INT("value", 0, 2) };
static const char *const vpace_names[] = { "Off", "On" };
static const char *const hiram_names[] = { "512K", "1MB", "2MB" };
static const char *const jiffy_names[] = { "Off", "On" };
static const char *const video_names[] = { "NTSC 60 Hz", "PAL 50 Hz" };
static const char *const padmap_names[] = { "Default", "Custom" };
// The 1541 (the cbm1541 library's settings, cbm1541_desc.h) with one change: the Drive Bus ID defaults to 9 (index 1), because the X16's DOS keeps device 8 for the SD card.
// The library writes the number into the drive ($77/$78 of its RAM image and the hardware address register), so 8 .. 11 can be chosen; 8 only works without an SD image.
static const Setting settings[] = {
    { "CPU",     cpu_names,    2, 0, WHEN_RESET, "x16.set_cpu" },
    { "Speed",   speed_names,  3, 0, WHEN_LIVE,  "x16.set_speed" },
    { "VERA pacing", vpace_names, 2, 0, WHEN_LIVE, "x16.set_vpace" },
    { "Pad map", padmap_names, 2, 0, WHEN_LIVE,  "pad.set_map", 0, 0, "input" },   // the Input tab (T273 D4)
    { "High RAM", hiram_names, 3, 0, WHEN_RESET, "x16.set_hiram" },
    { "Drive",           c1541_on_names,   2, 1, WHEN_LIVE, "drive.set_power",      0 },
    { "Drive Bus ID",    c1541_id_names,   4, 1, WHEN_LIVE, "drive.set_bus_id",     0 },
    { "Extra RAM",       c1541_on_names,   2, 0, WHEN_LIVE, "drive.set_ram",        0 },
    { "Disk swap delay", c1541_swap_names, 10, 0, WHEN_LIVE, "drive.set_swap_delay", 0 },
    { "LED Load Indicator", c1541_led_names, 2, 0, WHEN_LIVE, "led.load", 0 },
    { "Video system", video_names, 2, 0, WHEN_LIVE, "x16.set_video" },   // the HDMI picture's 50 / 60 Hz family and the 60 Hz raster bit (desc.toml)
    { "JiffyDOS", jiffy_names, 2, 0, WHEN_RESET, "x16.set_jiffy" },      // appended last: the stored values keep their meaning
};
#define X16_NSETTINGS ((int)(sizeof(settings) / sizeof(settings[0])))

// The pad word's bit n is the button n of x16_pad.v: Up Down Left Right B Y Select Start A X L R. The default map is the SNES layout printed on the pad.
static const char *const pad_names[12] = { "Up", "Down", "Left", "Right", "B", "Y", "Select", "Start", "A", "X", "L", "R" };
static const uint8_t pad_def[12] = { PAD_SRC_UP, PAD_SRC_DOWN, PAD_SRC_LEFT, PAD_SRC_RIGHT, PAD_D3_BOTTOM, PAD_D3_LEFT, PAD_D3_SELECT, PAD_D3_START,
                                     PAD_D3_RIGHT, PAD_D3_TOP, PAD_D3_L, PAD_D3_R };
static const PadSpec pad_spec = { { X16_PAD1, X16_PAD2 }, 12, pad_names, pad_def };

// ---- the X16's RAM through the window (issue #7) ----------------------------------------------------------------------------------------
// The same ROM aperture that loads rom.bin reaches the whole DDR2 area of the core (x16_win.v: WBADD is 14 bit, the address is WBADD * 256 + offset, offset 0 .. 8191 of
// the BASIC block): low RAM at 0x080000 + the CPU address, banked RAM at 0x100000 + bank * 8 KiB. Every access goes through the core's cache, so the CPU sees it at once
// (the cache is updated, its line buffers dropped); the zero page and stack ($0002-$01FF) are not in the DDR2 on this core but in the bus, and the window decodes them
// there. It works with the machine running or held.
#define X16_W_LOWRAM    0x080000u
#define X16_W_BANKRAM   0x100000u
static void win_set(CoreCtx *c, uint32_t wb)
{
    c->io->wr(X16_WBADD, (uint8_t)wb);
    c->io->wr(X16_WBADD + 1, (uint8_t)(wb >> 8));
}
// Bytes at DDR2 offset `a` (< 4 MiB), in runs of at most the rest of the 8 KiB block.
static void xmem_wr(CoreCtx *c, uint32_t a, const void *p, uint32_t n)
{
    const uint8_t *s = (const uint8_t *)p;
    while (n) {
        uint32_t off = a & 0xFF;
        uint32_t k = X16_SLOT_BYTES - off;
        if (k > n) {
            k = n;
        }
        win_set(c, a >> 8);
        c->io->rom_write(off, s, k);
        a += k;
        s += k;
        n -= k;
    }
    win_set(c, 0);
}
static void xmem_rd(CoreCtx *c, uint32_t a, void *p, uint32_t n)
{
    uint8_t *s = (uint8_t *)p;
    while (n) {
        uint32_t off = a & 0xFF;
        uint32_t k = X16_SLOT_BYTES - off;
        if (k > n) {
            k = n;
        }
        win_set(c, a >> 8);
        c->io->rom_read(off, s, k);
        a += k;
        s += k;
        n -= k;
    }
    win_set(c, 0);
}
static void ram_wr(CoreCtx *c, uint16_t addr, const void *p, uint32_t n) { xmem_wr(c, X16_W_LOWRAM + addr, p, n); }
static void ram_rd(CoreCtx *c, uint16_t addr, void *p, uint32_t n) { xmem_rd(c, X16_W_LOWRAM + addr, p, n); }
static uint16_t ram_rd16(CoreCtx *c, uint16_t addr)
{
    uint8_t b[2];
    ram_rd(c, addr, b, 2);
    return (uint16_t)(b[0] | (b[1] << 8));
}
static void ram_wr16(CoreCtx *c, uint16_t addr, uint16_t v)
{
    uint8_t b[2] = { (uint8_t)v, (uint8_t)(v >> 8) };
    ram_wr(c, addr, b, 2);
}

// ---- the ROM ------------------------------------------------------------------------------------------------------------------
static void set_slot(CoreCtx *c, uint32_t slot)
{
    uint32_t wb = slot * X16_SLOT_WB;
    c->io->wr(X16_WBADD, (uint8_t)wb);
    c->io->wr(X16_WBADD + 1, (uint8_t)(wb >> 8));
}

// JiffyDOS (issue #6): the patch goes into, or out of, the KERNAL bank in the core's memory, only while the machine is held; the person's rom.bin stays as it is. False: the memory reads back
// differently.
static void tell(CoreCtx *c, const char *what);
static bool jiffy_apply(CoreCtx *c)
{
    X16State *s = x16_state(c);
    if (!s->run || !s->jd) {
        return true;                                          // no ROM yet: its put operation comes back here
    }
    if (s->jiffy && !s->jd->ok) {
        char m[200];
        snprintf(m, sizeof(m), "JiffyDOS stays off: this rom.bin cannot take it, %s.", s->jd->why);
        tell(c, m);
        return true;
    }
    bool want = s->jiffy != 0;
    if (!s->hold || want == s->jd_in) {
        return true;
    }
    bool ok = true;
    set_slot(c, 0);
    static uint8_t bank[2 * X16_SLOT_BYTES];
    // in 8 KiB slots, whole: a piece can lie across the border
    for (int k = 0; k < 2; k++) {
        set_slot(c, (uint32_t)k);
        c->io->rom_read(0, bank + k * X16_SLOT_BYTES, X16_SLOT_BYTES);
    }
    for (int k = 0; k < X16_JD_PIECES; k++) {
        ok = ok && !memcmp(bank + s->jd->p[k].at, want ? s->jd->p[k].old_ : s->jd->p[k].new_, s->jd->p[k].len);
    }
    for (int k = 0; ok && k < X16_JD_PIECES; k++) {
        memcpy(bank + s->jd->p[k].at, want ? s->jd->p[k].new_ : s->jd->p[k].old_, s->jd->p[k].len);
    }
    for (int k = 0; ok && k < 2; k++) {
        static uint8_t back[X16_SLOT_BYTES];
        set_slot(c, (uint32_t)k);
        c->io->rom_write(0, bank + k * X16_SLOT_BYTES, X16_SLOT_BYTES);
        c->io->rom_read(0, back, X16_SLOT_BYTES);
        ok = !memcmp(back, bank + k * X16_SLOT_BYTES, X16_SLOT_BYTES);
    }
    set_slot(c, 0);
    if (ok) {
        s->jd_in = want;
        printf("[x16] JiffyDOS %s the KERNAL (code at $%04X)\n", want ? "in" : "out of", 0xC000 + s->jd->p[0].at);
    }
    return ok;
}

// put op of rom.bin: the machine is held, every 8 KiB slot is written through the BASIC block and read back.
static int op_put_rom(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    X16State *s = x16_state(c);
    uint32_t n = a.len(0);
    if (n != X16_ROM_256K && n != X16_ROM_512K) {
        snprintf(o.msg, o.msglen, "ROM: %u bytes, the X16 ROM is 262144 (or 524288)", (unsigned)n);
        return OPE_FAILED;
    }
    s->run = false;
    s->hold = true;
    write_ctrl(c);
    static uint8_t back[X16_SLOT_BYTES];
    const uint8_t *p = (const uint8_t *)a.p(0);
    for (uint32_t k = 0; k < n / X16_SLOT_BYTES; k++) {
        set_slot(c, k);
        c->io->rom_write(0, p + k * X16_SLOT_BYTES, X16_SLOT_BYTES);
    }
    for (uint32_t k = 0; k < n / X16_SLOT_BYTES; k++) {
        set_slot(c, k);
        c->io->rom_read(0, back, X16_SLOT_BYTES);
        if (memcmp(back, p + k * X16_SLOT_BYTES, X16_SLOT_BYTES)) {
            uint32_t i = 0;
            while (back[i] == p[k * X16_SLOT_BYTES + i]) {
                i++;
            }
            snprintf(o.msg, o.msglen, "ROM: slot %u (8 KiB at 0x%05X) reads back differently (byte %u)", (unsigned)k, (unsigned)(k * X16_SLOT_BYTES), (unsigned)i);
            set_slot(c, 0);
            return OPE_FAILED;
        }
    }
    set_slot(c, 0);
    s->run = true;                                            // the ROM is in: written by the release
    if (!s->jd) {
        s->jd = new X16JiffyPatch;
    }
    s->jd_in = false;                                         // the image as the person supplied it; the setting's operation puts the patch in, with the machine still held
    if (!x16_jiffy_find(p, s->jd)) {
        printf("[x16] JiffyDOS: not for this ROM: %s\n", s->jd->why);
    }
    return jiffy_apply(c) ? OPE_OK : OPE_FAILED;
}
static const ArgSpec rom_arg[] = { ARG_BLOB("data") };

static const RomSpec roms[2] = {
    { "ROM", { "rom.bin", 0 }, { X16_ROM_256K, X16_ROM_512K, 0 }, true, 0, "x16.put_rom" },
    CBM1541_ROM,                                              // optional: without it the machine runs and the virtual drive stays absent
};

// WHEN_RESET: the menu's change is applied while the machine is held (boot_apply_settings)
static int op_jiffy(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    x16_state(c)->jiffy = (uint8_t)a.i(0);
    if (!jiffy_apply(c)) {
        snprintf(o.msg, o.msglen, "JiffyDOS: the ROM in the core reads back differently");
        return OPE_FAILED;
    }
    return OPE_OK;
}

// ---- the job ----------------------------------------------------------------------------------------------------------------------------
static X16Run *run_of(CoreCtx *c) { return &x16_state(c)->job; }

static void tell(CoreCtx *c, const char *what)
{
    printf("[x16] %s\n", what);
    snprintf(c->notice, sizeof(c->notice), "%s", what);
    c->notice_pending = true;
}

static bool is_p00(const char *path)
{
    size_t l = strlen(path);
    return l > 4 && !strcasecmp(path + l - 4, ".p00");
}

static const char *base_name(const char *path)
{
    const char *slash = strrchr(path, '/');
    return slash ? slash + 1 : path;
}

static void put_keys(CoreCtx *c, int a, int b)            // a, b: key indexes down (-1: none)
{
    uint8_t m[8] = { 0, 0, 0, 0, 0, 0, 0, 0 };
    if (a >= 0) {
        m[a / 8] |= (uint8_t)(1u << (a % 8));
    }
    if (b >= 0) {
        m[b / 8] |= (uint8_t)(1u << (b % 8));
    }
    c->io->matrix_keys(m);
}

// The file into prgbuf and checked: the size window, and where it would go. 0, or a reason in msg.
static int read_prg(CoreCtx *c, const char *path, uint32_t *size, char *msg, int msglen)
{
    CoreFile *f = c->fs->open(path, false);
    if (!f) {
        snprintf(msg, msglen, "cannot open %s", path);
        return 1;
    }
    uint64_t n = f->size();
    uint32_t skip = is_p00(path) ? 0x1A : 0;
    if (n < skip + 3 || n > X16_PRG_MAX) {
        c->fs->close(f);
        snprintf(msg, msglen, "%s: %u bytes is not a program for the X16's low RAM ($0801-$9EFF)", path, (unsigned)fs_size32(n));
        return 1;
    }
    bool ok = f->read(0, prgbuf, (uint32_t)n);
    c->fs->close(f);
    if (!ok) {
        snprintf(msg, msglen, "cannot read %s (the medium is gone?)", path);
        return 1;
    }
    uint32_t load = (uint32_t)(prgbuf[skip] | (prgbuf[skip + 1] << 8));
    uint32_t len = (uint32_t)n - skip - 2;
    if (load < 0x0400 || load + len > X16_LOW_END) {
        snprintf(msg, msglen, "%s: $%04X + %u bytes is outside the low RAM ($0400-$9EFF) the application can reach", path, (unsigned)load, (unsigned)len);
        return 1;
    }
    *size = (uint32_t)n;
    return 0;
}

struct X16Placed { uint16_t load, end; bool basic; uint16_t start; };

// The program into the machine through the window (coherent with the running CPU): a BASIC file (load address $0801) relinked to TXTTAB with VARTAB, ARYTAB and STREND behind it;
// anything else where its header says. Read back and compared. 0, or a reason in msg.
static int place_prg(CoreCtx *c, uint32_t size, bool p00, X16Placed *out, char *msg, int msglen)
{
    memset(out, 0, sizeof(*out));
    const uint8_t *f = prgbuf + (p00 ? 0x1A : 0);
    uint32_t blen = size - (p00 ? 0x1A : 0) - 2;
    uint16_t load = (uint16_t)(f[0] | (f[1] << 8));
    static uint8_t buf[X16_PRG_MAX], back[X16_PRG_MAX];
    memcpy(buf, f + 2, blen);
    uint16_t at = load;
    if (load == X16_BASIC_START) {
        uint16_t txt = ram_rd16(c, X16_TXTTAB);
        if (txt < 0x0400 || txt > 0x9000) {
            printf("[x16] TXTTAB reads $%04X, taking $%04X\n", txt, X16_BASIC_START);
            txt = X16_BASIC_START;
        }
        if ((uint32_t)txt + blen > X16_LOW_END) {
            snprintf(msg, msglen, "the program does not fit above $%04X", txt);
            return 1;
        }
        out->end = cbm_prg_relink(buf, blen, load, txt);
        out->basic = true;
        at = txt;
    } else {
        out->end = (uint16_t)(load + blen);
        out->start = load;
    }
    out->load = at;
    ram_wr(c, at, buf, blen);
    ram_rd(c, at, back, blen);
    if (memcmp(buf, back, blen)) {
        snprintf(msg, msglen, "the program did not reach the X16's RAM (read back differently)");
        return 1;
    }
    if (out->basic) {
        ram_wr16(c, X16_VARTAB, out->end);
        ram_wr16(c, X16_ARYTAB, out->end);
        ram_wr16(c, X16_STREND, out->end);
    }
    return 0;
}

// A new job: everything cleared but the name of the last program started.
static void reset_job(X16Run *r)
{
    char keep[sizeof(r->program)];
    memcpy(keep, r->program, sizeof(keep));
    memset(r, 0, sizeof(*r));
    memcpy(r->program, keep, sizeof(keep));
    r->kidx = 0xFF;
}

// The card that Mount folder and run took out for the boot is back.
static void sd_back(CoreCtx *c)
{
    if (run_of(c)->sd_off) {
        run_of(c)->sd_off = false;
        sec_reannounce(c);
    }
}

// Run PRG (the operation's half): the file is read and checked, the machine reset (boot_cold_reset: the reset-time settings go in while it is held), the job queued.
static int run_queue(CoreCtx *c, const char *path, char *msg, int msglen)
{
    X16Run *r = run_of(c);
    uint32_t size;
    if (read_prg(c, path, &size, msg, msglen)) {
        return 1;
    }
    if (boot_cold_reset(c, msg, msglen)) {
        return 1;
    }
    if (r->kphase) {
        put_keys(c, -1, -1);
    }
    reset_job(r);
    r->job = 1;
    r->p00 = is_p00(path);
    r->size = size;
    fs_short_name(r->name, sizeof(r->name), base_name(path));
    printf("[x16] %s: reset, run queued for READY\n", path);
    return 0;
}

// Mount & Run, Run Disk: reset, then type `text` (the library's pieces, '|' dropped) at READY. Nothing is placed.
static int script_queue(CoreCtx *c, const char *text, char *msg, int msglen)
{
    X16Run *r = run_of(c);
    if (strlen(text) >= sizeof(r->script)) {
        snprintf(msg, msglen, "the typed text is too long");
        return 1;
    }
    if (boot_cold_reset(c, msg, msglen)) {
        return 1;
    }
    if (r->kphase) {
        put_keys(c, -1, -1);
    }
    reset_job(r);
    int n = 0;
    for (const char *p = text; *p; p++) {
        if (*p != '|') {
            r->script[n++] = *p;
        }
    }
    r->script[n] = 0;
    r->job = 2;
    printf("[x16] reset, typing queued for READY\n");
    return 0;
}

// READY (see X16_READY_MS): 1 when the machine can take keys / a program. A job that waits too long is dropped with a notice.
static bool ready_check(CoreCtx *c, X16Run *r)
{
    if (r->ready_at) {
        return r->ran_ms - r->ready_at >= X16_SETTLE_MS;
    }
    if (r->ran_ms < X16_READY_MS) {
        return false;
    }
    uint16_t txt = ram_rd16(c, X16_TXTTAB);
    if (txt >= 0x0400 && txt <= 0x9000 && ram_rd16(c, X16_VARTAB) != 0) {
        r->ready_at = r->ran_ms;
    } else if (r->ran_ms > X16_READY_MS + X16_GIVEUP_MS) {
        r->job = 0;
        sd_back(c);
        tell(c, "The machine did not reach READY: nothing was started (are the ROMs the right ones?)");
    }
    return false;
}

// One step of the typing: the key now down is let go after its hold time, the next character goes down after the gap; a line that ended in RETURN waits (a LOAD until BASIC's
// VARTAB has moved, as BASIC sets it when the load ends; any other line a short time) before the next one starts.
static void type_step(CoreCtx *c, X16Run *r)
{
    uint32_t el = r->ran_ms - r->kt;
    if (r->kphase == 1) {
        if (el >= X16_SHIFT_LEAD_MS) {
            put_keys(c, X16_K_LSHIFT_IDX, r->kidx);
            r->kphase = 2;
            r->kt = r->ran_ms;
        }
        return;
    }
    if (r->kphase == 2) {
        if (el >= X16_KEY_HOLD_MS) {
            put_keys(c, -1, -1);
            r->kphase = 0;
            r->kt = r->ran_ms;
        }
        return;
    }
    if (el < X16_KEY_GAP_MS) {
        return;
    }
    if (r->lwait) {
        bool moved = r->lwait == 1 && ram_rd16(c, X16_VARTAB) != r->vartab0;
        if (r->lwait == 1 ? (!moved && el < X16_LOAD_MAX_MS) : el < X16_LOAD_MIN_MS) {
            return;
        }
        if (moved) {
            r->kt = r->ran_ms;                                // READY. is being printed: a moment more
            r->lwait = 2;
            return;
        }
        r->lwait = 0;
    }
    if (!r->script[r->pos]) {
        r->job = 0;                                           // all typed
        return;
    }
    uint8_t ch = (uint8_t)r->script[r->pos++];
    CbmKey k;
    if (!cbm_key_for(ch, &k)) {
        cbm_key_for('?', &k);                                 // what no key types is the wildcard
    }
    r->kidx = k.idx;
    r->kshift = k.shift;
    r->kt = r->ran_ms;
    if (ch == '\r') {
        // a line that starts with LOAD (the line just typed ends here): BASIC's VARTAB moves when the load ends
        int s = r->pos - 2;
        while (s > 0 && r->script[s - 1] != '\r') {
            s--;
        }
        r->lwait = !strncmp(r->script + s, "LOAD", 4) ? 1 : 2;
        r->vartab0 = ram_rd16(c, X16_VARTAB);
    }
    if (k.shift) {
        put_keys(c, X16_K_LSHIFT_IDX, -1);
        r->kphase = 1;
    } else {
        put_keys(c, k.idx, -1);
        r->kphase = 2;
    }
}

// The service's half (polled while the machine runs).
static void run_service(CoreCtx *c)
{
    X16Run *r = run_of(c);
    if (!r->job) {
        if (r->kphase) {                                      // a reset ended the job with a key down: let go
            put_keys(c, -1, -1);
            r->kphase = 0;
        }
        return;
    }
    uint32_t now = c->io->now_ms();
    if (r->last_ms) {
        uint32_t dt = now - r->last_ms;
        r->ran_ms += dt > 200 ? 100 : dt;                     // a gap is the menu's: the machine did not run in it
    }
    r->last_ms = now;
    if (r->job == 1) {
        if (!ready_check(c, r) || r->job != 1) {
            return;
        }
        sd_back(c);                                           // CMDR-DOS finds the card at the program's first access
        char msg[200];
        msg[0] = 0;
        X16Placed res;
        if (place_prg(c, r->size, r->p00, &res, msg, sizeof(msg))) {
            r->job = 0;
            tell(c, msg);
            return;
        }
        if (res.basic) {
            snprintf(r->script, sizeof(r->script), "RUN\r");
        } else {
            snprintf(r->script, sizeof(r->script), "SYS%u\r", (unsigned)res.start);
        }
        printf("[x16] %s: $%04X-$%04X, %s\n", r->name, res.load, (unsigned)(res.end - 1) & 0xFFFF, res.basic ? "RUN" : "SYS");
        snprintf(r->program, sizeof(r->program), "%s", r->name);
        r->job = 2;
        r->pos = 0;
        r->kt = r->ran_ms;
        return;
    }
    if (!ready_check(c, r) || r->job != 2) {
        return;                                               // a typed script: the first key waits for READY (a placed program has seen it)
    }
    type_step(c, r);
}

static int op_run(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    return run_queue(c, a.s(0), o.msg, o.msglen) ? OPE_FAILED : OPE_OK;
}
// Load PRG: the bytes go in as the machine is (no reset, nothing typed); a BASIC program is relinked to TXTTAB and its pointers follow.
static int op_load(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    uint32_t size;
    X16Placed res;
    if (read_prg(c, a.s(0), &size, o.msg, o.msglen) || place_prg(c, size, is_p00(a.s(0)), &res, o.msg, o.msglen)) {
        return OPE_FAILED;
    }
    fs_short_name(run_of(c)->program, sizeof(run_of(c)->program), base_name(a.s(0)));
    printf("[x16] %s: $%04X-$%04X loaded%s\n", base_name(a.s(0)), res.load, (unsigned)(res.end - 1) & 0xFFFF, res.basic ? " (BASIC, not started)" : "");
    return OPE_OK;
}
static const ArgSpec path_arg[] = { ARG_PATH("path") };
// Mount folder and run (issue #8): the program's folder becomes the SD card, then as Run PRG. The program finds its files on device 8, in the root.
static int op_dir_run(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    char dir[FS_PATH_MAX];
    uint32_t size;
    snprintf(dir, sizeof(dir), "%s", a.s(0));
    char *sl = strrchr(dir, '/');
    if (!sl || sl == dir) {
        snprintf(o.msg, o.msglen, "The program is not in a folder of a medium.");
        return OPE_FAILED;
    }
    sl[1] = 0;                                                // "<folder>/" and no size: the engine's form of a folder with the default size
    if (read_prg(c, a.s(0), &size, o.msg, o.msglen) || sec_mount_folder(c, 0, dir, o.msg, o.msglen) || run_queue(c, a.s(0), o.msg, o.msglen)) {
        return OPE_FAILED;
    }
    c->io->wr(X16_SD_MOUNT, 0);
    run_of(c)->sd_off = true;
    return OPE_OK;
}
// Mount folder as SD card: "<folder>/<size in GB>" (the size can be empty). With a reset: CMDR-DOS keeps what it knows of the card before (its free cluster search, the open directory) and would
// write that onto the new one.
static int op_mount_folder(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    x16_sd_forget();
    if (sec_mount_folder(c, 0, a.s(0), o.msg, o.msglen)) {
        return OPE_FAILED;
    }
    char m[200];
    snprintf(m, sizeof(m), "SD card: %s", o.msg);
    if (boot_cold_reset(c, o.msg, o.msglen)) {
        return OPE_FAILED;
    }
    snprintf(o.msg, o.msglen, "%s", m);
    return OPE_OK;
}
// Mount folder as disk: "<folder>/<disk name>"; the drive library mounts the image x16_dirdisk.cc makes of the folder, read only.
static int op_folder_disk(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    char dir[FS_PATH_MAX], img[FS_PATH_MAX], spec[FS_PATH_MAX + 4];
    snprintf(dir, sizeof(dir), "%s", a.s(0));
    char *sl = strrchr(dir, '/');
    if (!sl || sl == dir) {
        snprintf(o.msg, o.msglen, "Choose a folder on a medium.");
        return OPE_FAILED;
    }
    *sl = 0;
    c->fs = x16_dirdisk_fs(c->fs);
    if (!x16_dirdisk_path(dir, sl + 1, img, sizeof(img))) {
        snprintf(o.msg, o.msglen, "The folder's path is too long.");
        return OPE_FAILED;
    }
    snprintf(spec, sizeof(spec), "ro %s", img);
    if (cbm1541_slot_mount(c, spec, o.msg, o.msglen)) {
        return OPE_FAILED;
    }
    const char *n = x16_dirdisk_notice();
    if (n) {
        tell(c, n);
    }
    return OPE_OK;
}
// The disk name the menu suggests: the folder's own, sixteen characters at most.
static const char *folder_name(CoreCtx *c)
{
    static char t[17];
    const char *sl = strrchr(c->media_dir, '/');
    snprintf(t, sizeof(t), "%s", sl ? sl + 1 : "");
    return t;
}
static const ArgSpec folder_arg[] = { ARG_STRING("path", 255) };
static const char *prg_name(CoreCtx *c) { return run_of(c)->program[0] ? run_of(c)->program : 0; }
static const char *prg_pending(CoreCtx *c) { return run_of(c)->job ? (run_of(c)->job == 2 ? "type" : "run") : 0; }

// ---- control ------------------------------------------------------------------------------------------------------------------
static int x16_init(CoreCtx *c, char *, int)
{
    x16_sd_forget();
    X16State *s = x16_state(c);
    c->fs = x16_dirdisk_fs(c->fs);                            // before the drive is made and the stored mounts are restored
    sd_back(c);
    s->job.job = 0;                                           // a reset ends a program or a typed script that was still waiting (a key still down is let go by the service)
    s->hold = true;                                           // run stays: a cold reset restarts the machine on the ROM that is in the DDR2;
    write_ctrl(c);                                            // the ROM put op clears run itself while it loads (reload)
    c->io->mode_reset(true);
    return 0;
}

// The release: the machine runs only with the ROM in (run = 1, reset = 0 in one write).
static int x16_release(CoreCtx *c, char *msg, int msglen)
{
    X16State *s = x16_state(c);
    if (!s->run) {
        snprintf(msg, msglen, "ROM is not in the core: the machine stays held");
        return 1;
    }
    s->hold = false;
    write_ctrl(c);
    c->io->mode_reset(false);
    return 0;
}

// The SD card's sector mailbox (issue #9). The poll task calls the service once per period, also in a burst, so one round of sec_service() was one sector per period. A program that loads
// asks for the next sector 1 to 2 ms after the last one: stay for it, SD_NEXT_MS after each sector and SD_STAY_MS at most (the menu loop is lower and gets its turn between two calls).
enum { SD_NEXT_MS = 4, SD_STAY_MS = 16, SD_LOOKS = 200000 };   // SD_LOOKS: an end without a clock
static bool sd_serve(CoreCtx *c)
{
    int n = 0;
    while (n < 16 && x16_sd_request(c)) {
        n++;
    }
    if (!n) {
        return x16_sd_ahead(c);                               // nothing asked for since the last round: the program computes, read one piece on for it
    }
    const uint32_t t0 = c->io->now_ms();
    uint32_t last = t0;
    for (int looks = 0; looks < SD_LOOKS; looks++) {
        const uint32_t now = c->io->now_ms();
        if (now - last >= SD_NEXT_MS || now - t0 >= SD_STAY_MS) {
            break;
        }
        if (x16_sd_request(c)) {                              // no piece ahead in here: the next request is a millisecond away and would wait for it
            last = c->io->now_ms();
        }
    }
    return true;
}

static int op_service(CoreCtx *c, const OpArgs &, OpOut &o)
{
    engines_of(c);
    pad_pace(c);                                              // the USB pads every period
    mouse_sink_pace(c);                                       // the USB mouse: a delta pair per interval into X16_MOUSE_DX/DY (the SMC makes PS/2 packets of it)
    if (sd_serve(c)) {                                        // the SD card: a card is read sector after sector, call again at once
        o.more = true;
    }
    sec_idle(c);                                              // the idle sync of a written image
    if (const char *n = x16_fatdir_notice()) {                // what the folder card could not save
        tell(c, n);
    }
    if (const char *n = x16_sd_notice()) {                    // its medium does not answer
        tell(c, n);
    }
    run_service(c);                                           // Run PRG / Mount & Run: waits for READY while the machine runs, places the program, types
    if (cbm1541_service(c)) {                                 // the 1541's write-back and poll (T104.1 D15)
        o.more = true;
    }
    return OPE_OK;
}

// Run Disk / Mount & Run (the library's text, LOAD"*",<id> / RUN): reset, and at READY the keys are pressed through the C64 key matrix (CoreIo::matrix_keys), which
// x16_keys.v turns into X16 key events for the KERNAL. The disk is mounted already (the drive library does that first).
static int op_type(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    return script_queue(c, a.s(0), o.msg, o.msglen) ? OPE_FAILED : OPE_OK;
}
static const ArgSpec text_arg[] = { ARG_STRING("text", 63) };
// Choose an SD image and start over with it (the KERNAL looks for the card at boot).
static int op_mount_reset(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    x16_sd_forget();
    if (sec_mount(c, 0, a.s(0), o.msg, o.msglen)) {
        return OPE_FAILED;
    }
    return boot_cold_reset(c, o.msg, o.msglen) ? OPE_FAILED : OPE_OK;
}
static const ArgSpec mount_args[] = { ARG_PATH("path") };

static const SectorMediaSpec sd_card = {
    "SD", 1, X16_SD_MOUNT, 8, X16_FEAT, 0x01, X16_MBOX_STATUS, X16_MBOX_LBA, X16_MBOX_DONE, X16_W_STAGE, 1000, 0xF0,
};
static const OpBind file_bind[] = { B_FILE("path") };
static const FileAction prg_actions[] = {
    { "Run PRG", "x16.run_prg", file_bind, 1, true, 0, 0 },
    { "Load PRG (no reset, no start)", "x16.load_prg", file_bind, 1, false, 0, 0 },
    { "Mount folder and run", "x16.mount_dir_run", file_bind, 1, true, 0, 0 },
};
static const OpBind sd0[] = { B_INT("unit", 0) };
static const OpBind mnt_reset[] = { B_FILE("path") };
static const OpBind mnt[] = { B_FILE("path"), B_INT("unit", 0) };

static const OpBind mnt_folder[] = { B_TEXT("path") };
#define X16_NTASKS (6 + CBM1541_NTASKS)                  // Reset and Restart Core are rows of the base (SDK 0.9.0, T366)
static const Task tasks[X16_NTASKS] = {
    { "Show frame stats",   "x16.stats",           0, 0, false },
    { "Eject the SD image", "sectors.eject",       sd0, 1, false },
    { "Map buttons, pad 1", "menu.pad_map_1",      0, 0, false, 0, 0, false, 0, "input" },
    { "Map buttons, pad 2", "menu.pad_map_2",      0, 0, false, 0, 0, false, 0, "input" },
    CBM1541_TASKS,
    { "Mount folder as SD card", "x16.mount_folder", mnt_folder, 1, true, "Size of the card in GB", "sectors.folder.offer", true, "Use this folder" },
    { "Mount folder as disk", "x16.mount_folder_disk", mnt_folder, 1, false, "Name of the disk", "x16.folder.name", true, "Use this folder" },
};

static const FileAction img_actions[] = {
    { "Mount SD image and reset", "x16.mount_reset", mnt_reset, 1, true },
    { "Mount SD image",           "sectors.mount",   mnt,       2, false },
};
// The disk images, the library's own tables (the repo's T206 rule: the same Run Disk beside Mount Disk in every core, with a type_op).
static const FileType filetypes[] = {
    { ".prg", prg_actions, 3 }, { ".p00", prg_actions, 3 },
    { ".img", img_actions, 2 }, { ".bin", img_actions, 2 }, { ".sdcard", img_actions, 2 },
    CBM1541_FILETYPES,
};
static const MediaSlot media[] = {
    { "Program", "x16.program", 0, 0, 0 },
    { "SD", "x16.sd.image", "sectors.eject", sd0, 1, 0, ".img,.bin,.sdcard", "Mount SD image", "Mount folder as SD card", "Mount folder as SD card" },
    // CBM1541_MEDIA with the folder in the lists
    { "Drive {Drive Bus ID}:", "drive.drive_a.image", "drive.eject", c1541_bind_slot, 1, 0, ".d64,.g64", "Mount Disk",
      "Mount folder as disk,Create blank D64,Create blank G64", "Mount folder as disk,Save Disk as D64,Save Disk as G64,Reset Drive" },
};

static void x16_register(OpRegistry &r)
{
    sec_set_folderhd(x16_fatdir_table());                     // the sector engine's folder disk is the FAT32 card (the Amiga's library folderhd is not linked here)
    r.contributor("x16");
    r.add_op("x16.put_rom", rom_arg, 1, op_put_rom);
    r.add_op("x16.set_cpu", bit_arg, 1, op_cpu);
    r.add_op("x16.set_speed", speed_arg, 1, op_speed);
    r.add_op("x16.set_vpace", bit_arg, 1, op_vpace);
    r.add_op("x16.stats", 0, 0, op_stats);
    r.add_op("x16.set_hiram", ram_arg, 1, op_hiram);
    r.add_op("x16.set_video", bit_arg, 1, op_video);
    r.add_op("x16.mount_reset", mount_args, 1, op_mount_reset);
    r.add_op("x16.service", 0, 0, op_service);
    r.add_op("x16.type_script", text_arg, 1, op_type);
    r.add_op("x16.run_prg", path_arg, 1, op_run);
    r.add_op("x16.load_prg", path_arg, 1, op_load);
    r.add_op("x16.mount_dir_run", path_arg, 1, op_dir_run);
    r.add_op("x16.mount_folder", folder_arg, 1, op_mount_folder);
    r.add_op("x16.mount_folder_disk", folder_arg, 1, op_folder_disk);
    r.add_op("x16.set_jiffy", bit_arg, 1, op_jiffy);
    r.add_state("x16.folder.name", folder_name);
    r.add_state("x16.program", prg_name);
    r.add_state("x16.pending", prg_pending);
    r.add_state("x16.sd.image", sec_state<0>);
    cbm1541_register(r);
    diag_register(r);                                         // F8's Bug report: SDK 0.10.x leaves it out of a core that registers its own operations (MultiCore #563). Goes when the SDK does it: twice is refused.
}

// The USB mouse as counters (mousesink.h): DY commits the pair, the SMC (x16_smc.v) turns the deltas into PS/2 packets for the KERNAL (step 127 = one PS/2 packet)
static const MouseSinkSpec mouse = { X16_MOUSE_DX, X16_MOUSE_DY, X16_MOUSE_BTN, 4000, 127, 2, MOUSE_COUNTERS };
// "iec", "drive_a": the C64U's 1541 (drive_l2) is on the IEC bus of the core (layer2_x16.v), served by the cbm1541 library
static const char *const caps[] = { "pad", "sdcard", "mouse", "iec", "drive_a" };

extern const CoreDesc x16_desc;
const CoreDesc x16_desc = {
    { 'X', '1', '6', '_' },
    "Commander X16",
    "Commander X16",
    "X16",
    "x16",
    "X16 Settings",
    1,
    roms, 2,
    settings, X16_NSETTINGS,
    tasks, X16_NTASKS,
    filetypes, 5 + CBM1541_NFILETYPES,
    media, 3,
    // 640 x 480 at scale 2 is 1280 x 960, centred on 1920 x 1080: x0 = 320, y0 = 60
    { 640, 480, 2, 320, 60, 0x01000000u + X16_W_FB, X16_FB_STRIDE_V, 4, X16_FB_LATEST, X16_FRAME_SEQ, X16_FB_BASE, X16_FB_STRIDE },
    { X16_CTRL, X16_CTRL_PAUSE, 200 },
    x16_init, x16_release, 0, 5,
    // 4 ms (issue #9): the machine stands still while a sector it waits for has not been noticed. The poll task sleeps in 5 ms ticks: 16 ms were 15 to 20, 4 ms are at most 5.
    "x16.service", 4, false,
    0, 0,
    x16_register,
    caps, 5,
    false,
    0, 0, 0, 0, 0, &sd_card, &mouse, 0, "x16.type_script", "x16.run_prg", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,     // id_shared ... own_volume (sector_media is the sixth; fbwin, type_op, run_op follow the mouse)
    &pad_spec,
    0, false,                                  // live_ms, menu_first
    cbm1541_media_flush, cbm1541_media_pending,   // the drive's write-back
    &cbm1541_mount_slots,                      // Drive A (the SD card is the sector media, mediamounts.cc counts both)
    &hk_console,                               // the default hotkey map (hk_defaults.h)
};
