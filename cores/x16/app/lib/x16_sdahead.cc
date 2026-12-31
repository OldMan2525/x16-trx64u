#include "x16_sdahead.h"
#include "sectors.h"
#include "x16_regs.h"
#include <string.h>

namespace {
const uint32_t SEC = 512, PER = X16_AH_CHUNK / SEC, NONE = 0xFFFFFFFFu;
const uint32_t RUN_CHUNK = 4;                // from the 4th sector in a row on a miss reads the whole piece
const uint32_t RUN_AHEAD = 8;                // from the 8th on pieces are read before they are asked for, four times as far as the run is long
const uint32_t ACTIVE_MS = 3000;             // nobody has asked for that long: nothing more is read

struct Stream { uint32_t next, run, used; };  // a run of sectors; the FAT and directory sectors a program reads in between are runs of their own
Stream st[4];
uint32_t clock_, tag[X16_AH_CHUNKS], last_ms;
uint32_t single[32], singles;                 // the pieces the last single sectors were in
int now_;                                    // the stream of the last request, -1 none
bool ready;
struct { CoreFile *f; uint64_t size; char spec[200]; } med;
uint8_t buf[X16_AH_CHUNK];

SecUnit *unit()
{
    SecUnit &h = sec_all().unit[0];
    if (!h.mounted || !h.file) {
        return 0;
    }
    if (!ready || med.f != h.file || med.size != h.size || strcmp(med.spec, h.spec)) {
        x16_sd_forget();
        med.f = h.file;
        med.size = h.size;
        strncpy(med.spec, h.spec, sizeof(med.spec) - 1);
        med.spec[sizeof(med.spec) - 1] = 0;
        ready = true;
    }
    return &h;
}

bool have(uint32_t ck) { return tag[ck % X16_AH_CHUNKS] == ck; }
// A single sector was read of this piece before: the FAT and the directories are read again and again, a sector here and a sector there
bool again(uint32_t ck)
{
    for (int i = 0; i < 32; i++) {
        if (single[i] == ck) {
            return true;
        }
    }
    single[singles++ % 32] = ck;
    return false;
}
bool inside(const SecUnit &h, uint32_t ck) { return ((uint64_t)ck + 1) * X16_AH_CHUNK <= h.size; }

bool load(CoreCtx *c, SecUnit &h, uint32_t ck)
{
    const uint32_t s = ck % X16_AH_CHUNKS;
    tag[s] = NONE;
    if (!h.file->read((uint64_t)ck * X16_AH_CHUNK, buf, X16_AH_CHUNK)) {
        return false;
    }
    c->io->ddr_write(X16_W_AHEAD + s * X16_AH_CHUNK, buf, X16_AH_CHUNK);
    tag[s] = ck;
    return true;
}

Stream &follow(uint32_t lba)
{
    int at = -1, old = 0;
    if (now_ >= 0 && st[now_].run && st[now_].next == lba + 1) {   // the same sector once more: the mailbox may still show the request just answered
        return st[now_];
    }
    for (int i = 0; i < 4; i++) {
        if (st[i].run && st[i].next == lba) {
            at = i;
        }
        if (st[i].used < st[old].used) {
            old = i;
        }
    }
    if (at < 0) {
        at = old;
        st[at].run = 0;
    }
    st[at].run++;
    st[at].next = lba + 1;
    st[at].used = ++clock_;
    now_ = at;
    return st[at];
}
}

void x16_sd_forget(void)
{
    memset(st, 0, sizeof(st));
    memset(tag, 0xFF, sizeof(tag));
    memset(single, 0xFF, sizeof(single));
    now_ = -1;
    ready = false;
}

bool x16_sd_request(CoreCtx *c)
{
    const uint8_t s = c->io->rd(X16_MBOX_STATUS);
    if (!(s & 1)) {
        return false;
    }
    SecUnit *h = unit();
    if (!h || (s & 2)) {                                       // no card, or a write: the sectors behind it may change with it (a folder's tree)
        x16_sd_forget();
        return sec_service(c, 1) > 0;
    }
    uint32_t lba = 0;
    for (int i = 3; i >= 0; i--) {
        lba = lba << 8 | c->io->rd(X16_MBOX_LBA + i);
    }
    if (!lba) {                                                // the card is started: it may be another one under the same name
        x16_sd_forget();
        return sec_service(c, 1) > 0;
    }
    const Stream &r = follow(lba);
    const uint32_t ck = lba / PER;
    bool hit = have(ck);
    if (!hit && inside(*h, ck) && (r.run >= RUN_CHUNK || again(ck))) {
        hit = load(c, *h, ck);
    }
    if (hit) {
        uint8_t b[SEC];
        c->io->ddr_read(X16_W_AHEAD + ck % X16_AH_CHUNKS * X16_AH_CHUNK + lba % PER * SEC, b, SEC);
        c->io->ddr_write(X16_W_STAGE, b, SEC);
        c->io->wr(X16_MBOX_DONE, (uint8_t)(s & 0xF0));         // the tag of the request this answers
    } else {
        sec_service(c, 1);
    }
    last_ms = c->io->now_ms();
    return true;
}

bool x16_sd_ahead(CoreCtx *c)
{
    if (!ready || now_ < 0 || st[now_].run < RUN_AHEAD) {
        return false;
    }
    if (c->io->now_ms() - last_ms > ACTIVE_MS) {
        st[now_].run = 0;
        return false;
    }
    SecUnit *h = unit();
    if (!h || now_ < 0) {
        return false;
    }
    const Stream &r = st[now_];
    const uint32_t far = r.run < X16_AH_MAX / 4 ? r.run * 4 : X16_AH_MAX;
    for (uint32_t ck = r.next / PER; ck <= (r.next + far) / PER && inside(*h, ck); ck++) {
        if (!have(ck)) {
            if (load(c, *h, ck)) {
                return true;
            }
            st[now_].run = 0;                                  // the medium does not answer: the base's engine says so at the next request
            return false;
        }
    }
    return false;
}
