// The Commander X16 descriptor (cores/x16/app/lib/x16.cc) against a model of the core's register block (x16_regs.v: ID, CTRL 0A0, WBADD 0A4/0A5) and of the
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
#include "cbm_prg.h"
#include "sectors.h"
#include "x16_sdahead.h"
#include "jiffy_rom.h"

extern const CoreDesc x16_desc;                   // the X16 is its own app (cores/x16/app/lib), cores.h lists the shared app's cores
const CoreDesc *const core_table[] = { &x16_desc, 0 };

struct X16Io : FakeIo {
    std::vector<uint8_t> core_rom = std::vector<uint8_t>(4u << 20, 0xEE);   // the core's DDR2 area below the frame buffers: ROM 0, low RAM 0x080000, banked RAM 0x100000 (the zero page is plain bytes here)
    int corrupt_at = -1;                                   // a byte of the core's ROM area that the window stores wrong
    std::vector<uint32_t> slots;                           // WBADD at every rom_write
    bool released_without_run = false;
    uint32_t wbadd() { return regs[X16_WBADD] | ((uint32_t)(regs[X16_WBADD + 1] & 0x3F) << 8); }   // 14 bit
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

// The X16's side of the SD mailbox: ask() posts a request, the poll task's operation answers it
struct SdRig : Rig {
    uint8_t seq = 0;
    int polls = 0;
    uint64_t reads() { return 1000000 - (uint64_t)fs.read_budget; }
    void service() { OpResult r; memset(&r, 0, sizeof(r)); polls++; ops_call(&c, "x16.service", 0, 0, &r); }
    bool ask(uint32_t lba, bool wr = false)
    {
        seq = (uint8_t)((seq + 1) & 15);
        for (int i = 0; i < 4; i++) io.regs[X16_MBOX_LBA + i] = (uint8_t)(lba >> (8 * i));
        io.regs[X16_MBOX_STATUS] = (uint8_t)(seq << 4 | (wr ? 2 : 0) | 1);
        io.log.clear();
        CHECK(x16_sd_request(&c));
        bool ok = false;
        for (auto &w : io.log) ok = ok || (w.reg == X16_MBOX_DONE && w.v == (uint8_t)(seq << 4));
        io.regs[X16_MBOX_STATUS] = 0;
        return ok;
    }
    const uint8_t *stage() { return &io.ddr[X16_W_STAGE]; }
};
static std::vector<uint8_t> sd_image(uint32_t sectors, uint8_t salt)
{
    std::vector<uint8_t> v((size_t)sectors * 512);
    for (size_t i = 0; i < v.size(); i++) v[i] = (uint8_t)((i / 512) * 7 + (i / 512 >> 8) * 13 + i * 3 + (i >> 5) + salt);
    return v;
}

static std::vector<uint8_t> image(size_t n)
{
    std::vector<uint8_t> v(n);
    for (size_t i = 0; i < n; i++) v[i] = (uint8_t)(i * 7 + (i >> 8) * 13 + (i >> 13) + 1);
    return v;
}
#define ROMPATH "/SD/cores/x16/roms/rom.bin"
#define X16_W_LOWRAM_T 0x080000u                           // the low RAM in the model of the core's DDR2 area (x16_regs.h: the window offsets)
#define X16_TXTTAB_T 0xDFu                                 // BASIC TXTTAB in zero page (x16-rom basic/declare.s)
#define X16_TXTTAB X16_TXTTAB_T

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
    CHECK_EQ(x16_desc.nmedia, 3);                                   // SD, Program, Drive A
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
        // Video system (the 60 Hz recipe): the core's own VID bit follows (1 = 60 Hz, 0 = PAL 50), CTRL and OPT stay, and C64_VIDEOFORMAT is never written (it would move sys_clk)
        CHECK_EQ(r.call("x16.set_video", 1), OPE_OK);
        CHECK_EQ(r.io.regs[X16_VID], 0);
        CHECK_EQ(r.ctrl(), X16_CTRL_RUN | X16_CTRL_CPU);
        CHECK_EQ(r.call("x16.set_video", 0), OPE_OK);
        CHECK_EQ(r.io.regs[X16_VID], 1);
        CHECK_EQ(r.io.vfmt, -1);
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

