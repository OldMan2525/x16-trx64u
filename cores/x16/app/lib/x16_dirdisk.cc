#include "x16_dirdisk.h"

#define TRACKS 35
#define BLOCKS 683
#define IMAGE_BYTES (BLOCKS * 256)
#define NAMES_MAX 144
#define LIST_MAX 512

static char g_notice[200];
static bool g_told = true;

static int sectors_of(int t) { return t < 18 ? 21 : t < 25 ? 19 : t < 31 ? 18 : 17; }
static uint32_t offset_of(int t, int s)
{
    uint32_t b = 0;
    for (int k = 1; k < t; k++) {
        b += (uint32_t)sectors_of(k);
    }
    return (b + (uint32_t)s) * 256;
}

// The directory's sectors in the DOS' own order: 1, 4, 7 .. 16, 2, 5 .. 17, 3 .. 18.
static int dir_sector(int d) { return 1 + d * 3 % 18 + d / 6; }

// A host name's character on a CBM disk: letters unshifted, the characters that mean something to the DOS replaced.
static uint8_t pet(char c)
{
    if (c >= 'a' && c <= 'z') {
        return (uint8_t)(c - 32);
    }
    if (c == '_') {
        return 0xA4;
    }
    return c < 32 || c > 0x5D || strchr("\"*?,:=@$", c) ? '-' : (uint8_t)c;
}

class DirDisk : public CoreFile {
public:
    DirDisk() : img(0) { }
    ~DirDisk() { free(img); }
    bool build(CoreFs *fs, const char *folder, const char *name);
    uint64_t size() { return IMAGE_BYTES; }
    bool writable() { return false; }
    bool read(uint64_t off, void *buf, uint32_t len)
    {
        if (off > IMAGE_BYTES || len > IMAGE_BYTES - off) {
            return false;
        }
        memcpy(buf, img + off, len);
        return true;
    }
    bool write(uint64_t, const void *, uint32_t) { return false; }
    bool sync() { return true; }
private:
    uint8_t *img;
    uint32_t used[TRACKS + 1];                    // a bit per sector
    int nfree;
    bool grab(int *t, int *s);
};

// The next free sector after *t / *s as the 1541's DOS takes them: ten on in the track, then the next track away from the directory. *t 0: the first of a file.
bool DirDisk::grab(int *t, int *s)
{
    if (!nfree) {
        return false;
    }
    int tr = *t, from = tr ? *s + 10 : 0;
    if (!tr) {
        tr = 17;
    }
    for (int n = 0; n < 2 * TRACKS; n++) {
        int ns = sectors_of(tr);
        if (tr != 18 && used[tr] != (1u << ns) - 1) {
            int k = from % ns;
            while (used[tr] >> k & 1) {
                k = (k + 1) % ns;
            }
            used[tr] |= 1u << k;
            nfree--;
            *t = tr;
            *s = k;
            return true;
        }
        from = 0;
        tr = tr < 18 ? (tr == 1 ? 19 : tr - 1) : (tr == TRACKS ? 17 : tr + 1);      // 17 .. 1, then 19 .. 35, then around
    }
    return false;
}

static int by_name(const void *a, const void *b) { return strcasecmp(((const FsEntry *)a)->name, ((const FsEntry *)b)->name); }

