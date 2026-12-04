// The Commander X16 descriptor (coreapp/cores/x16.cc) against a model of the core's register block (x16_regs.v: ID, CTRL 0A0, WBADD 0A4/0A5) and of the
// ROM window (x16_win.v: the BASIC block's 8 KiB at offset 0 land at wbadd * 256 of the core's ROM area). Checks: the identity and the descriptor numbers; a
// ROM of 256 KiB (and 512 KiB) goes in slot by slot, WBADD = slot * 0x20, and the start leaves CTRL = run only (reset 0); a wrong size is refused; a
// window that stores one byte wrong fails the load with the slot named and the machine stays held; CPU and Speed change only their own CTRL bit and keep
// reset and run; the pad registers are the SNES pair. No ROM byte of any machine is here: every image is a pattern made in this file.
#include <functional>
#include <string>
#include <vector>
#include "check.h"
#include "fakes.h"
#include "boot.h"
#include "cores.h"
#include "ops_glue.h"
#include "pad.h"
#include "mousesink.h"
#include "engines.h"
#include "x16_regs.h"

const CoreDesc *const core_table[] = { &x16_desc, 0 };

struct X16Io : FakeIo {
    std::vector<uint8_t> core_rom = std::vector<uint8_t>(524288, 0xEE);
    int corrupt_at = -1;                                   // a byte of the core's ROM area that the window stores wrong
    std::vector<uint32_t> slots;                           // WBADD at every rom_write
    bool released_without_run = false;
    uint32_t wbadd() { return regs[X16_WBADD] | ((uint32_t)(regs[X16_WBADD + 1] & 7) << 8); }
    void rom_write(uint32_t off, const void *p, uint32_t n)
    {
        slots.push_back(wbadd());
        uint32_t base = wbadd() * 256 + off;
        memcpy(&core_rom.at(base), p, n);
        if (corrupt_at >= (int)base && corrupt_at < (int)(base + n)) core_rom[corrupt_at] ^= 0x10;
    }
    void rom_read(uint32_t off, void *p, uint32_t n) { memcpy(p, &core_rom.at(wbadd() * 256 + off), n); }
    void mode_reset(bool on)
    {
        FakeIo::mode_reset(on);
        if (!on && !(regs[X16_CTRL] & X16_CTRL_RUN)) released_without_run = true;
    }
};

struct Ui : BootUi {
    std::vector<std::string> msgs;
    int n = 0;
    std::function<void(int)> hook;                         // runs at every pass of the wait loop: the person fixes the card
    void message(const char *, const char *m, bool) { msgs.push_back(m); }
    void clear() { }
    void tick() { if (++n > 50) { printf("FAIL boot_start kept waiting\n"); exit(1); } if (hook) hook(n); }
};

struct Rig {
    X16Io io;
    FakeFs fs;
    CoreCtx c;
    Settings *st;
    Rig()
    {
        memset(&c, 0, sizeof(c));
        c.desc = &x16_desc; c.io = &io; c.fs = &fs;
        snprintf(c.cor_path, sizeof(c.cor_path), "/SD/cores/x16.cor");
        st = new Settings(x16_desc.settings, x16_desc.nsettings, x16_desc.store, &fs, "", 0);
        st->load();
        c.settings = st;
    }
    ~Rig() { delete st; }
    bool boot(Ui *ui) { return boot_start(&c, ui) == BOOT_RUNNING; }
    uint8_t ctrl() { return io.regs[X16_CTRL]; }
    int call(const char *op, int v) { OpIn in = in_int("value", v); OpResult r; memset(&r, 0, sizeof(r)); return ops_call(&c, op, &in, 1, &r); }
};

static std::vector<uint8_t> image(size_t n)
{
    std::vector<uint8_t> v(n);
    for (size_t i = 0; i < n; i++) v[i] = (uint8_t)(i * 7 + (i >> 8) * 13 + (i >> 13) + 1);
    return v;
}
#define ROMPATH "/SD/cores/x16/roms/rom.bin"