    // ---- Run PRG, Load PRG, the typed script (issue #7) ----------------------------------------------------------------------------------
    {
        // the keys the application pressed, as text: every matrix write with one key (+ L SHIFT) down is a character; the shift alone and the release are not
        struct Typed {
            std::string s;
            size_t seen = 0;
            void take(X16Io &io)
            {
                for (; seen < io.mx_log.size(); seen++) {
                    const uint8_t *m = io.mx_log[seen].m;
                    int n = 0, key = -1; bool sh = false;
                    for (int i = 0; i < 64; i++) if (m[i / 8] & (1u << (i % 8))) { if (i == 15) sh = true; else { n++; key = i; } }
                    if (n != 1) continue;
                    for (int ch = 1; ch < 256; ch++) {
                        CbmKey k;
                        if (cbm_key_for((uint8_t)ch, &k) && k.idx == key && k.shift == sh) { s += (char)ch; break; }
                    }
                }
            }
        };
        auto basic_prg = [](uint16_t load) {                  // 10 PRINT"HI" / 20 GOTO 10, linked for `load`
            std::vector<uint8_t> v = { (uint8_t)load, (uint8_t)(load >> 8) };
            uint16_t l2 = load + 10, end = load + 18;
            v.insert(v.end(), { (uint8_t)l2, (uint8_t)(l2 >> 8), 10, 0, 0x99, 0x22, 'H', 'I', 0x22, 0 });
            v.insert(v.end(), { (uint8_t)end, (uint8_t)(end >> 8), 20, 0, 0x89, '1', '0', 0 });
            v.insert(v.end(), { 0, 0 });
            return v;
        };
        auto machine_up = [](Rig &r, uint16_t txt) {           // what BASIC's cold start leaves: TXTTAB in zero page, VARTAB
            r.io.core_rom[X16_W_LOWRAM_T + X16_TXTTAB_T] = (uint8_t)txt; r.io.core_rom[X16_W_LOWRAM_T + X16_TXTTAB_T + 1] = (uint8_t)(txt >> 8);
            r.io.core_rom[X16_W_LOWRAM_T + 0x3E1] = 0x03; r.io.core_rom[X16_W_LOWRAM_T + 0x3E2] = 0x08;
        };
        auto serve = [](Rig &r, int ms) { OpResult res; memset(&res, 0, sizeof(res)); for (int i = 0; i < ms / 16; i++) { r.io.delay_ms(16); ops_call(&r.c, "x16.service", 0, 0, &res); } };
        auto runop = [](Rig &r, const char *op, const char *key, const char *v, OpResult *res) { OpIn in = in_str(key, v); memset(res, 0, sizeof(*res)); return ops_call(&r.c, op, &in, 1, res); };
        auto mem16 = [](Rig &r, uint32_t a) { return (unsigned)(r.io.core_rom[a] | (r.io.core_rom[a + 1] << 8)); };

        {   // Run PRG, BASIC: reset, nothing typed before READY (2.0 s + 1.2 s of run time), relinked to TXTTAB, pointers behind it, RUN typed
            Rig r; r.fs.put(ROMPATH, image(262144)); Ui ui; CHECK(r.boot(&ui));
            r.fs.put("/usb0/hi.prg", basic_prg(0x0801));
            int rel0 = r.io.reset_releases;
            OpResult res;
            CHECK_EQ(runop(r, "x16.run_prg", "path", "/usb0/hi.prg", &res), OPE_OK);
            CHECK_EQ(r.io.reset_releases, rel0 + 1);           // the machine was reset
            machine_up(r, 0x0901);                             // TXTTAB = $0901: the program is relinked there
            Typed ty; serve(r, 3000);
            ty.take(r.io);
            CHECK(ty.s.empty());                                // not READY yet (3.0 s < 3.2 s)
            CHECK(mem16(r, X16_W_LOWRAM_T + 0x0901) != 0x090Bu);  // nothing placed yet
            serve(r, 600);
            ty.take(r.io);
            CHECK_EQ(mem16(r, X16_W_LOWRAM_T + 0x0901), 0x090Bu);        // line 1's link: $080B + $0100 (relinked to TXTTAB)
            CHECK_EQ(mem16(r, X16_W_LOWRAM_T + 0x090B), 0x0913u);        // line 2's link
            CHECK_EQ(mem16(r, X16_W_LOWRAM_T + 0x03E1), 0x0915u);        // VARTAB = the end of the program ($0901 + 20)
            CHECK_EQ(mem16(r, X16_W_LOWRAM_T + 0x03E3), mem16(r, X16_W_LOWRAM_T + 0x03E1));
            CHECK_EQ(mem16(r, X16_W_LOWRAM_T + 0x03E5), mem16(r, X16_W_LOWRAM_T + 0x03E1));
            serve(r, 2500);
            ty.take(r.io);
            CHECK_STR(ty.s.c_str(), "RUN\r");
            CHECK(r.io.mx_log.back().m[0] == 0 && r.io.mx_log.back().m[1] == 0);   // every key let go at the end
            const char *st = ops_state(&r.c, "x16.program");
            CHECK(st && !strcmp(st, "hi.prg"));
        }
        {   // Run PRG, machine code: SYS <address>
            Rig r; r.fs.put(ROMPATH, image(262144)); Ui ui; CHECK(r.boot(&ui));
            std::vector<uint8_t> ml = { 0x00, 0x09, 0xA9, 0x01, 0x60 };
            r.fs.put("/usb0/ml.prg", ml);
            OpResult res;
            CHECK_EQ(runop(r, "x16.run_prg", "path", "/usb0/ml.prg", &res), OPE_OK);
            machine_up(r, 0x0801);
            Typed ty; serve(r, 6500); ty.take(r.io);
            CHECK_STR(ty.s.c_str(), "SYS2304\r");
            CHECK_EQ(r.io.core_rom[X16_W_LOWRAM_T + 0x0900], 0xA9);
            CHECK_EQ(r.io.core_rom[X16_W_LOWRAM_T + 0x0902], 0x60);
            CHECK_EQ(mem16(r, X16_W_LOWRAM_T + 0x03E1), 0x0803u);   // BASIC's pointers are not touched for a machine code file
        }
        {   // the machine never says READY (TXTTAB stays 0): nothing is placed or typed, the reason is told, the job ends
            Rig r; r.fs.put(ROMPATH, image(262144)); Ui ui; CHECK(r.boot(&ui));
            r.fs.put("/usb0/hi.prg", basic_prg(0x0801));
            OpResult res;
            CHECK_EQ(runop(r, "x16.run_prg", "path", "/usb0/hi.prg", &res), OPE_OK);
            Typed ty; serve(r, 16000); ty.take(r.io);
            CHECK(ty.s.empty());
            CHECK(r.c.notice_pending);
            CHECK(strstr(r.c.notice, "READY") != 0);
            CHECK(ops_state(&r.c, "x16.pending") == 0);
        }
        {   // refused before the machine is touched: too long, below $0400, past the low RAM, empty
            Rig r; r.fs.put(ROMPATH, image(262144)); Ui ui; CHECK(r.boot(&ui));
            int rel0 = r.io.reset_releases;
            OpResult res;
            std::vector<uint8_t> big(2 + 0x9800, 0x11); big[0] = 0x01; big[1] = 0x08;
            r.fs.put("/usb0/big.prg", big);
            CHECK_EQ(runop(r, "x16.run_prg", "path", "/usb0/big.prg", &res), OPE_FAILED);
            std::vector<uint8_t> low = { 0x00, 0x02, 1, 2, 3 };
            r.fs.put("/usb0/low.prg", low);
            CHECK_EQ(runop(r, "x16.run_prg", "path", "/usb0/low.prg", &res), OPE_FAILED);
            std::vector<uint8_t> hi(2 + 0x200, 0x22); hi[0] = 0x00; hi[1] = 0x9E;
            r.fs.put("/usb0/hi2.prg", hi);
            CHECK_EQ(runop(r, "x16.run_prg", "path", "/usb0/hi2.prg", &res), OPE_FAILED);
            CHECK(strstr(res.msg, "$9E00") != 0);
            CHECK_EQ(runop(r, "x16.run_prg", "path", "/usb0/none.prg", &res), OPE_FAILED);
            CHECK_EQ(r.io.reset_releases, rel0);
            // the largest that fits ($0801-$9EFF): 38655 bytes
            std::vector<uint8_t> fit(2 + 0x9EFF - 0x0801 + 1, 0x33); fit[0] = 0x01; fit[1] = 0x08;
            fit[2] = 0; fit[3] = 0;                          // a BASIC file with an empty first link
            r.fs.put("/usb0/fit.prg", fit);
            CHECK_EQ(runop(r, "x16.load_prg", "path", "/usb0/fit.prg", &res), OPE_OK);
            CHECK_EQ(r.io.core_rom[X16_W_LOWRAM_T + 0x9EFF], 0x33);
        }
        {   // Load PRG: no reset, nothing typed, a BASIC program relinked with its pointers, written in runs through the window (WBADD 0x800 + page)
            Rig r; r.fs.put(ROMPATH, image(262144)); Ui ui; CHECK(r.boot(&ui));
            machine_up(r, 0x0801);
            r.fs.put("/usb0/hi.prg", basic_prg(0x0801));
            int rel0 = r.io.reset_releases;
            r.io.log.clear();
            OpResult res;
            CHECK_EQ(runop(r, "x16.load_prg", "path", "/usb0/hi.prg", &res), OPE_OK);
            CHECK_EQ(r.io.reset_releases, rel0);
            serve(r, 3000);
            Typed ty; ty.take(r.io);
            CHECK(ty.s.empty());
            CHECK_EQ(mem16(r, X16_W_LOWRAM_T + 0x0801), 0x080Bu);
            CHECK_EQ(mem16(r, X16_W_LOWRAM_T + 0x03E1), 0x0815u);   // $0801 + 20
            bool hi8 = false;
            for (auto &w : r.io.log) if (w.reg == X16_WBADD + 1 && (w.v & 0x3F) == 0x08) hi8 = true;   // 0x0800 = low RAM page 0: the high byte of WBADD
            CHECK(hi8);
            CHECK_EQ(r.io.regs[X16_WBADD] | (r.io.regs[X16_WBADD + 1] << 8), 0);   // WBADD back at 0 (the ROM window's idle value)
        }
        {   // Mount & Run / Run Disk: the library's text typed after READY; the RUN waits for the LOAD to end (BASIC's VARTAB moves)
            Rig r; r.fs.put(ROMPATH, image(262144)); Ui ui; CHECK(r.boot(&ui));
            int rel0 = r.io.reset_releases;
            OpResult res;
            CHECK_EQ(runop(r, "x16.type_script", "text", "LOAD\"*\",9|,1\r|RUN\r", &res), OPE_OK);
            CHECK_EQ(r.io.reset_releases, rel0 + 1);
            machine_up(r, 0x0801);
            Typed ty; serve(r, 3000); ty.take(r.io);
            CHECK(ty.s.empty());                                // before READY
            serve(r, 8000); ty.take(r.io);
            CHECK_STR(ty.s.c_str(), "LOAD\"*\",9,1\r");          // the line is typed, RUN waits for the load
            serve(r, 30000); ty.take(r.io);
            CHECK_STR(ty.s.c_str(), "LOAD\"*\",9,1\r");
            r.io.core_rom[X16_W_LOWRAM_T + 0x3E1] = 0x00; r.io.core_rom[X16_W_LOWRAM_T + 0x3E2] = 0x0A;   // the load ended
            serve(r, 3000); ty.take(r.io);
            CHECK_STR(ty.s.c_str(), "LOAD\"*\",9,1\rRUN\r");
            CHECK(r.io.mx_log.back().m[0] == 0 && r.io.mx_log.back().m[7] == 0);
            CHECK(runop(r, "x16.type_script", "text", "THIS IS A TEXT OF MORE THAN SIXTY-THREE KEYS, MUCH TOO LONG FOR THE ARGUMENT", &res) != OPE_OK);
        }
        {   // the descriptor: Run PRG / Load PRG on .prg and .p00, run_op and type_op
            CHECK_STR(x16_desc.run_op, "x16.run_prg");
            CHECK_STR(x16_desc.type_op, "x16.type_script");
            int found = 0;
            for (int i = 0; i < x16_desc.nfiletypes; i++) {
                const FileType &f = x16_desc.filetypes[i];
                if (!strcmp(f.ext, ".prg") || !strcmp(f.ext, ".p00")) {
                    found++;
                    CHECK_EQ(f.nactions, 3);
                    CHECK_STR(f.actions[2].op, "x16.mount_dir_run");
                    CHECK_STR(f.actions[0].label, "Run PRG");
                    CHECK_STR(f.actions[0].op, "x16.run_prg");
                    CHECK(f.actions[0].closes_menu);
                    CHECK_STR(f.actions[1].op, "x16.load_prg");
                }
            }
            CHECK_EQ(found, 2);
        }
        // ---- the read-ahead (issues #9, #11) ---------------------------------------------------------------------------------------------
        {
            const uint32_t N = 20000 + 5;                                                 // the card ends inside a piece
            SdRig r; r.io.regs[X16_FEAT] = 1; r.fs.put(ROMPATH, image(262144)); Ui ui; CHECK(r.boot(&ui));
            std::vector<uint8_t> a = sd_image(N, 0);
            r.fs.put("/usb0/a.img", a);
            char m[200];
            CHECK_EQ(sec_mount(&r.c, 0, "/usb0/a.img", m, sizeof(m)), 0);
            r.fs.read_budget = 1000000;
            auto same = [&](uint32_t lba) { return !memcmp(r.stage(), &a[(size_t)lba * 512], 512); };
            CHECK(r.ask(0) && same(0));
            // single sectors here and there: one read each, nothing ahead
            uint64_t n0 = r.reads();
            for (uint32_t l : { 5000u, 77u, 12345u, 5402u, 900u }) { CHECK(r.ask(l) && same(l)); r.service(); }
            CHECK_EQ(r.reads() - n0, 5);
            // a FAT sector again and again: the second time its piece is read, then the medium is not asked any more
            n0 = r.reads();
            for (int i = 0; i < 30; i++) { CHECK(r.ask(6000 + i % 3) && same(6000 + i % 3)); CHECK(r.ask(6008) && same(6008)); }
            CHECK_EQ(r.reads() - n0, 2);
            // a stream with a FAT sector in between: 512 sectors asked for, the program computes for a while, then the medium is gone and the next 2048 still come, every byte right
            n0 = r.reads();
            for (uint32_t i = 0; i < 512; i++) { CHECK(r.ask(3000 + i) && same(3000 + i)); if (i % 128 == 5) CHECK(r.ask(40 + i / 128 * 3) && same(40 + i / 128 * 3)); }
            CHECK(r.reads() - n0 <= 1 + 17 + 2);                                            // 1 single one, 17 pieces, the FAT: 1 single one and its piece
            for (int i = 0; i < 200; i++) r.service();
            const uint64_t done = r.reads();
            for (int i = 0; i < 50; i++) r.service();
            CHECK_EQ(r.reads(), done);                                                      // four times the run, then it stops
            r.fs.gone = true;
            for (uint32_t i = 512; i < 2560; i++) CHECK(r.ask(3000 + i) && same(3000 + i));
            r.fs.gone = false;
            // the mailbox shows a request that was just answered once more: the run goes on
            CHECK(r.ask(3000 + 2559) && same(3000 + 2559));
            CHECK(r.ask(3000 + 2560) && same(3000 + 2560));
            // a write is seen at once, also in what was read ahead
            for (int i = 0; i < 200; i++) r.service();
            std::vector<uint8_t> w(512, 0xA7);
            memcpy(&r.io.ddr[X16_W_STAGE], w.data(), 512);
            CHECK(r.ask(3000 + 2570, true));
            memcpy(&a[(size_t)(3000 + 2570) * 512], w.data(), 512);
            for (uint32_t i = 2561; i < 2600; i++) CHECK(r.ask(3000 + i) && same(3000 + i));
            // the end of the card
            for (uint32_t l = N - 100; l < N; l++) { CHECK(r.ask(l) && same(l)); r.service(); }
            // another image under the same name: the card is started again (sector 0), nothing of the old one is left
            a = sd_image(N, 91);
            r.fs.put("/usb0/a.img", a);                                                    // the same file object: only the read of sector 0 tells
            CHECK(r.ask(0) && same(0));
            for (uint32_t l = N - 100; l < N; l++) CHECK(r.ask(l) && same(l));
            // and mounted anew
            a = sd_image(N, 33);
            r.fs.put("/usb0/a.img", a);
            CHECK_EQ(sec_mount(&r.c, 0, "/usb0/a.img", m, sizeof(m)), 0);
            for (uint32_t l = N - 100; l < N; l++) CHECK(r.ask(l) && same(l));
            // while the program asks, the operation only answers: a piece ahead would hold up its next request
            for (uint32_t i = 0; i < 64; i++) CHECK(r.ask(9000 + i));
            r.seq = 0; r.io.regs[X16_MBOX_STATUS] = 1;
            for (int i = 0; i < 4; i++) r.io.regs[X16_MBOX_LBA + i] = (uint8_t)((9000 + 63) >> (8 * i));
            n0 = r.reads();
            r.service();
            CHECK_EQ(r.reads(), n0);
            r.io.regs[X16_MBOX_STATUS] = 0;
            r.service();
            CHECK_EQ(r.reads(), n0 + 1);
            // no request for a while: nothing more is read
            for (uint32_t i = 0; i < 64; i++) CHECK(r.ask(100 + i) && same(100 + i));
            r.io.t += 5000;
            n0 = r.reads();
            for (int i = 0; i < 20; i++) r.service();
            CHECK_EQ(r.reads(), n0);
            // the window: only the staging sector and the area of the read-ahead were written
            bool clean = true;
            for (uint32_t i = 0; i < X16_W_STAGE; i++) clean = clean && !r.io.ddr[i];
            for (uint32_t i = X16_W_STAGE + 512; i < X16_W_AHEAD; i++) clean = clean && !r.io.ddr[i];
            for (uint32_t i = X16_W_AHEAD + X16_AH_CHUNKS * X16_AH_CHUNK; i < X16_W_FB; i++) clean = clean && !r.io.ddr[i];
            CHECK(clean);
            CHECK_EQ(sec_eject(&r.c, 0, m, sizeof(m)), 0);
            CHECK(r.ask(3000));                                                            // no card: answered, with zeros
            CHECK(!r.stage()[0] && !r.stage()[511]);
        }
        // ---- a medium that fails: no zeros for the machine, the request waits ---------------------------------------------------------------
        for (int folder = 0; folder < 2; folder++) {
            static std::string woken; static int wakes; woken = ""; wakes = 0;
            x16_sd_set_wake([](const char *d) { woken = d; wakes++; });
            SdRig r; r.io.regs[X16_FEAT] = 1; r.fs.put(ROMPATH, image(262144)); Ui ui; CHECK(r.boot(&ui));
            char m[200];
            if (folder) {
                r.fs.put("/usb0/x16/BIG.DAT", sd_image(2200, 5));
                OpResult res;
                CHECK_EQ(runop(r, "x16.mount_folder", "path", "/usb0/x16/1", &res), OPE_OK);
            } else {
                r.fs.put("/usb0/a.img", sd_image(8000, 0));
                CHECK_EQ(sec_mount(&r.c, 0, "/usb0/a.img", m, sizeof(m)), 0);
            }
            uint8_t ref[512];
            const uint8_t mark[16] = { 5, 8, 11, 14, 17, 20, 23, 26, 29, 32, 35, 38, 41, 44, 47, 50 };
            uint32_t at = folder ? 0 : 3000;
            for (uint32_t l = 2048; l < 40000 && !at; l++) { CHECK(sec_all().unit[0].file->read((uint64_t)l * 512, ref, 512)); if (!memcmp(ref, mark, 16)) at = l; }
            CHECK(r.ask(0));
            // single: the very first sector asked for fails; stream: in the middle of a run, behind what was read ahead
            for (int stream = 0; stream < 2; stream++) {
                uint32_t l = at + 700;
                if (stream) for (l = at; l < at + 100; l++) CHECK(r.ask(l));
                l += 400;
                CHECK(sec_all().unit[0].file->read((uint64_t)l * 512, ref, 512));
                CHECK(sec_all().unit[0].file->read((uint64_t)(l + 200) * 512, ref, 512));    // the folder's own buffer is elsewhere
                CHECK(sec_all().unit[0].file->read((uint64_t)(at + 5) * 512, ref, 512));
                CHECK(sec_all().unit[0].file->read((uint64_t)l * 512, ref, 512));
                uint8_t other[512];
                CHECK(sec_all().unit[0].file->read((uint64_t)(at + 5) * 512, other, 512));
                r.fs.gone = true; wakes = 0; r.c.notice[0] = 0;
                r.seq = (uint8_t)((r.seq + 1) & 15);
                for (int i = 0; i < 4; i++) r.io.regs[X16_MBOX_LBA + i] = (uint8_t)(l >> (8 * i));
                r.io.regs[X16_MBOX_STATUS] = (uint8_t)(r.seq << 4 | 1);
                r.io.log.clear();
                auto answered = [&]() { int n = 0; for (auto &w : r.io.log) n += w.reg == X16_MBOX_DONE; return n; };
                bool told = false;
                for (int i = 0; i < 40; i++) { r.service(); r.io.t += 50; told = told || strstr(r.c.notice, "medium"); }
                CHECK(told);
                CHECK_EQ(answered(), 0);                                                   // two seconds: no answer, and above all no zeros
                CHECK_STR(woken.c_str(), "usb0");
                CHECK(wakes >= 5 && wakes <= 25);                                          // not at every round
                r.fs.gone = false;
                for (int i = 0; i < 4 && !answered(); i++) { r.io.t += 50; r.service(); }
                CHECK(answered());
                CHECK(!memcmp(r.stage(), ref, 512));
                r.io.regs[X16_MBOX_STATUS] = 0;
                CHECK(r.ask(l + 1));
                CHECK(sec_all().unit[0].file->read((uint64_t)(l + 1) * 512, ref, 512) && !memcmp(ref, r.stage(), 512));
                // given up by the machine's driver, which asks for something else then
                r.fs.gone = true;
                r.io.regs[X16_MBOX_LBA] ^= 0x80; r.io.regs[X16_MBOX_LBA + 1] ^= 4; r.io.regs[X16_MBOX_STATUS] = 0xF1;
                r.service(); r.io.regs[X16_MBOX_STATUS] = 0; r.service();
                r.fs.gone = false;
                CHECK(r.ask(l + 3));
                CHECK(sec_all().unit[0].file->read((uint64_t)(l + 3) * 512, ref, 512) && !memcmp(ref, r.stage(), 512));
            }
            CHECK_EQ(sec_eject(&r.c, 0, m, sizeof(m)), 0);
            CHECK_EQ(r.fs.open_files, 0);
            x16_sd_set_wake(0);
        }
        {   // the same over a folder: every sector of the card's first 6000 as the base's own engine reads it
            SdRig r; r.io.regs[X16_FEAT] = 1; r.fs.put(ROMPATH, image(262144)); Ui ui; CHECK(r.boot(&ui));
            r.fs.put("/usb0/x16/BIG.DAT", sd_image(2200, 5));
            r.fs.put("/usb0/x16/game.prg", basic_prg(0x0801));
            OpResult res;
            CHECK_EQ(runop(r, "x16.mount_folder", "path", "/usb0/x16/1", &res), OPE_OK);
            CoreFile *f = sec_all().unit[0].file;
            uint8_t ref[512];
            const uint8_t mark[16] = { 5, 8, 11, 14, 17, 20, 23, 26, 29, 32, 35, 38, 41, 44, 47, 50 };
            uint32_t big = 0;
            for (uint32_t l = 2048; l < 40000 && !big; l++) { CHECK(f->read((uint64_t)l * 512, ref, 512)); if (!memcmp(ref, mark, 16)) big = l; }
            CHECK(big);
            for (uint32_t l = big - 40; l < big + 2300; l++) {
                CHECK(r.ask(l));
                if (l % 3 == 0) r.service();
                CHECK(f->read((uint64_t)l * 512, ref, 512) && !memcmp(ref, r.stage(), 512));
            }
            char m[200];
            CHECK_EQ(sec_eject(&r.c, 0, m, sizeof(m)), 0);
        }
        // ---- a folder as the SD card (issue #8) ---------------------------------------------------------------------------------------
        auto card = [](Rig &r) { return (r.io.regs[X16_SD_MOUNT] & 1) ? (uint32_t)(r.io.regs[X16_SD_MOUNT + 4] | r.io.regs[X16_SD_MOUNT + 5] << 8 | r.io.regs[X16_SD_MOUNT + 6] << 16 | r.io.regs[X16_SD_MOUNT + 7] << 24) : 0u; };
        {   // Mount folder as SD card: "<folder>/<GB>", the card's size in sectors in the core, the machine reset; the state names the folder; a new start would mount it again (the slot's spec)
            Rig r; r.io.regs[X16_FEAT] = 1; r.fs.put(ROMPATH, image(262144)); Ui ui; CHECK(r.boot(&ui));
            r.fs.put("/usb0/x16/game.prg", basic_prg(0x0801));
            int rel0 = r.io.reset_releases;
            OpResult res;
            CHECK_EQ(runop(r, "x16.mount_folder", "path", "/usb0/x16/2", &res), OPE_OK);
            CHECK_EQ(card(r), 4u << 20);
            CHECK_EQ(r.io.reset_releases, rel0 + 1);
            CHECK_STR(ops_state(&r.c, "x16.sd.image"), "x16 (folder)");
            CHECK_STR(sec_all().unit[0].spec, "folder /usb0/x16, 2 GB");
            // the core asks for sector 0 through the mailbox: the MBR
            r.io.regs[X16_MBOX_STATUS] = 1;
            for (int i = 0; i < 4; i++) r.io.regs[X16_MBOX_LBA + i] = 0;
            CHECK_EQ(sec_service(&r.c, 1), 1);
            {   // issue #9: a program that loads asks again at once: one call of the service answers more than the 16 of one round, and it comes back even when the requests never end
                r.io.log.clear();
                OpResult sr;
                memset(&sr, 0, sizeof(sr));
                CHECK_EQ(ops_call(&r.c, "x16.service", 0, 0, &sr), OPE_OK);
                int answers = 0;
                for (auto &w : r.io.log) answers += w.reg == X16_MBOX_DONE;
                CHECK(answers > 16);
                CHECK(sr.more);
            }
            CHECK(r.io.ddr[X16_W_STAGE + 510] == 0x55 && r.io.ddr[X16_W_STAGE + 511] == 0xAA && r.io.ddr[X16_W_STAGE + 450] == 0x0C);
            r.io.regs[X16_MBOX_STATUS] = 0;
            CHECK_EQ(runop(r, "x16.mount_folder", "path", "/usb0/x16/", &res), OPE_OK);          // no size: 1 GB
            CHECK_EQ(card(r), 2u << 20);
            CHECK_EQ(runop(r, "x16.mount_folder", "path", "/usb0/nothing/1", &res), OPE_FAILED);
            CHECK_EQ(card(r), 2u << 20);                                                       // the old card stays
            char m[200];
            CHECK_EQ(sec_eject(&r.c, 0, m, sizeof(m)), 0);
            CHECK_EQ(r.fs.open_files, 0);
        }
        {   // Mount folder and run: the program's folder is the card, but the card is out while the machine boots (AUTOBOOT.X16 must not start) and back before the program goes in
            Rig r; r.io.regs[X16_FEAT] = 1; r.fs.put(ROMPATH, image(262144)); Ui ui; CHECK(r.boot(&ui));
            r.fs.put("/usb0/x16/game.prg", basic_prg(0x0801));
            r.fs.put("/usb0/x16/AUTOBOOT.X16", basic_prg(0x0801));
            OpResult res;
            CHECK_EQ(runop(r, "x16.mount_dir_run", "path", "/usb0/x16/game.prg", &res), OPE_OK);
            CHECK_STR(ops_state(&r.c, "x16.sd.image"), "x16 (folder)");
            CHECK_EQ(card(r), 0u);
            machine_up(r, 0x0801);
            serve(r, 3000);
            CHECK_EQ(card(r), 0u);
            serve(r, 500);
            CHECK_EQ(card(r), 2u << 20);
            CHECK_EQ(mem16(r, X16_W_LOWRAM_T + 0x0801), 0x080Bu);
            Typed ty; serve(r, 2500); ty.take(r.io);
            CHECK_STR(ty.s.c_str(), "RUN\r");
            // a reset before READY brings the card back too
            CHECK_EQ(runop(r, "x16.mount_dir_run", "path", "/usb0/x16/game.prg", &res), OPE_OK);
            CHECK_EQ(card(r), 0u);
            OpResult q; memset(&q, 0, sizeof(q));
            CHECK_EQ(ops_call(&r.c, "machine.cold_reset", 0, 0, &q), OPE_OK);
            CHECK_EQ(card(r), 2u << 20);
            // a program that cannot run leaves the card as it is
            r.fs.put("/usb0/other/bad.prg", { 1 });
            CHECK_EQ(runop(r, "x16.mount_dir_run", "path", "/usb0/other/bad.prg", &res), OPE_FAILED);
            CHECK_STR(ops_state(&r.c, "x16.sd.image"), "x16 (folder)");
        }
        {   // the menu's folder tasks: the folder is picked, then a text asked; the disk's name is suggested from the folder
            Rig r; r.fs.put(ROMPATH, image(262144)); Ui ui; CHECK(r.boot(&ui));
            snprintf(r.c.media_dir, sizeof(r.c.media_dir), "/usb0/Games and more things");
            CHECK_STR(ops_state(&r.c, "x16.folder.name"), "Games and more t");
            int n = 0;
            for (int i = 0; i < x16_desc.ntasks; i++) { const Task &t = x16_desc.tasks[i]; if (!strncmp(t.label, "Mount folder", 12)) { n++; CHECK(t.pick_dir && t.ask && t.ask_state); CHECK_STR(t.pick_label, "Use this folder"); } }
            CHECK_EQ(n, 2);
            CHECK(r.c.fs != &r.fs);                                        // the folder disks are in front of the file system
            uint64_t sz; bool d;
            r.fs.put("/usb0/g/a.prg", { 1, 8, 0, 0 });
            CHECK(r.c.fs->stat("/usb0/g/G [folder].d64", &sz, &d) && sz == 174848);
        }
        auto jset = [](Rig &r, int v) { for (int i = 0; i < x16_desc.nsettings; i++) if (!strcmp(x16_desc.settings[i].key, "JiffyDOS")) { CHECK_EQ(i, x16_desc.nsettings - 1); CHECK_EQ(x16_desc.settings[i].def, 0); r.st->set(i, v); } };
        // ---- JiffyDOS (issue #6) -------------------------------------------------------------------------------------------------------
        {   // off: the ROM as supplied. On: applied at the next reset while the machine is held, off again: the ROM as supplied; the person's file never changes
            Rig r;
            std::vector<uint32_t> hk;
            std::vector<uint8_t> img = jrom::make(262144, &hk);
            r.fs.put(ROMPATH, img);
            Ui ui; CHECK(r.boot(&ui));
            auto rom_is = [&](const std::vector<uint8_t> &v) { return !memcmp(r.io.core_rom.data(), v.data(), v.size()); };
            CHECK(rom_is(img));
            CHECK_EQ(r.call("x16.set_jiffy", 1), OPE_OK);
            CHECK(rom_is(img));                                            // the machine runs: not now
            OpResult q; memset(&q, 0, sizeof(q));
            static X16JiffyPatch p;
            CHECK(x16_jiffy_find(img.data(), &p));
            std::vector<uint8_t> with = img;
            for (auto &x : p.p) memcpy(&with[x.at], x.new_, x.len);
            jset(r, 1);
            CHECK_EQ(ops_call(&r.c, "machine.cold_reset", 0, 0, &q), OPE_OK);
            CHECK(rom_is(with));
            CHECK_EQ(ops_call(&r.c, "machine.reload_roms", 0, 0, &q), OPE_OK);
            CHECK(rom_is(with));
            jset(r, 0);
            CHECK_EQ(ops_call(&r.c, "machine.cold_reset", 0, 0, &q), OPE_OK);
            CHECK(rom_is(img));
            CHECK(r.fs.files["/sd/cores/x16/roms/rom.bin"] == img);
        }
        {   // a ROM the patch does not know: said, and the machine starts without
            Rig r; r.fs.put(ROMPATH, image(262144)); Ui ui;
            jset(r, 1);
            CHECK(r.boot(&ui));
            CHECK(!memcmp(r.io.core_rom.data(), image(262144).data(), 262144));
            CHECK(r.c.notice_pending && strstr(r.c.notice, "JiffyDOS stays off"));
        }
    }
    DONE("test_x16");
}
