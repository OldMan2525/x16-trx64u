// The JiffyDOS patch (x16_jiffy.cc, issue #6): the places are found in a KERNAL bank wherever they are, the calls are led to the added code and on to where they went; a bank that is not the one
// known, is patched already, or has no room is refused. What the code does on the bus is checked in the simulation of the whole machine (cores/x16/sim/run_jiffy.sh).
#include "check.h"
#include "jiffy_rom.h"
int main()
{
    std::vector<uint32_t> hk;
    static X16JiffyPatch p;
    for (uint32_t room : { 0x1F80u, 0x0100u, 0x3000u }) {
        std::vector<uint8_t> r = jrom::make(16384, &hk, room), was = r;
        CHECK(x16_jiffy_find(r.data(), &p) && p.ok);
        CHECK(p.p[0].at >= room + 8 && p.p[0].at + p.p[0].len <= room + 400 - 8);
        for (int k = 0; k < 5; k++) CHECK_EQ(p.p[k + 1].at, hk[k]);
        for (auto &q : p.p) { CHECK(!memcmp(&r[q.at], q.old_, q.len)); memcpy(&r[q.at], q.new_, q.len); }
        static const int ENT[5] = { JD_NEW, JD_BIT, JD_TX, JD_RX, JD_TK };
        for (int k = 0; k < 5; k++) { CHECK_EQ(r[hk[k]], 0x20); CHECK_EQ(r[hk[k] + 1] | r[hk[k] + 2] << 8, 0xC000 + p.p[0].at + ENT[k]); }
        for (auto &f : jd_fix) CHECK_EQ(r[p.p[0].at + f.at] | r[p.p[0].at + f.at + 1] << 8, f.sym < JS_N ? jrom::ADDR[f.sym] : -1);
        CHECK(!x16_jiffy_find(r.data(), &p) && p.why);                   // not a second time over the first
        for (auto &q : p.p) (void)q;
        x16_jiffy_find(was.data(), &p);
        for (auto &q : p.p) memcpy(&r[q.at], q.old_, q.len);
        CHECK(r == was);                                                 // and out again
    }
    std::vector<uint8_t> r = jrom::make(16384, &hk, 0x1F80, JD_END + 10);
    CHECK(!x16_jiffy_find(r.data(), &p) && strstr(p.why, "room"));
    r = jrom::make(16384, &hk);
    r[hk[1] + 1] ^= 1;                                                  // a call that goes somewhere else
    CHECK(!x16_jiffy_find(r.data(), &p) && !p.ok);
    r = jrom::make(16384, &hk);
    memcpy(&r[0x2800], &r[0x1A80], 0x40);                               // a place twice
    CHECK(!x16_jiffy_find(r.data(), &p));
    r.assign(16384, 0xAA);
    CHECK(!x16_jiffy_find(r.data(), &p));
    DONE("x16_jiffy");
}
