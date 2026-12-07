// The ID is "X16_": desc_check refuses a space (char < 33), so x16_regs.v must answer "X16_" (bytes 000-003), not "X16 ".
// The Commander X16 descriptor (a LARGE core, flat bitstream, generic application): the person supplies rom.bin (256 KiB in current releases, 512 KiB
// also accepted) and nothing else. The image goes into the core through the host's ROM aperture in 8 KiB slots (x16_win.v: the app writes each slot at
// offset 0 of the BASIC block, WBADD = slot * 0x20 places it at slot * 8 KiB of the core's DDR2 ROM area, coherent with the CPU's cache) with the machine
// held; every slot is read back and a mismatch fails the load. The register block is cores/x16/rtl/trx/x16_regs.v, the picture the core's own frame writer
// (640 x 480 RGB565, four buffers) which the host's pixel layer shows (x16_regs.h has the numbers the gateware must match). The USB pads are the register
// pair per player that the pad service writes (pad.h): the core's x16_pad turns them into the SNES pads on the joystick port.
// The settings CPU and Speed are bits of CTRL, but CTRL also holds the reset and run bits, so they are written by operations of this file from its own
// copy of the byte, not by the generic register-bit binding (that one would write the whole byte from the settings alone and release the machine).
#include "hk_defaults.h"
#include "ctx.h"
#include "memops.h"
#include "boot.h"
#include "x16_regs.h"
#include "cores.h"
#include "engines.h"
#include "pad.h"
#include "sectors.h"
#include "mousesink.h"
#include "cbm1541.h"
#include "cbm1541_desc.h"
#include <stdio.h>
#include <string.h>