bool DirDisk::build(CoreFs *fs, const char *folder, const char *name)
{
    img = (uint8_t *)calloc(1, IMAGE_BYTES);
    FsEntry *l = (FsEntry *)malloc(LIST_MAX * sizeof(FsEntry));
    uint8_t *data = (uint8_t *)malloc(664 * 254 + 0x1A + 1);
    int n = img && l && data ? fs->list(folder, l, LIST_MAX) : -1;
    if (n < 0) {
        free(l);
        free(data);
        return false;
    }
    qsort(l, (size_t)n, sizeof(FsEntry), by_name);
    memset(used, 0, sizeof(used));
    nfree = 664;
    int nent = 0, left_out = n == LIST_MAX ? 1 : 0;
    for (int i = 0; i < n; i++) {
        const FsEntry &e = l[i];
        const char *dot = strrchr(e.name, '.');
        if (e.dir || e.name[0] == '.' || (e.attr & (FS_ATTR_HIDDEN | FS_ATTR_SYSTEM))) {
            continue;
        }
        // the type goes from the name into the directory; a file that names none is a sequential file under its whole name
        int type = 1;
        size_t nl = strlen(e.name);
        uint32_t skip = 0;
        if (dot && (!strcasecmp(dot, ".prg") || !strcasecmp(dot, ".p00"))) {
            type = 2;
            skip = !strcasecmp(dot, ".p00") ? 0x1A : 0;
        } else if (dot && !strcasecmp(dot, ".usr")) {
            type = 3;
        } else if (dot && strcasecmp(dot, ".seq")) {
            dot = 0;
        }
        if (dot) {
            nl = (size_t)(dot - e.name);
        }
        char full[FS_PATH_MAX];
        uint32_t need = e.size > skip ? (uint32_t)((fs_size32(e.size) - skip + 253) / 254) : 1;
        if (nent == NAMES_MAX || need > (uint32_t)nfree || strlen(folder) + strlen(e.name) + 2 > sizeof(full)) {
            left_out++;
            continue;
        }
        snprintf(full, sizeof(full), "%s/%s", folder, e.name);
        int len = fs->load(full, data, 664 * 254 + 0x1A);
        if (len < (int)skip) {
            left_out++;
            continue;
        }
        const uint8_t *p = data + skip;
        len -= (int)skip;
        uint8_t nm[16];
        memset(nm, 0xA0, 16);
        for (size_t k = 0; k < nl && k < 16; k++) {
            nm[k] = pet(e.name[k]);
        }
        for (int tail = 1; tail < 100; tail++) {                      // two names that are the same in sixteen characters: a number at the end
            bool twice = false;
            for (int k = 0; k < nent && !twice; k++) {
                twice = !memcmp(img + offset_of(18, dir_sector(k / 8)) + 32 * (k % 8) + 5, nm, 16);
            }
            if (!twice) {
                break;
            }
            int at = 14;
            while (at > 0 && nm[at - 1] == 0xA0) {
                at--;
            }
            nm[at] = (uint8_t)('0' + tail / 10);
            nm[at + 1] = (uint8_t)('0' + tail % 10);
        }
        int t = 0, s = 0, t0 = 0, s0 = 0, blocks = 0;
        uint8_t *prev = 0;
        for (int o = 0; o < len || !blocks; o += 254) {
            grab(&t, &s);
            uint8_t *b = img + offset_of(t, s);
            if (prev) {
                prev[0] = (uint8_t)t;
                prev[1] = (uint8_t)s;
            } else {
                t0 = t;
                s0 = s;
            }
            int k = len - o < 254 ? len - o : 254;
            b[0] = 0;
            b[1] = (uint8_t)(k + 1);
            memcpy(b + 2, p + o, (size_t)k);
            prev = b;
            blocks++;
        }
        uint8_t *q = img + offset_of(18, dir_sector(nent / 8)) + 32 * (nent % 8);
        q[2] = (uint8_t)(0x80 | type);
        q[3] = (uint8_t)t0;
        q[4] = (uint8_t)s0;
        memcpy(q + 5, nm, 16);
        q[30] = (uint8_t)blocks;
        q[31] = (uint8_t)(blocks >> 8);
        nent++;
    }
    free(l);
    free(data);
    int nd = nent ? (nent + 7) / 8 : 1;
    for (int d = 0; d < nd; d++) {
        int s = dir_sector(d);
        uint8_t *q = img + offset_of(18, s);
        q[0] = d + 1 < nd ? 18 : 0;
        q[1] = d + 1 < nd ? (uint8_t)dir_sector(d + 1) : 0xFF;
        used[18] |= 1u << s;
    }
    used[18] |= 1;
    uint8_t *b = img + offset_of(18, 0);
    b[0] = 18;
    b[1] = 1;
    b[2] = 0x41;
    for (int t = 1; t <= TRACKS; t++) {
        int ns = sectors_of(t), f = 0;
        uint32_t m = ~used[t] & ((1u << ns) - 1);
        for (int s = 0; s < ns; s++) {
            f += (int)(m >> s & 1);
        }
        b[4 * t] = (uint8_t)f;
        b[4 * t + 1] = (uint8_t)m;
        b[4 * t + 2] = (uint8_t)(m >> 8);
        b[4 * t + 3] = (uint8_t)(m >> 16);
    }
    memset(b + 0x90, 0xA0, 27);
    for (int k = 0; k < 16 && name[k]; k++) {
        b[0x90 + k] = pet(name[k]);
    }
    memcpy(b + 0xA2, "16", 2);
    memcpy(b + 0xA5, "2A", 2);
    printf("[x16disk] %s: %d files, %d blocks free, %d left out\n", folder, nent, nfree, left_out);
    if (left_out) {
        snprintf(g_notice, sizeof(g_notice), "The disk holds %d files of the folder; %d do not fit on a 1541 disk (664 blocks, 144 names). Use the SD card for all of them.", nent, left_out);
        g_told = false;
    }
    return true;
}

