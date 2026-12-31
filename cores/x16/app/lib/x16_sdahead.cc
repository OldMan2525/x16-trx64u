#include "x16_sdahead.h"
#include "sectors.h"
#include "x16_regs.h"
#include <stdio.h>
#include <string.h>

namespace {
const uint32_t SEC = 512, PER = X16_AH_CHUNK / SEC, NONE = 0xFFFFFFFFu;
const uint32_t RUN_CHUNK = 4;                // from the 4th sector in a row on a miss reads the whole piece
const uint32_t RUN_AHEAD = 8;                // from the 8th on pieces are read before they are asked for, four times as far as the run is long
const uint32_t ACTIVE_MS = 3000;             // nobody has asked for that long: nothing more is read
const uint32_t RETRY_MS = 100;               // a sector that could not be read is tried again this often
const uint32_t REOPEN = 3;                   // from this try on an image is opened again: the stick may have been away, and its files are closed then
const uint32_t TELL_MS = 1500;               // so long without an answer: the person is told

struct Stream { uint32_t next, run, used; };  // a run of sectors; the FAT and directory sectors a program reads in between are runs of their own
Stream st[4];
uint32_t clock_, tag[X16_AH_CHUNKS], last_ms;
uint32_t single[32], singles;                 // the pieces the last single sectors were in
int now_;                                    // the stream of the last request, -1 none
bool ready;
struct { CoreFile *f; uint64_t size; char spec[200]; } med;
uint8_t buf[X16_AH_CHUNK];
struct { bool on, told; uint8_t status; uint32_t lba, since, last, tries; } bad;   // the request that waits for a medium that does not answer
bool notice;
void (*wake_)(const char *drive);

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
// The drive of the medium ("usb0" of "/usb0/a.img" and of "folder /usb0/x16, 1 GB") is asked to come back.
void wake(const SecUnit &h)
{
    const char *p = strchr(h.spec, '/');
    char d[32];
    uint32_t n = 0;
    if (!wake_ || !p) {
        return;
    }
    for (p++; p[n] && p[n] != '/' && p[n] != ',' && n < sizeof(d) - 1; n++) {
        d[n] = p[n];
    }
    d[n] = 0;
    wake_(d);
}

bool inside(const SecUnit &h, uint32_t ck) { return ((uint64_t)ck + 1) * X16_AH_CHUNK <= h.size; }

bool load(CoreCtx *c, SecUnit &h, uint32_t ck)
{
    const uint32_t s = ck % X16_AH_CHUNKS;
    tag[s] = NONE;
    if (!h.file->read((uint64_t)ck * X16_AH_CHUNK, buf, X16_AH_CHUNK)) {
        wake(h);
        return false;
    }
    c->io->ddr_write(X16_W_AHEAD + s * X16_AH_CHUNK, buf, X16_AH_CHUNK);
    tag[s] = ck;
    return true;
}

// An image whose stick was away: its file is no longer valid, the same path is opened again. A folder does that by itself (x16_fatdir.cc).
void reopen(CoreCtx *c, SecUnit &h)
{
    if (h.folder || !h.spec[0]) {
        return;
    }
    CoreFile *n = c->fs->open(h.spec, h.writable);
    if (!n) {
        return;
    }
    if (n->size() != h.size) {
        c->fs->close(n);
        return;
    }
    c->fs->close(h.file);
    h.file = med.f = n;
}

// One sector straight from the medium into the staging sector. A failed read is NOT answered: the base's engine would hand the machine zeros, and a program takes those for its data (Second Reality from
// a USB stick: wrong polygons, then no next part). The machine stands (`hold` in x16_sd.v) until the medium answers again; after ten seconds its own driver reports an error.
bool single_read(CoreCtx *c, SecUnit &h, uint8_t s, uint32_t lba)
{
    static uint8_t b[SEC];
    const uint32_t now = c->io->now_ms();
    if (!bad.on) {
        bad.since = now;
        bad.tries = 0;
        bad.told = false;
    } else if (bad.tries >= REOPEN) {
        reopen(c, h);
    }
    if (h.file->read((uint64_t)lba * SEC, b, SEC)) {
        if (bad.on) {
            printf("[x16sd] sector %u came after %u ms, %u tries\n", (unsigned)lba, (unsigned)(now - bad.since), (unsigned)bad.tries + 1);
            bad.on = false;
        }
        c->io->ddr_write(X16_W_STAGE, b, SEC);
        c->io->wr(X16_MBOX_DONE, (uint8_t)(s & 0xF0));
        return true;
    }
    if (!bad.on) {
        printf("[x16sd] sector %u could not be read, trying again\n", (unsigned)lba);
    }
    bad.on = true;
    bad.status = s;
    bad.lba = lba;
    bad.last = c->io->now_ms();
    bad.tries++;
    if (!bad.told && bad.last - bad.since >= TELL_MS) {
        bad.told = notice = true;
    }
    wake(h);
    return false;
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
    bad.on = false;
}

void x16_sd_set_wake(void (*f)(const char *drive)) { wake_ = f; }

const char *x16_sd_notice(void)
{
    if (!notice) {
        return 0;
    }
    notice = false;
    return "The SD card's medium does not answer: the X16 waits";
}

bool x16_sd_request(CoreCtx *c)
{
    const uint8_t s = c->io->rd(X16_MBOX_STATUS);
    if (!(s & 1)) {
        bad.on = false;                                        // the card gave the request up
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
    if (bad.on && (bad.status != s || bad.lba != lba)) {
        bad.on = false;                                        // another request: the driver gave the last one up
    }
    if (bad.on) {
        return c->io->now_ms() - bad.last >= RETRY_MS && single_read(c, *h, s, lba);
    }
    if (((uint64_t)lba + 1) * SEC > h->size) {                 // behind the card's end: the base's engine answers with zeros
        return sec_service(c, 1) > 0;
    }
    if (!lba) {                                                // the card is started: it may be another one under the same name
        x16_sd_forget();
        return unit() && single_read(c, *h, s, lba);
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
    } else if (!single_read(c, *h, s, lba)) {
        return false;
    }
    last_ms = c->io->now_ms();
    return true;
}

bool x16_sd_ahead(CoreCtx *c)
{
    if (bad.on || !ready || now_ < 0 || st[now_].run < RUN_AHEAD) {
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
            st[now_].run = 0;                                  // the medium does not answer: the next request waits for it
            return false;
        }
    }
    return false;
}