struct X16State {
    uint8_t cpu;            // 0 = 65C02, 1 = 65C816
    uint8_t speed;          // 0 = 8 MHz, 1 = 10 MHz, 2 = Fast (20 MHz enables, ~16 MHz effective)
    uint8_t hiram;          // 0 = 512K, 1 = 1MB, 2 = 2MB banked RAM (CTRL b6:5, applied at the core's reset)
    bool hold;              // the reset is held
    bool run;               // the ROM is in the core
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
static int op_hiram(CoreCtx *c, const OpArgs &a, OpOut &) { x16_state(c)->hiram = (uint8_t)a.i(0); write_ctrl(c); return OPE_OK; }
static const ArgSpec bit_arg[] = { ARG_INT("value", 0, 1) };
static const char *const cpu_names[] = { "65C02", "65C816" };
static const char *const speed_names[] = { "8 MHz", "10 MHz", "Fast (~18 MHz)" };   // Fast = 20 MHz clock enables; measured effective ~16.6 MHz (cores/x16/sim/run_perf.sh)
static const ArgSpec speed_arg[] = { ARG_INT("value", 0, 2) };
static const ArgSpec ram_arg[] = { ARG_INT("value", 0, 2) };
static const char *const hiram_names[] = { "512K", "1MB", "2MB" };
static const char *const padmap_names[] = { "Default", "Custom" };
// The 1541 (the cbm1541 library's settings, cbm1541_desc.h) with one change: the Drive Bus ID defaults to 9 (index 1), because the X16's DOS keeps device 8 for the SD card.
// The library writes the number into the drive ($77/$78 of its RAM image and the hardware address register), so 8 .. 11 can be chosen; 8 only works without an SD image.
static const Setting settings[] = {
    { "CPU",     cpu_names,    2, 0, WHEN_RESET, "x16.set_cpu" },
    { "Speed",   speed_names,  3, 0, WHEN_LIVE,  "x16.set_speed" },
    { "Pad map", padmap_names, 2, 0, WHEN_LIVE,  "pad.set_map" },
    { "High RAM", hiram_names, 3, 0, WHEN_RESET, "x16.set_hiram" },
    { "Drive",           c1541_on_names,   2, 1, WHEN_LIVE, "drive.set_power",      0 },
    { "Drive Bus ID",    c1541_id_names,   4, 1, WHEN_LIVE, "drive.set_bus_id",     0 },
    { "Extra RAM",       c1541_on_names,   2, 0, WHEN_LIVE, "drive.set_ram",        0 },
    { "Disk swap delay", c1541_swap_names, 10, 0, WHEN_LIVE, "drive.set_swap_delay", 0 },
    { "LED Load Indicator", c1541_led_names, 2, 0, WHEN_LIVE, "led.load", 0 },
};
#define X16_NSETTINGS ((int)(sizeof(settings) / sizeof(settings[0])))

// The pad word's bit n is the button n of x16_pad.v: Up Down Left Right B Y Select Start A X L R. The default map is the SNES layout printed on the pad.
static const char *const pad_names[12] = { "Up", "Down", "Left", "Right", "B", "Y", "Select", "Start", "A", "X", "L", "R" };
static const uint8_t pad_def[12] = { PAD_SRC_UP, PAD_SRC_DOWN, PAD_SRC_LEFT, PAD_SRC_RIGHT, PAD_D3_BOTTOM, PAD_D3_LEFT, PAD_D3_SELECT, PAD_D3_START,
                                     PAD_D3_RIGHT, PAD_D3_TOP, PAD_D3_L, PAD_D3_R };
static const PadSpec pad_spec = { { X16_PAD1, X16_PAD2 }, 12, pad_names, pad_def };

// ---- the ROM ------------------------------------------------------------------------------------------------------------------
static void set_slot(CoreCtx *c, uint32_t slot)
{
    uint32_t wb = slot * X16_SLOT_WB;
    c->io->wr(X16_WBADD, (uint8_t)wb);
    c->io->wr(X16_WBADD + 1, (uint8_t)(wb >> 8));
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
    return OPE_OK;
}
static const ArgSpec rom_arg[] = { ARG_BLOB("data") };

static const RomSpec roms[2] = {
    { "ROM", { "rom.bin", 0 }, { X16_ROM_256K, X16_ROM_512K, 0 }, true, 0, "x16.put_rom" },
    CBM1541_ROM,                                              // optional: without it the machine runs and the virtual drive stays absent
};

// ---- control ------------------------------------------------------------------------------------------------------------------
static int x16_init(CoreCtx *c, char *, int)
{
    X16State *s = x16_state(c);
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

static int op_service(CoreCtx *c, const OpArgs &, OpOut &o)
{
    engines_of(c);
    pad_pace(c);                                              // the USB pads every period
    mouse_sink_pace(c);                                       // the USB mouse: a delta pair per interval into X16_MOUSE_DX/DY (the SMC makes PS/2 packets of it)
    if (sec_service(c, 16)) {                                 // the SD card's sector mailbox: a card is read sector after sector, call again at once
        o.more = true;
    }
    sec_idle(c);                                              // the idle sync of a written image
    if (cbm1541_service(c)) {                                 // the 1541's write-back and poll (T104.1 D15)
        o.more = true;
    }
    return OPE_OK;
}

// The text the library types for Run Disk / Mount & Run (LOAD"*",<id>): the X16 core has no keystroke injection yet (the keyboard is the host's scan through the SMC model), so
// the operation says so; the T206 rule of the repo wants the descriptor to have a type_op. The disk itself mounts as usual: LOAD"*",9 by hand.
static int op_type(CoreCtx *, const OpArgs &, OpOut &o)
{
    snprintf(o.msg, o.msglen, "The X16 core cannot type for you yet: mount the disk, then LOAD\"$\",9 on the machine.");
    return OPE_FAILED;
}
static const ArgSpec text_arg[] = { ARG_STRING("text", 63) };
// Choose an SD image and start over with it (the KERNAL looks for the card at boot).
static int op_mount_reset(CoreCtx *c, const OpArgs &a, OpOut &o)
{
    if (sec_mount(c, 0, a.s(0), o.msg, o.msglen)) {
        return OPE_FAILED;
    }
    return boot_cold_reset(c, o.msg, o.msglen) ? OPE_FAILED : OPE_OK;
}
static const ArgSpec mount_args[] = { ARG_PATH("path") };

static const SectorMediaSpec sd_card = {
    "SD", 1, X16_SD_MOUNT, 8, X16_FEAT, 0x01, X16_MBOX_STATUS, X16_MBOX_LBA, X16_MBOX_DONE, X16_W_STAGE, 1000, 0xF0,
};
static const OpBind sd0[] = { B_INT("unit", 0) };
static const OpBind mnt_reset[] = { B_FILE("path") };
static const OpBind mnt[] = { B_FILE("path"), B_INT("unit", 0) };

static const Task tasks[5 + CBM1541_NTASKS] = {
    { "Reset",              "machine.cold_reset",  0, 0, true },
    { "Reload ROMs, reset", "machine.reload_roms", 0, 0, true },
    { "Eject the SD image", "sectors.eject",       sd0, 1, false },
    { "Map buttons, pad 1", "menu.pad_map_1",      0, 0, false, 0, 0, false, 0, "input" },
    { "Map buttons, pad 2", "menu.pad_map_2",      0, 0, false, 0, 0, false, 0, "input" },
    CBM1541_TASKS,
};

static const FileAction img_actions[] = {
    { "Mount SD image and reset", "x16.mount_reset", mnt_reset, 1, true },
    { "Mount SD image",           "sectors.mount",   mnt,       2, false },
};
// The disk images, the library's own tables (the repo's T206 rule: the same Run Disk beside Mount Disk in every core, with a type_op).
static const FileType filetypes[] = {
    { ".img", img_actions, 2 }, { ".bin", img_actions, 2 }, { ".sdcard", img_actions, 2 },
    CBM1541_FILETYPES,
};
static const MediaSlot media[] = {
    { "SD", "x16.sd.image", "sectors.eject", sd0, 1, 0, ".img,.bin,.sdcard", "Mount SD image", 0, 0 },
    CBM1541_MEDIA,
};

static void x16_register(OpRegistry &r)
{
    r.contributor("x16");
    r.add_op("x16.put_rom", rom_arg, 1, op_put_rom);
    r.add_op("x16.set_cpu", bit_arg, 1, op_cpu);
    r.add_op("x16.set_speed", speed_arg, 1, op_speed);
    r.add_op("x16.set_hiram", ram_arg, 1, op_hiram);
    r.add_op("x16.mount_reset", mount_args, 1, op_mount_reset);
    r.add_op("x16.service", 0, 0, op_service);
    r.add_op("x16.type_script", text_arg, 1, op_type);
    r.add_state("x16.sd.image", sec_state<0>);
    cbm1541_register(r);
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
    tasks, 5 + CBM1541_NTASKS,
    filetypes, 3 + CBM1541_NFILETYPES,
    media, 2,
    // 640 x 480 at scale 2 is 1280 x 960, centred on 1920 x 1080: x0 = 320, y0 = 60
    { 640, 480, 2, 320, 60, 0x01000000u + X16_W_FB, X16_FB_STRIDE_V, 4, X16_FB_LATEST, X16_FRAME_SEQ, X16_FB_BASE, X16_FB_STRIDE },
    { X16_CTRL, X16_CTRL_PAUSE, 200 },
    x16_init, x16_release, 0, 5,
    "x16.service", 16, false,
    0, 0,
    x16_register,
    caps, 5,
    false,
    0, 0, 0, 0, 0, &sd_card, &mouse, 0, "x16.type_script", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,     // id_shared ... own_volume (sector_media is the sixth; fbwin, type_op, run_op follow the mouse)
    &pad_spec,
    0, false,                                  // live_ms, menu_first
    cbm1541_media_flush, cbm1541_media_pending,   // the drive's write-back
    &cbm1541_mount_slots,                      // Drive A (the SD card is the sector media, mediamounts.cc counts both)
    &hk_console,                               // the default hotkey map (hk_defaults.h)
};