class DirDiskFs : public CoreFs {
public:
    explicit DirDiskFs(CoreFs *i) : in(i) { memset(live, 0, sizeof(live)); }
    int list(const char *d, FsEntry *o, int m) { return in->list(d, o, m); }
    bool loading() const { return in->loading(); }
    const char *why() const { return in->why(); }
    bool file_loading(bool take) { return in->file_loading(take); }
    const char *open_note() const { return in->open_note(); }
    int list_short(const char *d, FsEntryShort *o, int m) { return in->list_short(d, o, m); }
    int load(const char *p, void *b, uint32_t m) { return in->load(p, b, m); }
    bool save(const char *p, const void *b, uint32_t n) { return in->save(p, b, n); }
    bool remove(const char *p) { return in->remove(p); }
    bool free_bytes(const char *p, uint64_t *o) { return in->free_bytes(p, o); }
    bool medium_info(const char *n, MediumInfo *o) { return in->medium_info(n, o); }
    bool writable(const char *p) { return in->writable(p); }
    bool mkdir(const char *p) { return in->mkdir(p); }
    bool rename(const char *a, const char *b) { return in->rename(a, b); }
    bool stat(const char *p, uint64_t *size, bool *dir)
    {
        char folder[FS_PATH_MAX], name[40];
        if (!split(p, folder, name)) {
            return in->stat(p, size, dir);
        }
        bool d = false;
        uint64_t s;
        if (!in->stat(folder, &s, &d) || !d) {
            return false;
        }
        if (size) {
            *size = IMAGE_BYTES;
        }
        if (dir) {
            *dir = false;
        }
        return true;
    }
    CoreFile *open(const char *p, bool rw)
    {
        char folder[FS_PATH_MAX], name[40];
        if (!split(p, folder, name)) {
            return in->open(p, rw);
        }
        for (int i = 0; i < 4; i++) {
            if (!live[i]) {
                DirDisk *d = new DirDisk();
                if (!d->build(in, folder, name)) {
                    delete d;
                    return 0;
                }
                return live[i] = d;
            }
        }
        return 0;
    }
    void close(CoreFile *f)
    {
        for (int i = 0; i < 4; i++) {
            if (f && live[i] == f) {
                delete live[i];
                live[i] = 0;
                return;
            }
        }
        in->close(f);
    }
private:
    CoreFs *in;
    DirDisk *live[4];
    // "<folder>/<name> [folder].d64" taken apart
    static bool split(const char *p, char *folder, char *name)
    {
        size_t l = strlen(p), k = sizeof(X16_DIRDISK_SUFFIX) - 1;
        const char *sl = strrchr(p, '/');
        if (l <= k || l >= FS_PATH_MAX || strcasecmp(p + l - k, X16_DIRDISK_SUFFIX) || !sl || sl == p || (size_t)(sl - p) >= l - k) {
            return false;
        }
        memcpy(folder, p, (size_t)(sl - p));
        folder[sl - p] = 0;
        size_t n = l - k - (size_t)(sl + 1 - p);
        if (n > 39) {
            n = 39;
        }
        memcpy(name, sl + 1, n);
        name[n] = 0;
        return true;
    }
};

CoreFs *x16_dirdisk_fs(CoreFs *inner)
{
    static DirDiskFs *fs;
    static CoreFs *of;
    if (inner == fs && fs) {
        return fs;
    }
    if (!fs || of != inner) {                                         // (a bench has one file system after the other)
        fs = new DirDiskFs(inner);
        of = inner;
    }
    return fs;
}

bool x16_dirdisk_path(const char *folder, const char *name, char *out, int n)
{
    size_t l = strlen(folder);
    while (l > 1 && folder[l - 1] == '/') {
        l--;
    }
    if (!name[0]) {                                                   // the folder's own name
        size_t b = l;
        while (b > 0 && folder[b - 1] != '/') {
            b--;
        }
        size_t k = l - b < 16 ? l - b : 16;
        if (l + 1 + k + sizeof(X16_DIRDISK_SUFFIX) > (size_t)n) {
            return false;
        }
        memcpy(out, folder, l);
        out[l] = '/';
        memcpy(out + l + 1, folder + b, k);
        strcpy(out + l + 1 + k, X16_DIRDISK_SUFFIX);
        return true;
    }
    if (l + 1 + strlen(name) + sizeof(X16_DIRDISK_SUFFIX) > (size_t)n) {
        return false;
    }
    memcpy(out, folder, l);
    out[l] = '/';
    strcpy(out + l + 1, name);
    strcat(out, X16_DIRDISK_SUFFIX);
    return true;
}

const char *x16_dirdisk_notice(void)
{
    if (g_told) {
        return 0;
    }
    g_told = true;
    return g_notice;
}
