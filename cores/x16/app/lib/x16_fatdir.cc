#include "x16_fatdir.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

// The firmware's printf knows no precision and no length modifiers: sizes are printed as unsigned MB, names whole.

static char g_notice[200];
static bool g_notice_set;
static void note(const char *what)
{
    printf("[x16card] %s\n", what);
    snprintf(g_notice, sizeof(g_notice), "%s", what);
    g_notice_set = true;
}
const char *x16_fatdir_notice(void)
{
    if (!g_notice_set) {
        return 0;
    }
    g_notice_set = false;
    return g_notice;
}

namespace {

// ---- a growing array of plain values; add() is false when the heap is out ---------------------------------------------------------------------
template <class T> struct Vec {
    T *p;
    uint32_t n, cap;
    Vec() : p(0), n(0), cap(0) { }
    ~Vec() { free(p); }
    bool room(uint32_t want)
    {
        if (want <= cap) {
            return true;
        }
        uint32_t c = cap ? cap : 64;
        while (c < want) {
            c *= 2;
        }
        T *q = (T *)realloc(p, (size_t)c * sizeof(T));
        if (!q) {
            return false;
        }
        p = q;
        cap = c;
        return true;
    }
    bool add(const T &v)
    {
        if (!room(n + 1)) {
            return false;
        }
        p[n++] = v;
        return true;
    }
    T &operator[](uint32_t i) { return p[i]; }
};

const uint32_t SEC = 512;
const uint32_t PART = 2048;               // the partition's first sector (1 MiB, as every card tool does it)
const uint32_t RSVD = 32;
const uint32_t EOC = 0x0FFFFFFF;
const uint32_t NONE = 0xFFFFFFFFu;

void put16(uint8_t *p, uint32_t v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); }
void put32(uint8_t *p, uint32_t v) { put16(p, v); put16(p + 2, v >> 16); }
uint32_t get16(const uint8_t *p) { return p[0] | (uint32_t)p[1] << 8; }
uint32_t get32(const uint8_t *p) { return get16(p) | get16(p + 2) << 16; }

// ---- names -----------------------------------------------------------------------------------------------------------------------------------
// The host's names are UTF-8, a FAT long name UTF-16. The number of units, -1 when the name is no UTF-8 or longer than 255.
int utf8_to_16(const char *s, uint16_t *out)
{
    int n = 0;
    const uint8_t *p = (const uint8_t *)s;
    while (*p) {
        uint32_t c = *p++;
        int more = c < 0x80 ? 0 : (c & 0xE0) == 0xC0 ? 1 : (c & 0xF0) == 0xE0 ? 2 : (c & 0xF8) == 0xF0 ? 3 : -1;
        if (more < 0) {
            return -1;
        }
        if (more) {
            c &= 0x3Fu >> more;
        }
        while (more--) {
            if ((*p & 0xC0) != 0x80) {
                return -1;
            }
            c = c << 6 | (*p++ & 0x3F);
        }
        if (n + (c > 0xFFFF) >= 255) {
            return -1;
        }
        if (c > 0xFFFF) {
            c -= 0x10000;
            out[n++] = (uint16_t)(0xD800 | c >> 10);
            c = 0xDC00 | (c & 0x3FF);
        }
        out[n++] = (uint16_t)c;
    }
    return n;
}

// Back, with what no host file name may hold made '_'. False when it does not fit.
bool utf16_to_8(const uint16_t *s, int n, char *out, int outlen)
{
    int o = 0;
    for (int i = 0; i < n; i++) {
        uint32_t c = s[i];
        if (c >= 0xD800 && c < 0xDC00 && i + 1 < n && s[i + 1] >= 0xDC00 && s[i + 1] < 0xE000) {
            c = 0x10000 + ((c & 0x3FF) << 10 | (s[++i] & 0x3FF));
        }
        if (c < 32 || c == 127 || (c < 128 && strchr("\\/:*?\"<>|", (int)c))) {
            c = '_';
        }
        if ((c == '.' || c == ' ') && i == n - 1) {
            c = '_';                                                  // FatFs drops a trailing dot or blank: the name would not be found again
        }
        if (o + 5 > outlen) {
            return false;
        }
        if (c < 0x80) {
            out[o++] = (char)c;
        } else if (c < 0x800) {
            out[o++] = (char)(0xC0 | c >> 6);
            out[o++] = (char)(0x80 | (c & 0x3F));
        } else if (c < 0x10000) {
            out[o++] = (char)(0xE0 | c >> 12);
            out[o++] = (char)(0x80 | (c >> 6 & 0x3F));
            out[o++] = (char)(0x80 | (c & 0x3F));
        } else {
            out[o++] = (char)(0xF0 | c >> 18);
            out[o++] = (char)(0x80 | (c >> 12 & 0x3F));
            out[o++] = (char)(0x80 | (c >> 6 & 0x3F));
            out[o++] = (char)(0x80 | (c & 0x3F));
        }
    }
    out[o] = 0;
    return o > 0;
}