int main()
{
    CHECK(!memcmp(x16_desc.id, "X16_", 4));
    CHECK_STR(x16_desc.cor_name, "Commander X16");
    CHECK_STR(x16_desc.folder, "x16");
    CHECK_EQ(x16_desc.nroms, 2);                              // rom.bin and the optional 1541 ROM
    CHECK(!x16_desc.roms[1].required);
    CHECK_STR(x16_desc.roms[1].names[0], "1541.rom");
    // the virtual 1541: capabilities, the Drive Bus ID default 9 (device 8 is the SD card's), the drive's media slot and mount slot
    CHECK_EQ(x16_desc.ncaps, 5);
    CHECK_STR(x16_desc.caps[3], "iec");
    CHECK_STR(x16_desc.caps[4], "drive_a");
    {
        int bus = -1;
        for (int i = 0; i < x16_desc.nsettings; i++) {
            if (!strcmp(x16_desc.settings[i].key, "Drive Bus ID")) {
                bus = i;
            }
        }
        CHECK(bus >= 0);
        if (bus >= 0) {
            CHECK_EQ(x16_desc.settings[bus].def, 1);
            CHECK_STR(x16_desc.settings[bus].values[x16_desc.settings[bus].def], "9");
        }
    }
    CHECK(x16_desc.mount_slots != 0);
    CHECK_EQ(x16_desc.nmedia, 2);
    CHECK(x16_desc.roms[0].required);
    CHECK_STR(x16_desc.roms[0].names[0], "rom.bin");
    CHECK_EQ(x16_desc.roms[0].sizes[0], 262144u);
    CHECK_EQ(x16_desc.roms[0].sizes[1], 524288u);
    CHECK_EQ(x16_desc.video.w, 640u);
    CHECK_EQ(x16_desc.video.x0, (1920 - 640 * x16_desc.video.scale) / 2);
    CHECK_EQ(x16_desc.video.y0, (1080 - 480 * x16_desc.video.scale) / 2);
    CHECK_EQ(x16_desc.pad->nbuttons, 12);
    CHECK_EQ(x16_desc.pad->reg[0], X16_PAD1);
    CHECK_EQ(x16_desc.pad->reg[1], X16_PAD2);

    for (size_t sz : { (size_t)262144, (size_t)524288 }) {
        Rig r;
        std::vector<uint8_t> img = image(sz);
        r.fs.put(ROMPATH, img);
        Ui ui;
        CHECK(r.boot(&ui));
        CHECK(!memcmp(r.io.core_rom.data(), img.data(), sz));                        // every byte in place
        CHECK_EQ(r.io.slots.size(), sz / 8192);
        for (size_t k = 0; k < r.io.slots.size(); k++) CHECK_EQ(r.io.slots[k], k * 0x20u);    // WBADD = slot * 0x20
        CHECK_EQ(r.ctrl(), X16_CTRL_RUN);                                           // released: run 1, reset 0, 65C02, 8 MHz
        CHECK(!r.io.released_without_run);
    }
    {   // a corrupt window: the load fails, the machine stays held and run stays 0
        Rig r;
        r.fs.put(ROMPATH, image(262144));
        r.io.corrupt_at = 3 * 8192 + 5;
        Ui ui;
        ui.hook = [&](int n) {
            if (n == 2) { CHECK(!(r.ctrl() & X16_CTRL_RUN)); CHECK(r.ctrl() & X16_CTRL_HOLD); r.io.corrupt_at = -1; }   // held while it waits; the window is fine now
        };
        CHECK(r.boot(&ui));                                                         // the wait ended with the good window
        CHECK(!r.io.released_without_run);
        bool named = false;
        for (auto &m : ui.msgs) named = named || m.find("slot 3") != std::string::npos;
        CHECK(named);
    }
    {   // a ROM of the wrong size is not taken as the ROM
        Rig r;
        r.fs.put(ROMPATH, image(100000));
        Ui ui;
        ui.hook = [&](int n) {
            CHECK(!(r.ctrl() & X16_CTRL_RUN));
            CHECK(r.io.slots.empty());                                              // nothing was written
            if (n == 3) r.fs.put(ROMPATH, image(262144));                           // the person puts the right file
        };
        CHECK(r.boot(&ui));
        CHECK_EQ(r.io.slots.size(), 32u);
    }
    {   // CPU and Speed: only their own bit moves; reset and run stay
        Rig r;
        r.fs.put(ROMPATH, image(262144));
        Ui ui;
        CHECK(r.boot(&ui));
        CHECK_EQ(r.call("x16.set_speed", 1), OPE_OK);
        CHECK_EQ(r.ctrl(), X16_CTRL_RUN | X16_CTRL_SPEED);
        CHECK_EQ(r.call("x16.set_cpu", 1), OPE_OK);
        CHECK_EQ(r.ctrl(), X16_CTRL_RUN | X16_CTRL_SPEED | X16_CTRL_CPU);
        CHECK_EQ(r.call("x16.set_speed", 2), OPE_OK);          // Fast: b7 only (b2 off)
        CHECK_EQ(r.ctrl(), X16_CTRL_RUN | X16_CTRL_FAST | X16_CTRL_CPU);
        CHECK_EQ(r.call("x16.set_speed", 0), OPE_OK);
        CHECK_EQ(r.ctrl(), X16_CTRL_RUN | X16_CTRL_CPU);
        // High RAM (CTRL b6:5): 0 = 512K, 1 = 1MB, 2 = 2MB; keeps the other bits
        CHECK_EQ(r.call("x16.set_hiram", 1), OPE_OK);
        CHECK_EQ(r.ctrl(), X16_CTRL_RUN | X16_CTRL_CPU | (1 << X16_CTRL_RAM_SHIFT));
        CHECK_EQ(r.call("x16.set_hiram", 2), OPE_OK);
        CHECK_EQ(r.ctrl(), X16_CTRL_RUN | X16_CTRL_CPU | (2 << X16_CTRL_RAM_SHIFT));
        CHECK_EQ(r.call("x16.set_hiram", 0), OPE_OK);
        CHECK_EQ(r.ctrl(), X16_CTRL_RUN | X16_CTRL_CPU);
    }
    {   // the USB mouse: reports through the library, the service op paces them into DX / DY / BTN (x16_regs.v 0E0-0E2); DY commits the pair
        Rig r;
        r.fs.put(ROMPATH, image(262144));
        Ui ui;
        CHECK(r.boot(&ui));
        CHECK(desc_has_capability(&x16_desc, "mouse"));
        CHECK(x16_desc.mouse && x16_desc.mouse->kind == MOUSE_COUNTERS);
        OpResult res;
        memset(&res, 0, sizeof(res));
        CHECK_EQ(ops_call(&r.c, "x16.service", 0, 0, &res), OPE_OK);               // engines_of() configures the sink
        mouse_sink_reset();
        r.io.log.clear();
        CHECK(mouse_sink_usb_report(10, -4, 1));
        CHECK(mouse_sink_usb_report(5, 0, 1));
        int sx = 0, sy = 0, pairs = 0;
        for (int i = 0; i < 20; i++) {
            r.io.delay_ms(16);
            CHECK_EQ(ops_call(&r.c, "x16.service", 0, 0, &res), OPE_OK);
        }
        for (auto &w : r.io.log) {
            if (w.reg == X16_MOUSE_DX) sx += (int8_t)w.v;
            if (w.reg == X16_MOUSE_DY) { sy += (int8_t)w.v; pairs++; }
        }
        CHECK_EQ(sx, 15);
        CHECK_EQ(sy, -4);
        CHECK(pairs >= 1);
        CHECK_EQ(r.io.regs[X16_MOUSE_BTN], 1);
    }
    DONE("test_x16");
}