// The 11 bytes of a short name when `s` is one as it stands (upper case 8.3 without '~', which is kept for the made-up names below); else false.
bool plain_83(const char *s, uint8_t *out)
{
    memset(out, ' ', 11);
    int i = 0, base = 0, ext = -1;
    for (; s[i]; i++) {
        char c = s[i];
        if (c == '.') {
            if (ext >= 0 || i == 0) {
                return false;
            }
            ext = 0;
            continue;
        }
        if (!((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-')) {
            return false;
        }
        if (ext < 0) {
            if (base == 8) {
                return false;
            }
            out[base++] = (uint8_t)c;
        } else {
            if (ext == 3) {
                return false;
            }
            out[8 + ext++] = (uint8_t)c;
        }
    }
    return base > 0 && ext != 0;
}

// The short name of an entry that has a long one: two characters of the name, '~' and the entry's number in its folder, so it is unique.
void made_83(const char *s, uint32_t k, uint8_t *out)
{
    static const char HEX[] = "0123456789ABCDEF";
    memset(out, ' ', 11);
    int o = 0;
    for (const char *p = s; *p && *p != '.' && o < 2; p++) {
        char c = *p >= 'a' && *p <= 'z' ? (char)(*p - 32) : *p;
        if ((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')) {
            out[o++] = (uint8_t)c;
        }
    }
    while (o < 2) {
        out[o++] = '_';
    }
    out[2] = '~';
    for (int i = 0; i < 5; i++) {
        out[3 + i] = (uint8_t)HEX[k >> (16 - 4 * i) & 15];
    }
    const char *dot = strrchr(s, '.');
    for (int i = 0; dot && i < 3 && dot[1 + i]; i++) {
        char c = dot[1 + i];
        c = c >= 'a' && c <= 'z' ? (char)(c - 32) : c;
        out[8 + i] = (uint8_t)((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ? c : '_');
    }
}

uint8_t sum_83(const uint8_t *n)
{
    uint8_t s = 0;
    for (int i = 0; i < 11; i++) {
        s = (uint8_t)((s >> 1 | s << 7) + n[i]);
    }
    return s;
}

const uint8_t LFN_AT[13] = { 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };

// ---- the tree --------------------------------------------------------------------------------------------------------------------------------
enum { F_DIR = 1, F_LIVE = 2, F_SEEN = 4, F_HOLD = 8 };
struct Node {
    // as mounted: what the synthesized directories, FATs and data come from; ncl 0: no original data (an empty file, or a file the X16 made)
    uint32_t name0;                       // offset in the name pool
    uint32_t first, nkids;                // a folder's children are neighbours (the tree is read breadth first)
    uint32_t slot, nslots;                // the first directory entry in the parent, and how many
    uint32_t clus, ncl;
    uint32_t size0;
    // now, on the host
    uint32_t name;
    int32_t par;
    uint32_t start, size;                 // the X16's first cluster and size at the last fold-back
    uint16_t fdate, ftime;
    uint8_t flags;
};
struct Ent {                              // an entry of the X16's tree (a walk)
    int32_t pent;                         // the parent's entry, -1 the root
    uint32_t name, start, size;
    int32_t node;
    bool dir, changed, done;
};

const int NH = 4;
const uint32_t RA = 4096, RA_RUN = 16384;                               // one read of a host file: the first one, and every one that goes on where the last one ended
struct Handle {
    int32_t node;
    CoreFile *f;
    uint32_t off, len, used;
    uint8_t buf[RA_RUN];
};

class FatDir : public CoreFile {
public:
    FatDir(CoreFs *fs, CoreIo *io);
    ~FatDir();
    bool build(int unit, const char *folder, uint64_t bytes, char *msg, int msglen);

    uint64_t size() { return (uint64_t)total * SEC; }
    bool writable() { return true; }
    bool read(uint64_t off, void *buf, uint32_t len);
    bool write(uint64_t off, const void *buf, uint32_t len);
    bool sync();
    bool dirty() const { return host_rw && wseq != looked; }
    bool idle_slice();

    bool host_rw;
    char report[256];
    uint32_t mbytes() const { return total / 2048; }
    uint32_t count() const { return nodes.n - 1; }

private:
    CoreFs *fs;
    CoreIo *io;
    char base[200], tmpdir[40], scratch_path[72], tmp_path[72], bak_path[72];
    char aside[FS_PATH_MAX];              // a host file that is still in bak_path and belongs here, "" none
    char vol[12];
    uint32_t total, spc, nclus, fatsz, data0, used_clus;
    Vec<Node> nodes;                      // [0] is the root
    Vec<char> pool;
    Vec<uint32_t> ext;                    // the nodes with original clusters, ascending
    uint32_t skipped;
    Handle h[NH];
    uint32_t hclock;

    // overlay
    Vec<uint32_t> olba, oseq;             // per slot
    uint32_t *htab, hsize;                // sector -> slot + 1, open addressing
    uint8_t *heap[XFD_HEAP_SECTORS / 64];
    CoreFile *scratch;
    uint32_t wseq, folded, looked;            // the last write; up to where all is on the host; up to where the card was looked at (more than folded after a damaged tree)
    bool full_told;

    // fold-back
    enum { P_NONE, P_ENTS, P_DEL };
    int phase;
    uint32_t plan_seq;
    bool broken, progress, kept;
    Vec<Ent> ents;
    uint32_t cur;
    Vec<char> epool;                      // the names of ents[], made anew by every walk
    CoreFile *out;                        // the temporary file being written
    uint32_t out_pos, out_clus;
    uint8_t *chunk;
    uint32_t retry_at, failed_seq;
    bool failed;
    uint8_t fsec[SEC];
    uint32_t fsec_no;                     // the FAT sector in fsec (relative to the FAT), NONE: none
    uint32_t fsec_seq;

    const char *str(uint32_t o) { return pool.p + o; }
    const char *estr(uint32_t o) { return epool.p + o; }
    uint32_t intern(const char *s) { return keep(pool, s); }
    static uint32_t keep(Vec<char> &v, const char *s);
    bool path_of(int32_t node, char *o, int n);
    bool path_in(int32_t par, const char *name, char *o, int n);
    bool scan(char *msg, int msglen);
    int32_t owner(uint32_t c);
    uint32_t fat0(uint32_t c);
    void dir_sector(int32_t d, uint32_t s, uint8_t *b);
    bool file_sector(int32_t f, uint32_t off, uint8_t *b);
    bool synth(uint32_t lba, uint8_t *b);
    void close_handles();

    uint32_t ofind(uint32_t lba);
    bool rd(uint32_t lba, uint8_t *b);
    bool wr(uint32_t lba, const uint8_t *b);
    bool store(uint32_t slot, uint8_t *b, bool w);

    uint32_t fat(uint32_t c);
    uint32_t lba_of(uint32_t c) { return data0 + (c - 2) * spc; }
    bool walk();
    bool walk_dir(int32_t e, uint32_t start, uint8_t *seen);
    bool chain_ok(uint32_t start, uint32_t need, uint8_t *seen, const uint8_t *touched, bool *hit);
    int32_t child(int32_t par, const char *name);
    int step();                           // 0 done, 1 more, -1 a failure of the medium
    int step_ent(Ent &e);
    int copy_step(Ent &e, const char *to);
    int make_way(int32_t par, const char *name, int32_t self);
    int remove_tree(int32_t n);
    void drop_plan();
    bool bad(const char *what, const char *path);
};

FatDir::FatDir(CoreFs *f, CoreIo *i)
    : host_rw(false), fs(f), io(i), total(0), spc(0), nclus(0), fatsz(0), data0(0), used_clus(0), skipped(0), hclock(0), htab(0), hsize(0), scratch(0), wseq(1), folded(1), looked(1), full_told(false),
      phase(P_NONE), plan_seq(0), broken(false), progress(false), kept(false), cur(0), out(0), out_pos(0), out_clus(0), chunk(0), retry_at(0), failed_seq(0), failed(false), fsec_no(NONE), fsec_seq(0)
{
    report[0] = 0;
    aside[0] = 0;
    memset(heap, 0, sizeof(heap));
    for (int k = 0; k < NH; k++) {
        h[k].node = -1;
        h[k].f = 0;
        h[k].len = 0;
        h[k].used = 0;
    }
}

FatDir::~FatDir()
{
    drop_plan();
    close_handles();
    if (aside[0]) {
        fs->rename(bak_path, aside);
    }
    if (scratch) {
        fs->close(scratch);
        fs->remove(scratch_path);
    }
    for (unsigned k = 0; k < sizeof(heap) / sizeof(heap[0]); k++) {
        free(heap[k]);
    }
    free(htab);
    free(chunk);
}

uint32_t FatDir::keep(Vec<char> &v, const char *s)              // s must not lie in v (it can move)
{
    uint32_t l = (uint32_t)strlen(s) + 1, at = v.n;
    if (!v.room(v.n + l)) {
        return NONE;
    }
    memcpy(v.p + at, s, l);
    v.n += l;
    return at;
}

bool FatDir::path_in(int32_t par, const char *name, char *o, int n)
{
    if (!path_of(par, o, n)) {
        return false;
    }
    size_t l = strlen(o), k = strlen(name);
    if (l + 1 + k >= (size_t)n) {
        return false;
    }
    o[l] = '/';
    memcpy(o + l + 1, name, k + 1);
    return true;
}
bool FatDir::path_of(int32_t node, char *o, int n)
{
    int32_t chain[64];
    int d = 0;
    while (node > 0) {
        if (d == 64) {
            return false;
        }
        chain[d++] = node;
        node = nodes[node].par;
    }
    snprintf(o, (size_t)n, "%s", base);
    size_t l = strlen(o);
    while (d--) {
        const char *s = str(nodes[chain[d]].name);
        size_t k = strlen(s);
        if (l + 1 + k >= (size_t)n) {
            return false;
        }
        o[l++] = '/';
        memcpy(o + l, s, k + 1);
        l += k;
    }
    return true;
}

// ---- the mount: the tree is read once, breadth first ---------------------------------------------------------------------------------------------
bool FatDir::scan(char *msg, int msglen)
{
    Node r;
    memset(&r, 0, sizeof(r));
    r.par = -1;
    r.flags = F_DIR | F_LIVE;
    r.name = r.name0 = intern("");
    if (r.name == NONE || !nodes.add(r)) {
        snprintf(msg, (size_t)msglen, "Not enough memory for this folder.");
        return false;
    }
    uint32_t cap = 128;
    FsEntry *l = (FsEntry *)malloc(cap * sizeof(FsEntry));
    static char p[FS_PATH_MAX];
    static uint16_t u[256];
    for (uint32_t d = 0; d < nodes.n; d++) {
        if (!(nodes[d].flags & F_DIR)) {
            continue;
        }
        int n = -1;
        if (!path_of((int32_t)d, p, sizeof(p))) {
            skipped++;                                               // deeper than a path can name: the folder stays empty on the card
            n = 0;
        }
        while (l && n < 0) {
            n = fs->list(p, l, (int)cap);
            if (n < 0) {
                if (d == 0) {
                    snprintf(msg, (size_t)msglen, "This folder cannot be read.");
                    free(l);
                    return false;
                }
                skipped++;
                n = 0;
            } else if (n >= (int)cap && cap < XFD_ENTRIES_MAX) {        // full: there may be more
                free(l);
                cap *= 4;
                l = (FsEntry *)malloc(cap * sizeof(FsEntry));
                n = -1;
            }
        }
        if (!l) {
            snprintf(msg, (size_t)msglen, "Not enough memory for a folder with this many files.");
            return false;
        }
        nodes[d].first = nodes.n;
        uint32_t slot = 2;                                           // "." and ".."; in the root the label and an unused one
        for (int i = 0; i < n; i++) {
            const FsEntry &e = l[i];
            int units = utf8_to_16(e.name, u);
            char q[72];
            snprintf(q, sizeof(q), "%s", tmpdir + strlen(tmpdir) - 5);     // "trx64" in the medium's root: the app's own
            bool own = d == 0 && !strchr(base + 1, '/') && !strcasecmp(e.name, q);
            if (e.name[0] == '.' || (e.attr & (FS_ATTR_HIDDEN | FS_ATTR_SYSTEM)) || own) {
                continue;                                            // what the host hides is not for the X16
            }
            if (units <= 0 || (!e.dir && (e.size > 0xFFFFFFFFull))) {
                skipped++;
                continue;
            }
            if (nodes.n > XFD_ENTRIES_MAX) {
                snprintf(msg, (size_t)msglen, "More than %u files and folders in there: choose a folder further down.", (unsigned)XFD_ENTRIES_MAX);
                free(l);
                return false;
            }
            Node k;
            memset(&k, 0, sizeof(k));
            uint8_t s83[11];
            k.par = (int32_t)d;
            k.name = k.name0 = intern(e.name);
            k.flags = (uint8_t)(F_LIVE | (e.dir ? F_DIR : 0));
            k.size = k.size0 = e.dir ? 0 : (uint32_t)e.size;
            k.fdate = e.fdate ? e.fdate : (uint16_t)((2026 - 1980) << 9 | 1 << 5 | 1);
            k.ftime = e.ftime;
            k.slot = slot;
            k.nslots = plain_83(e.name, s83) ? 1 : 1 + ((uint32_t)units + 12) / 13;
            slot += k.nslots;
            if (k.name == NONE || !nodes.add(k)) {
                snprintf(msg, (size_t)msglen, "Not enough memory for this folder.");
                free(l);
                return false;
            }
            nodes[d].nkids++;
        }
        nodes[d].size0 = slot * 32;                                  // a folder's bytes, for its clusters
    }
    free(l);
    return true;
}

bool FatDir::build(int unit, const char *folder, uint64_t bytes, char *msg, int msglen)
{
    snprintf(base, sizeof(base), "%s", folder);
    size_t bl = strlen(base);
    while (bl > 1 && base[bl - 1] == '/') {
        base[--bl] = 0;
    }
    const char *sl = bl > 1 ? strchr(base + 1, '/') : 0;
    size_t rl = sl ? (size_t)(sl - base) : bl;
    uint64_t sz;
    bool isdir = false;
    if (bl < 2 || rl > 24 || strlen(folder) >= sizeof(base)) {
        snprintf(msg, (size_t)msglen, "Choose a folder on a medium.");
        return false;
    }
    if (sl && (!fs->stat(base, &sz, &isdir) || !isdir)) {
        snprintf(msg, (size_t)msglen, "%s is not a folder.", base);
        return false;
    }
    char root[32];
    memcpy(root, base, rl);
    root[rl] = 0;
    snprintf(tmpdir, sizeof(tmpdir), "%s/trx64", root);
    snprintf(scratch_path, sizeof(scratch_path), "%s/x16card%d.scratch", tmpdir, unit);
    snprintf(tmp_path, sizeof(tmp_path), "%s/x16card%d.new", tmpdir, unit);
    snprintf(bak_path, sizeof(bak_path), "%s/x16card%d.old", tmpdir, unit);
    int v = 0;
    for (const char *s = sl ? strrchr(base, '/') + 1 : base + 1; *s && v < 11; s++) {
        char c = *s >= 'a' && *s <= 'z' ? (char)(*s - 32) : *s;
        if ((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' || (c == ' ' && v)) {
            vol[v++] = c;
        }
    }
    while (v < 11) {
        vol[v] = v ? ' ' : 'X';
        v++;
    }
    vol[11] = 0;
    if (!scan(msg, msglen)) {
        return false;
    }
    host_rw = fs->writable(base) && fs->mkdir(tmpdir) && fs->save(scratch_path, "", 0);   // the probe is the scratch file's own place
    if (host_rw) {
        fs->remove(scratch_path);
        fs->remove(tmp_path);                                        // half a file of a run that was cut
    }
    // the geometry: the largest cluster that still gives a FAT32 its number of clusters; a tree larger than the size asked for makes the card larger
    uint64_t mb = bytes >> 20;
    if (mb < XFD_MIN_MB) {
        mb = XFD_MIN_MB;
    }
    for (;; mb += mb / 2) {
        if (mb > XFD_MAX_MB) {
            mb = XFD_MAX_MB;
        }
        total = (uint32_t)(mb * 2048);
        for (spc = 64; spc > 1 && (total - PART) / spc < 66600; spc /= 2) {
        }
        uint32_t ps = total - PART;
        fatsz = (ps / spc + 2 + 127) / 128;
        data0 = PART + RSVD + 2 * fatsz;
        nclus = (total - data0) / spc;
        uint64_t need = 0;
        for (uint32_t i = 0; i < nodes.n; i++) {
            need += ((uint64_t)nodes[i].size0 + spc * SEC - 1) / (spc * SEC);
        }
        if (need + 16 * 2048 / spc <= nclus) {                       // and 16 MB to write into
            break;
        }
        if (mb == XFD_MAX_MB) {
            snprintf(msg, (size_t)msglen, "This folder holds more than a card of %u GB can.", (unsigned)(XFD_MAX_MB / 1024));
            return false;
        }
    }
    uint32_t c = 2;
    for (uint32_t i = 0; i < nodes.n; i++) {
        Node &k = nodes[i];
        k.ncl = (uint32_t)(((uint64_t)k.size0 + spc * SEC - 1) / (spc * SEC));
        k.clus = k.ncl ? c : 0;
        k.start = k.clus;
        c += k.ncl;
        if (k.ncl && !ext.add(i)) {
            snprintf(msg, (size_t)msglen, "Not enough memory for this folder.");
            return false;
        }
    }
    used_clus = c - 2;
    if (skipped) {
        snprintf(report, sizeof(report), "%u entries left out (names, sizes or folders that cannot be read)", (unsigned)skipped);
    }
    return true;
}

// ---- the sectors nobody has written ------------------------------------------------------------------------------------------------------------------
int32_t FatDir::owner(uint32_t c)
{
    uint32_t lo = 0, hi = ext.n;
    while (lo < hi) {
        uint32_t m = (lo + hi) / 2;
        if (nodes[ext[m]].clus <= c) {
            lo = m + 1;
        } else {
            hi = m;
        }
    }
    if (!lo) {
        return -1;
    }
    const Node &k = nodes[ext[lo - 1]];
    return c < k.clus + k.ncl ? (int32_t)ext[lo - 1] : -1;
}

uint32_t FatDir::fat0(uint32_t c)
{
    if (c < 2) {
        return c ? EOC : 0x0FFFFFF8;
    }
    if (c >= used_clus + 2) {
        return 0;
    }
    const Node &k = nodes[owner(c)];                                 // the originals have no gaps
    return c + 1 == k.clus + k.ncl ? EOC : c + 1;
}

static void dirent(uint8_t *b, const uint8_t *n83, uint8_t attr, uint32_t clus, uint32_t size, uint16_t fdate, uint16_t ftime)
{
    memset(b, 0, 32);
    memcpy(b, n83, 11);
    b[11] = attr;
    put16(b + 14, ftime);
    put16(b + 16, fdate);
    put16(b + 18, fdate);
    put16(b + 20, clus >> 16);
    put16(b + 22, ftime);
    put16(b + 24, fdate);
    put16(b + 26, clus);
    put32(b + 28, size);
}

void FatDir::dir_sector(int32_t d, uint32_t s, uint8_t *b)
{
    memset(b, 0, SEC);
    const Node &dn = nodes[d];
    uint32_t s0 = s * 16;
    if (s == 0) {
        if (d == 0) {
            dirent(b, (const uint8_t *)vol, 0x08, 0, 0, dn.fdate ? dn.fdate : 0x5C21, 0);
            b[32] = 0xE5;
        } else {
            uint8_t dot[11];
            memset(dot, ' ', 11);
            dot[0] = '.';
            dirent(b, dot, 0x10, dn.clus, 0, dn.fdate, dn.ftime);
            dot[1] = '.';
            // the parent as mounted: children are neighbours, so the parent is the folder whose range holds d; its par may have moved since, clus has not
            uint32_t pc = 0;
            for (uint32_t i = 1; i < ext.n && ext[i] < (uint32_t)d; i++) {
                const Node &q = nodes[ext[i]];
                if ((q.flags & F_DIR) && (uint32_t)d >= q.first && (uint32_t)d < q.first + q.nkids) {
                    pc = q.clus;
                    break;
                }
            }
            dirent(b + 32, dot, 0x10, pc, 0, dn.fdate, dn.ftime);
        }
    }
    uint32_t lo = 0, hi = dn.nkids;                                    // the last child that begins at or before s0
    while (lo < hi) {
        uint32_t m = (lo + hi) / 2;
        if (nodes[dn.first + m].slot <= s0) {
            lo = m + 1;
        } else {
            hi = m;
        }
    }
    static uint16_t u[270];
    for (uint32_t i = lo ? lo - 1 : 0; i < dn.nkids; i++) {
        const Node &k = nodes[dn.first + i];
        if (k.slot >= s0 + 16) {
            break;
        }
        uint8_t n83[11];
        const char *name = str(k.name0);
        if (k.nslots == 1) {
            plain_83(name, n83);
        } else {
            made_83(name, i, n83);
            int n = utf8_to_16(name, u);
            u[n] = 0;
            for (int x = n + 1; x < n + 14; x++) {
                u[x] = 0xFFFF;
            }
            uint8_t sum = sum_83(n83);
            uint32_t nl = k.nslots - 1;
            for (uint32_t j = 0; j < nl; j++) {                          // the last part comes first
                uint32_t at = k.slot + j;
                if (at < s0 || at >= s0 + 16) {
                    continue;
                }
                uint8_t *e = b + (at - s0) * 32;
                uint32_t ord = nl - j;
                memset(e, 0, 32);
                e[0] = (uint8_t)(ord | (j == 0 ? 0x40 : 0));
                e[11] = 0x0F;
                e[13] = sum;
                for (int x = 0; x < 13; x++) {
                    put16(e + LFN_AT[x], u[(ord - 1) * 13 + (uint32_t)x]);
                }
            }
        }
        uint32_t at = k.slot + k.nslots - 1;
        if (at >= s0 && at < s0 + 16) {
            dirent(b + (at - s0) * 32, n83, (k.flags & F_DIR) ? 0x10 : 0x20, k.clus, (k.flags & F_DIR) ? 0 : k.size0, k.fdate, k.ftime);
        }
    }
}

void FatDir::close_handles()
{
    for (int k = 0; k < NH; k++) {
        if (h[k].f) {
            fs->close(h[k].f);
        }
        h[k].f = 0;
        h[k].node = -1;
        h[k].len = 0;
    }
}

// 512 bytes at `off` of a host file, zeros behind its end; a few files stay open, each with a read-ahead.
bool FatDir::file_sector(int32_t f, uint32_t off, uint8_t *b)
{
    memset(b, 0, SEC);
    Node &k = nodes[f];
    if (!(k.flags & F_LIVE) || k.start != k.clus) {
        return true;                                                 // deleted, or replaced by a file in other clusters: nobody's data any more
    }
    int best = 0;
    for (int i = 0; i < NH; i++) {
        if (h[i].node == f) {
            best = i;
            break;
        }
        if (h[i].used < h[best].used) {
            best = i;
        }
    }
    Handle &w = h[best];
    if (w.node != f) {
        if (w.f) {
            fs->close(w.f);
        }
        w.node = -1;
        w.len = 0;
        static char p[FS_PATH_MAX];
        w.f = path_of(f, p, sizeof(p)) ? fs->open(p, false) : 0;
        if (!w.f) {
            return false;
        }
        w.node = f;
    }
    w.used = ++hclock;
    if (off < w.off || off >= w.off + w.len) {
        uint64_t sz = w.f->size();
        uint32_t at = off & ~(RA - 1);
        const uint32_t want = w.len && at == w.off + w.len ? RA_RUN : RA;
        w.len = 0;
        if (off >= sz) {
            return true;
        }
        uint32_t n = sz - at < want ? (uint32_t)(sz - at) : want;
        if (!w.f->read(at, w.buf, n)) {
            fs->close(w.f);                                           // the medium was changed or is gone: opened again at the next try
            w.f = 0;
            w.node = -1;
            return false;
        }
        w.off = at;
        w.len = n;
    }
    uint32_t n = w.off + w.len - off;
    memcpy(b, w.buf + (off - w.off), n < SEC ? n : SEC);
    return true;
}

bool FatDir::synth(uint32_t lba, uint8_t *b)
{
    if (lba >= data0) {
        uint32_t c = 2 + (lba - data0) / spc, s = (lba - data0) % spc;
        int32_t o = c < used_clus + 2 ? owner(c) : -1;
        if (o < 0) {
            memset(b, 0, SEC);
            return true;
        }
        uint32_t so = (c - nodes[o].clus) * spc + s;
        if (nodes[o].flags & F_DIR) {
            dir_sector(o, so, b);
            return true;
        }
        return file_sector(o, so * SEC, b);
    }
    memset(b, 0, SEC);
    if (lba == 0) {
        uint8_t *p = b + 446;
        put32(b + 440, 0x58313664);
        p[1] = 0xFE; p[2] = 0xFF; p[3] = 0xFF;
        p[4] = 0x0C;                                                 // FAT32, LBA
        p[5] = 0xFE; p[6] = 0xFF; p[7] = 0xFF;
        put32(p + 8, PART);
        put32(p + 12, total - PART);
        b[510] = 0x55; b[511] = 0xAA;
        return true;
    }
    if (lba < PART) {
        return true;
    }
    uint32_t r = lba - PART;
    if (r >= RSVD) {
        uint32_t c = (r - RSVD) % fatsz * 128;
        for (uint32_t i = 0; i < 128 && c + i < nclus + 2; i++) {
            put32(b + 4 * i, fat0(c + i));
        }
        return true;
    }
    if (r == 0 || r == 6) {
        b[0] = 0xEB; b[1] = 0x58; b[2] = 0x90;
        memcpy(b + 3, "TRX64MC ", 8);
        put16(b + 11, SEC);
        b[13] = (uint8_t)spc;
        put16(b + 14, RSVD);
        b[16] = 2;
        b[21] = 0xF8;
        put16(b + 24, 63);
        put16(b + 26, 255);
        put32(b + 28, PART);
        put32(b + 32, total - PART);
        put32(b + 36, fatsz);
        put32(b + 44, 2);
        put16(b + 48, 1);
        put16(b + 50, 6);
        b[64] = 0x80;
        b[66] = 0x29;
        put32(b + 67, 0x58313664);
        memcpy(b + 71, vol, 11);
        memcpy(b + 82, "FAT32   ", 8);
        b[510] = 0x55; b[511] = 0xAA;
    } else if (r == 1 || r == 7) {
        put32(b, 0x41615252);
        put32(b + 484, 0x61417272);
        put32(b + 488, nclus - used_clus);
        put32(b + 492, used_clus + 2);
        b[510] = 0x55; b[511] = 0xAA;
    }
    return true;
}

// ---- the overlay -----------------------------------------------------------------------------------------------------------------------------------
uint32_t FatDir::ofind(uint32_t lba)
{
    if (!hsize) {
        return NONE;
    }
    for (uint32_t i = lba * 2654435761u >> 7 & (hsize - 1); htab[i]; i = (i + 1) & (hsize - 1)) {
        if (olba[htab[i] - 1] == lba) {
            return htab[i] - 1;
        }
    }
    return NONE;
}

bool FatDir::store(uint32_t slot, uint8_t *b, bool w)
{
    if (slot < XFD_HEAP_SECTORS) {
        uint8_t *&pg = heap[slot / 64];
        if (!pg && !(pg = (uint8_t *)malloc(64 * SEC))) {
            return false;
        }
        if (w) {
            memcpy(pg + slot % 64 * SEC, b, SEC);
        } else {
            memcpy(b, pg + slot % 64 * SEC, SEC);
        }
        return true;
    }
    if (!scratch) {
        if (!host_rw || !fs->save(scratch_path, "", 0) || !(scratch = fs->open(scratch_path, true))) {
            return false;
        }
    }
    uint64_t at = (uint64_t)(slot - XFD_HEAP_SECTORS) * SEC;
    return w ? scratch->write(at, b, SEC) : scratch->read(at, b, SEC);
}

bool FatDir::rd(uint32_t lba, uint8_t *b)
{
    uint32_t s = ofind(lba);
    return s != NONE ? store(s, b, false) : synth(lba, b);
}

bool FatDir::wr(uint32_t lba, const uint8_t *b)
{
    uint32_t s = ofind(lba);
    if (s != NONE) {
        if (!store(s, (uint8_t *)b, true)) {
            return false;
        }
        oseq[s] = ++wseq;
        return true;
    }
    s = olba.n;
    if (s >= XFD_OVERLAY_MAX) {
        return false;
    }
    if ((s + 1) * 2 > hsize) {
        uint32_t ns = hsize ? hsize * 2 : 1024;
        uint32_t *t = (uint32_t *)calloc(ns, 4);
        if (!t) {
            return false;
        }
        for (uint32_t k = 0; k < s; k++) {
            uint32_t i = olba[k] * 2654435761u >> 7 & (ns - 1);
            while (t[i]) {
                i = (i + 1) & (ns - 1);
            }
            t[i] = k + 1;
        }
        free(htab);
        htab = t;
        hsize = ns;
    }
    if (!olba.room(s + 1) || !oseq.room(s + 1) || !store(s, (uint8_t *)b, true)) {
        return false;
    }
    olba.add(lba);
    oseq.add(++wseq);
    uint32_t i = lba * 2654435761u >> 7 & (hsize - 1);
    while (htab[i]) {
        i = (i + 1) & (hsize - 1);
    }
    htab[i] = s + 1;
    return true;
}

bool FatDir::read(uint64_t off, void *buf, uint32_t len)
{
    if (off % SEC || len % SEC || off + len > size()) {
        return false;
    }
    uint8_t *b = (uint8_t *)buf;
    for (uint32_t l = (uint32_t)(off / SEC); len; len -= SEC, b += SEC) {
        if (!rd(l++, b)) {
            return false;
        }
    }
    return true;
}

bool FatDir::write(uint64_t off, const void *buf, uint32_t len)
{
    if (off % SEC || len % SEC || off + len > size()) {
        return false;
    }
    const uint8_t *b = (const uint8_t *)buf;
    for (uint32_t l = (uint32_t)(off / SEC); len; len -= SEC, b += SEC) {
        if (!wr(l++, b)) {
            if (!full_told) {
                full_told = true;
                note(host_rw ? "SD folder: no room for more changes in this mount. Eject the SD card (what is complete is saved) and mount the folder again."
                             : "SD folder: the medium is read only and the memory for changes is full.");
            }
            return false;
        }
    }
    return true;
}

// ---- the fold-back: the X16's tree -------------------------------------------------------------------------------------------------------------------
uint32_t FatDir::fat(uint32_t c)
{
    uint32_t s = c / 128;
    if (s != fsec_no || fsec_seq != wseq) {
        fsec_no = NONE;
        if (!rd(PART + RSVD + s, fsec)) {
            return NONE;
        }
        fsec_no = s;
        fsec_seq = wseq;
    }
    return get32(fsec + c % 128 * 4) & 0x0FFFFFFF;
}

// Follows a chain and takes its clusters (`seen`: a cluster belongs to one file); `need` clusters at least. *hit: one of them was written since the last fold-back.
bool FatDir::chain_ok(uint32_t c, uint32_t need, uint8_t *seen, const uint8_t *touched, bool *hit)
{
    uint32_t n = 0;
    while (c < 0x0FFFFFF7) {
        if (c < 2 || c >= nclus + 2 || (seen[c / 8] >> c % 8 & 1)) {
            return false;
        }
        seen[c / 8] |= (uint8_t)(1 << c % 8);
        if (n < need && (touched[c / 8] >> c % 8 & 1)) {
            *hit = true;
        }
        n++;
        c = fat(c);
    }
    return c != NONE && n >= need;
}

bool FatDir::walk_dir(int32_t pe, uint32_t c, uint8_t *)
{
    uint8_t b[SEC];
    static uint16_t u[270];
    static char name[800];
    int want = 0, units = 0;
    uint8_t sum = 0;
    for (; c < 0x0FFFFFF7; c = fat(c)) {                                // the chain was checked: it ends
        for (uint32_t s = 0; s < spc; s++) {
            if (!rd(lba_of(c) + s, b)) {
                return false;
            }
            for (int i = 0; i < 16; i++) {
                const uint8_t *e = b + 32 * i;
                if (!e[0]) {
                    return true;
                }
                if (e[0] == 0xE5) {
                    want = 0;
                    units = 0;
                    continue;
                }
                if ((e[11] & 0x3F) == 0x0F) {
                    int ord = e[0] & 0x1F;
                    if (e[0] & 0x40) {
                        want = ord;
                        sum = e[13];
                        units = ord * 13;
                    }
                    if (!ord || ord > 20 || ord != want || e[13] != sum) {
                        want = 0;
                        units = 0;
                        continue;
                    }
                    for (int x = 12; x >= 0; x--) {
                        uint32_t v = get16(e + LFN_AT[x]);
                        u[(ord - 1) * 13 + x] = (uint16_t)v;
                        if (!v) {
                            units = (ord - 1) * 13 + x;
                        }
                    }
                    want--;
                    continue;
                }
                bool lfn = units > 0 && want == 0 && sum_83(e) == sum;
                int n = units;
                want = 0;
                units = 0;
                if ((e[11] & 0x08) || e[0] == '.') {
                    continue;
                }
                if (!lfn) {
                    n = 0;
                    for (int x = 0; x < 11; x++) {
                        if (x == 8 && e[8] != ' ') {
                            u[n++] = '.';
                        }
                        uint8_t ch = e[x];
                        if (ch == ' ') {
                            continue;
                        }
                        if (ch >= 'A' && ch <= 'Z' && (e[12] & (x < 8 ? 0x08 : 0x10))) {
                            ch = (uint8_t)(ch + 32);
                        }
                        u[n++] = ch < 128 ? ch : '_';
                    }
                }
                if (!utf16_to_8(u, n, name, sizeof(name)) || strlen(name) > FS_NAME_MAX) {
                    broken = true;
                    continue;
                }
                Ent t;
                memset(&t, 0, sizeof(t));
                t.pent = pe;
                t.name = keep(epool, name);
                t.start = get16(e + 20) << 16 | get16(e + 26);
                t.dir = (e[11] & 0x10) != 0;
                t.size = t.dir ? 0 : get32(e + 28);
                t.node = -1;
                if (t.name == NONE || ents.n >= 2 * XFD_ENTRIES_MAX || !ents.add(t)) {
                    return false;
                }
            }
        }
    }
    return true;
}

// The X16's tree into ents[], each entry with the host object it is. False: it cannot be read now (memory, medium).
bool FatDir::walk()
{
    ents.n = 0;
    broken = false;
    epool.n = 0;
    for (uint32_t i = 0; i < nodes.n; i++) {
        nodes[i].flags &= (uint8_t)~(F_SEEN | F_HOLD);
    }
    nodes[0].flags |= F_SEEN;
    // a card the X16 has formatted is another card: the folder is left as it is
    uint8_t a[SEC], b[SEC];
    for (int k = 0; k < 2; k++) {
        uint32_t l = k ? PART : 0;
        if (ofind(l) != NONE) {
            if (!rd(l, a) || !synth(l, b)) {
                return false;
            }
            if (k ? memcmp(a + 11, b + 11, 41) : memcmp(a + 446, b + 446, 16)) {
                broken = true;
                note("The X16 has formatted the SD card: the folder keeps its files, nothing of the new card is saved.");
                return true;
            }
        }
    }
    uint32_t nb = (nclus + 2) / 8 + 1;
    uint8_t *seen = (uint8_t *)calloc(nb, 2);
    if (!seen) {
        return false;
    }
    uint8_t *touched = seen + nb;
    for (uint32_t s = 0; s < olba.n; s++) {
        if (oseq[s] > folded && olba[s] >= data0) {
            uint32_t c = 2 + (olba[s] - data0) / spc;
            if (c < nclus + 2) {
                touched[c / 8] |= (uint8_t)(1 << c % 8);
            }
        }
    }
    // the host objects by their first cluster
    uint32_t hs = 64;
    while (hs < nodes.n * 2) {
        hs *= 2;
    }
    uint32_t *by = (uint32_t *)calloc(hs, 4);
    if (!by) {
        free(seen);
        return false;
    }
    for (uint32_t i = 1; i < nodes.n; i++) {
        if ((nodes[i].flags & F_LIVE) && nodes[i].start) {
            uint32_t x = nodes[i].start * 2654435761u >> 7 & (hs - 1);
            while (by[x]) {
                x = (x + 1) & (hs - 1);
            }
            by[x] = i;
        }
    }
    auto by_start = [&](const Ent &t) -> int32_t {
        for (uint32_t x = t.start * 2654435761u >> 7 & (hs - 1); by[x]; x = (x + 1) & (hs - 1)) {
            const Node &k = nodes[by[x]];
            if (k.start == t.start && !(k.flags & F_SEEN) && !!(k.flags & F_DIR) == t.dir) {
                return (int32_t)by[x];
            }
        }
        return -1;
    };
    bool ok = true, hit = false;
    if (!chain_ok(2, 1, seen, touched, &hit)) {
        broken = true;
    } else {
        ok = walk_dir(-1, 2, seen);
    }
    for (uint32_t i = 0; ok && i < ents.n; i++) {
        Ent t = ents[i];
        hit = false;
        uint32_t need = t.dir ? 1 : (uint32_t)(((uint64_t)t.size + spc * SEC - 1) / (spc * SEC));
        if ((need || t.start) && !chain_ok(t.start, need, seen, touched, &hit)) {
            broken = true;                                           // written half, or damaged: this entry is left alone, and nothing is deleted
            ents[i].done = true;
            continue;
        }
        int32_t nd = -1;
        if (t.start && (t.dir || !(touched[t.start / 8] >> t.start % 8 & 1))) {
            nd = by_start(t);
        }
        if (nd >= 0) {
            nodes[nd].flags |= F_SEEN;
        }
        ents[i].node = nd;
        ents[i].changed = hit;
        if (t.dir) {
            ok = walk_dir((int32_t)i, t.start, seen);
        }
    }
    // The same first cluster is the same file under any name. When that cluster was written it can also be a new file in a deleted one's place: the host ends up the same either way,
    // and the old host file is where the sectors come from that were not written. Only in a damaged tree, where nothing may be lost, the old file is kept as it is (F_HOLD).
    for (uint32_t i = 0; ok && i < ents.n; i++) {
        Ent &t = ents[i];
        int32_t nd = t.done || t.dir || t.node >= 0 || !t.start ? -1 : by_start(t);
        if (nd >= 0) {
            nodes[nd].flags |= broken ? F_HOLD : F_SEEN;
            t.node = broken ? -1 : nd;
        }
    }
    // what no cluster names goes by its name, once every cluster has spoken: of two files that changed names, the one written anew must not take the other's host file
    for (uint32_t i = 0; ok && i < ents.n; i++) {
        Ent &t = ents[i];
        if (t.done) {
            continue;
        }
        if (t.node < 0 && (t.pent < 0 || ents[t.pent].node >= 0)) {
            int32_t nd = child(t.pent < 0 ? 0 : ents[t.pent].node, estr(t.name));
            if (nd >= 0 && !(nodes[nd].flags & (F_SEEN | F_HOLD)) && !!(nodes[nd].flags & F_DIR) == t.dir) {
                nodes[nd].flags |= F_SEEN;
                t.node = nd;
            }
        }
        t.changed = t.node < 0 || (!t.dir && (t.changed || nodes[t.node].size != t.size || nodes[t.node].start != t.start));
        if (t.dir && t.node >= 0) {
            nodes[t.node].start = t.start;
        }
    }
    free(by);
    free(seen);
    return ok;
}

// The host object `name` in the folder `par` (as FAT compares: without regard to case), -1 none.
int32_t FatDir::child(int32_t par, const char *name)
{
    for (uint32_t i = 1; i < nodes.n; i++) {
        if (nodes[i].par == par && (nodes[i].flags & F_LIVE) && !strcasecmp(str(nodes[i].name), name)) {
            return (int32_t)i;
        }
    }
    return -1;
}

bool FatDir::bad(const char *what, const char *path)
{
    char m[200], s[64];
    const char *b = strrchr(path, '/');
    fs_short_name(s, sizeof(s), b ? b + 1 : path);
    snprintf(m, sizeof(m), "SD folder: %s \"%s\" failed (medium full, write protected or gone?). It is tried again.", what, s);
    note(m);
    return false;
}

void FatDir::drop_plan()
{
    if (out) {
        fs->close(out);
        out = 0;
        fs->remove(tmp_path);
    }
    ents.n = 0;
    phase = P_NONE;
}

// Deletes a host object that the X16 has deleted, a folder with what is left in it that the X16 knew. 0 done (or a folder that still holds files the card did not show), -1 failed.
int FatDir::remove_tree(int32_t n)
{
    if (nodes[n].flags & F_DIR) {
        for (uint32_t i = 1; i < nodes.n; i++) {
            if (nodes[i].par == n && (nodes[i].flags & F_LIVE)) {
                if (nodes[i].flags & F_SEEN) {
                    return 0;                                        // moves out of here first; the delete pass comes back
                }
                int r = remove_tree((int32_t)i);
                if (r) {
                    return r;
                }
            }
        }
    }
    static char p[FS_PATH_MAX];
    if (!path_of(n, p, sizeof(p))) {
        return -1;
    }
    close_handles();
    uint64_t sz;
    bool d;
    if (!fs->remove(p) && fs->stat(p, &sz, &d)) {
        if (nodes[n].flags & F_DIR) {                                // hidden or left-out files in it: the folder stays on the host
            kept = true;
            nodes[n].flags &= (uint8_t)~F_LIVE;
            return 0;
        }
        bad("deleting", p);
        return -1;
    }
    nodes[n].flags &= (uint8_t)~F_LIVE;
    return 0;
}

// Is the place (par, name) free for `self` (-1: a new object)? 1 yes, 0 not yet (what is there moves away later), -1 failed, -2 a host file the card never showed is there.
int FatDir::make_way(int32_t par, const char *name, int32_t self)
{
    int32_t t = child(par, name);
    if (t >= 0 && t != self) {
        if (nodes[t].flags & F_SEEN) {
            for (uint32_t i = 0; i < ents.n; i++) {
                if (ents[i].node == t && ents[i].done) {
                    return -2;                                        // it had to stay where it is
                }
            }
            return 0;
        }
        if (broken) {
            return -2;                                               // nothing is deleted on the word of a damaged tree
        }
        if (remove_tree(t)) {
            return -1;
        }
        return nodes[t].flags & F_LIVE ? 0 : make_way(par, name, self);
    }
    if (t == self && t >= 0) {
        return 0;                                                    // only the case differs: through a temporary name
    }
    static char p[FS_PATH_MAX];
    uint64_t sz;
    bool d;
    if (!path_in(par, name, p, sizeof(p))) {
        return -2;
    }
    return fs->stat(p, &sz, &d) ? -2 : 1;
}

const uint32_t CHUNK = 16384;

// The content of a file of the X16 into the temporary file, a piece per call; then it takes the place `to`. 1 more, 0 done, -1 failed.
int FatDir::copy_step(Ent &e, const char *to)
{
    if (!out) {
        if (!chunk && !(chunk = (uint8_t *)malloc(CHUNK))) {
            return -1;
        }
        if (!fs->save(tmp_path, "", 0) || !(out = fs->open(tmp_path, true))) {
            bad("writing", to);
            return -1;
        }
        out_pos = 0;
        out_clus = e.start;
    }
    if (out_pos < e.size) {
        uint32_t n = 0;
        while (n < CHUNK && out_pos + n < e.size) {
            uint32_t so = (out_pos + n) / SEC % spc;
            if (!rd(lba_of(out_clus) + so, chunk + n)) {
                bad("reading", to);
                return -1;
            }
            n += SEC;
            if (so == spc - 1 && out_pos + n < e.size) {
                out_clus = fat(out_clus);
                if (out_clus < 2 || out_clus >= nclus + 2) {
                    return -1;
                }
            }
        }
        if (n > e.size - out_pos) {
            n = e.size - out_pos;
        }
        if (!out->write(out_pos, chunk, n)) {
            bad("writing", to);
            return -1;
        }
        out_pos += n;
        return 1;
    }
    bool ok = out->sync();
    fs->close(out);
    out = 0;
    close_handles();
    // the old file steps aside until the new one is in its place
    bool had = e.node >= 0;
    if (ok && had) {
        uint64_t sz;
        bool d;
        if (fs->stat(bak_path, &sz, &d)) {                             // left by a run that was cut between the two renames: kept under a number of its own
            char k[80];
            for (unsigned i = 1; i < 1000; i++) {
                snprintf(k, sizeof(k), "%s.%u", bak_path, i);
                if (!fs->stat(k, &sz, &d)) {
                    fs->rename(bak_path, k);
                    break;
                }
            }
        }
        ok = fs->rename(to, bak_path);
    }
    if (ok && !fs->rename(tmp_path, to)) {
        ok = false;
        if (had && !fs->rename(bak_path, to)) {
            snprintf(aside, sizeof(aside), "%s", to);                 // the medium fails right now: put back as soon as it answers (step)
        }
    }
    if (!ok) {
        fs->remove(tmp_path);
        bad("replacing", to);
        return -1;
    }
    if (had) {
        fs->remove(bak_path);
    }
    return 0;
}

// One entry of the X16's tree onto the host. 0 done, 1 call again for the same entry, 2 not yet (its place is not free), -1 failed.
int FatDir::step_ent(Ent &e)
{
    if (e.pent >= 0 && !ents[e.pent].done) {
        return 2;
    }
    int32_t par = e.pent < 0 ? 0 : ents[e.pent].node;
    if (par < 0) {                                                    // the folder itself was left out
        e.done = true;
        return 0;
    }
    const char *name = estr(e.name);
    static char p[FS_PATH_MAX], q[FS_PATH_MAX];
    if (!path_in(par, name, p, sizeof(p))) {
        broken = true;
        e.done = true;
        return 0;
    }
    bool moved = e.node >= 0 && (nodes[e.node].par != par || strcmp(str(nodes[e.node].name), name));
    if (!out && (e.node < 0 || moved)) {
        int w = make_way(par, name, e.node);
        if (w == -1) {
            return -1;
        }
        if (w == 0) {
            return 2;
        }
        if (w == -2) {
            char m[200], s[64];
            fs_short_name(s, sizeof(s), name);
            snprintf(m, sizeof(m), "SD folder: \"%s\" is not saved, a file of that name that the card does not show is in the folder.", s);
            note(m);
            broken = true;
            if (e.node < 0) {
                e.done = true;
                return 0;
            }
            moved = false;                                           // keeps its old name on the host; its content is still saved below
            if (!path_of(e.node, p, sizeof(p))) {
                return -1;
            }
        }
    }
    if (moved) {
        if (!path_of(e.node, q, sizeof(q))) {
            return -1;
        }
        uint32_t nn = intern(name);
        close_handles();
        if (nn == NONE || !fs->rename(q, p)) {
            bad("renaming", q);
            return -1;
        }
        nodes[e.node].name = nn;
        nodes[e.node].par = par;
        return e.changed && !e.dir ? 1 : (e.done = true, 0);
    }
    if (e.changed) {
        if (e.dir) {
            if (!fs->mkdir(p)) {
                bad("making the folder", p);
                return -1;
            }
        } else {
            int r = copy_step(e, p);
            if (r) {
                return r;
            }
        }
        if (e.node < 0) {
            Node k;
            memset(&k, 0, sizeof(k));
            k.name = k.name0 = intern(estr(e.name));
            k.par = par;
            k.flags = (uint8_t)(F_LIVE | F_SEEN | (e.dir ? F_DIR : 0));
            if (k.name == NONE || !nodes.add(k)) {
                return -1;
            }
            e.node = (int32_t)nodes.n - 1;
        }
        nodes[e.node].start = e.start;
        nodes[e.node].size = e.size;
    }
    e.done = true;
    return 0;
}

int FatDir::step()
{
    if (aside[0]) {
        if (!fs->rename(bak_path, aside)) {
            return -1;
        }
        aside[0] = 0;
    }
    if (phase != P_NONE && plan_seq != wseq) {
        drop_plan();                                                  // the X16 has written meanwhile: look again
    }
    if (phase == P_NONE) {
        if (wseq == looked) {
            return 0;
        }
        plan_seq = wseq;
        if (!walk()) {
            ents.n = 0;
            return -1;
        }
        phase = P_ENTS;
        cur = 0;
        progress = false;
        kept = false;
        return 1;
    }
    if (phase == P_ENTS) {
        // rounds over the entries until all are done; a round without progress is a ring of renames, opened through a temporary name
        for (; cur < ents.n && ents[cur].done; cur++) {
        }
        if (cur < ents.n) {
            int r = step_ent(ents[cur]);
            if (r < 0) {
                return -1;
            }
            if (r == 0) {
                progress = true;
            }
            if (r != 1) {
                cur++;
            }
            return 1;
        }
        uint32_t left = 0, first = NONE;
        for (uint32_t i = 0; i < ents.n; i++) {
            if (!ents[i].done) {
                left++;
                if (first == NONE && ents[i].node >= 0 && (ents[i].pent < 0 || ents[ents[i].pent].done)) {
                    first = i;
                }
            }
        }
        if (left && !progress) {
            if (first == NONE) {
                broken = true;                                       // cannot be placed at all; told as incomplete below
                left = 0;
            } else {
                int32_t n = ents[first].node;
                static char p[FS_PATH_MAX], q[FS_PATH_MAX];
                char t[24];
                snprintf(t, sizeof(t), "X16TMP%u.$$$", (unsigned)n);
                uint32_t nn = intern(t);
                close_handles();
                if (nn == NONE || !path_of(n, p, sizeof(p)) || !path_in(nodes[n].par, t, q, sizeof(q)) || !fs->rename(p, q)) {
                    bad("renaming", p);
                    return -1;
                }
                nodes[n].name = nn;
            }
        }
        if (left) {
            cur = 0;
            progress = false;
            return 1;
        }
        phase = P_DEL;
        cur = 1;
        return 1;
    }
    if (!broken) {
        for (; cur < nodes.n; cur++) {
            if ((nodes[cur].flags & (F_LIVE | F_SEEN)) == F_LIVE) {
                if (remove_tree((int32_t)cur)) {
                    return -1;
                }
                cur++;
                return 1;
            }
        }
    }
    uint32_t n = ents.n;
    bool b = broken;
    looked = plan_seq;
    if (!b) {
        folded = plan_seq;                                            // else what was written counts as changed again at the next look
    }
    phase = P_NONE;
    ents.n = 0;
    printf("[x16card] saved: %u entries%s%s\n", (unsigned)n, b ? ", the card's tree is damaged or incomplete: nothing was deleted" : "", kept ? ", a folder with files the card does not show was kept" : "");
    return 0;
}

bool FatDir::idle_slice()
{
    uint32_t t0 = io->now_ms();
    if (!host_rw || (failed && failed_seq == wseq && (int32_t)(t0 - retry_at) < 0)) {
        return false;
    }
    failed = false;
    int r;
    do {
        r = step();
    } while (r > 0 && io->now_ms() - t0 < XFD_SLICE_MS);
    if (r < 0) {
        drop_plan();
        failed = true;
        failed_seq = wseq;
        retry_at = io->now_ms() + 10000;
    }
    return r > 0;
}

bool FatDir::sync()
{
    if (!host_rw) {
        return true;
    }
    int r;
    while ((r = step()) > 0) {
    }
    if (r < 0) {
        drop_plan();
    }
    return r == 0;
}

// ---- the table (folderhd_api.h). Its "cylinder" is 1 MB here: only the engine's upper bound is counted in it. ----------------------------------------------
uint32_t api_max(uint64_t bytes)
{
    uint64_t mb = bytes >> 20;
    return mb > XFD_MAX_MB ? XFD_MAX_MB : (uint32_t)mb;
}

uint64_t api_offer(CoreFs *fs, const char *folder, uint32_t max, uint64_t)
{
    // what the X16 can fill is what is free on the medium; a card is never smaller than FAT32 allows, and the files that are there need no room
    uint64_t f = 0;
    if (!fs->free_bytes(folder, &f)) {
        f = 1ull << 30;
    }
    uint64_t mb = f >> 20;
    if (mb < XFD_MIN_MB) {
        mb = XFD_MIN_MB;
    }
    if (mb > max) {
        mb = max;
    }
    return mb << 20;
}

bool api_parse(const char *s, uint64_t def, uint64_t *out)
{
    uint32_t w = 0, frac = 0, digits = 0;
    bool any = false;
    if (!s[0]) {
        *out = def;
        return true;
    }
    for (; *s >= '0' && *s <= '9'; s++, any = true) {
        w = w * 10 + (uint32_t)(*s - '0');
        if (w > 1000) {
            return false;
        }
    }
    if (*s == '.' || *s == ',') {
        for (s++; *s >= '0' && *s <= '9' && digits < 2; s++, digits++, any = true) {
            frac = frac * 10 + (uint32_t)(*s - '0');
        }
    }
    if (*s || !any) {
        return false;
    }
    if (digits == 1) {
        frac *= 10;
    }
    *out = ((uint64_t)w * 100 + frac) * (1ull << 30) / 100;
    return *out != 0;
}

CoreFile *api_mount(CoreFs *fs, CoreIo *io, int unit, const char *folder, uint64_t bytes, uint32_t, char *msg, int msglen)
{
    FatDir *d = new FatDir(fs, io);
    if (!d->build(unit, folder, bytes, msg, msglen)) {
        delete d;
        return 0;
    }
    return d;
}

bool api_dirty(CoreFile *f) { return static_cast<FatDir *>(f)->dirty(); }
bool api_idle(CoreFile *f) { return static_cast<FatDir *>(f)->idle_slice(); }
void api_unmount(CoreFile *f) { delete static_cast<FatDir *>(f); }
void api_info(CoreFile *f, FolderHdInfo *o)
{
    FatDir *d = static_cast<FatDir *>(f);
    o->host_writable = d->host_rw;
    o->cylinders = d->mbytes();
    o->nodes = d->count();
    o->report = d->report;
}

const FolderHdApi g_table = { sizeof(FolderHdApi), api_max, api_offer, api_parse, api_mount, api_dirty, api_idle, api_unmount, api_info };

}   // namespace

const FolderHdApi *x16_fatdir_table(void) { return &g_table; }
