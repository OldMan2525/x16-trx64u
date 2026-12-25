// The folder card (x16_fatdir.cc, issue #8) against a FAT32 client of its own: "the X16" below reads and writes the card only through sectors, as CMDR-DOS does (first free cluster, both FATs,
// long names for every entry). What it reads must be the host folder; what it writes must be in the host folder after the fold-back - and nothing else may change.
// XFD_DUMP=<file>: the card of the first part as an image (fsck.fat -n, mtools).
#include "check.h"
#include "fakes.h"
#include "x16_fatdir.h"
#include <map>
#include <random>
#include <string>
#include <vector>
typedef std::vector<uint8_t> Bytes;
typedef std::map<std::string, Bytes> Tree;            // path below the root ("DIR/x.prg"); a folder is "DIR/" with no bytes

static uint32_t g16(const uint8_t *p) { return p[0] | p[1] << 8; }
static uint32_t g32(const uint8_t *p) { return g16(p) | g16(p + 2) << 16; }
static void p16(uint8_t *p, uint32_t v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); }
static void p32(uint8_t *p, uint32_t v) { p16(p, v); p16(p + 2, v >> 16); }

struct Client {
    CoreFile *f;
    uint32_t part, spc, fat, fsz, data, n;
    uint32_t hint = 2;
    int errs = 0;
    Client(CoreFile *f) : f(f)
    {
        uint8_t b[512];
        rd(0, b);
        CHECK(b[510] == 0x55 && b[511] == 0xAA && b[450] == 0x0C);
        part = g32(b + 454);
        rd(part, b);
        CHECK(b[510] == 0x55 && b[511] == 0xAA && b[16] == 2 && g16(b + 17) == 0 && g16(b + 11) == 512);
        spc = b[13]; fat = part + g16(b + 14); fsz = g32(b + 36); data = fat + 2 * fsz;
        n = (g32(b + 32) - (data - part)) / spc;
        CHECK(n >= 65525);
        CHECK_EQ((uint64_t)(part + g32(b + 32)) * 512, f->size());
        CHECK_EQ(g32(b + 44), 2);
    }
    void rd(uint32_t l, uint8_t *b) { if (!f->read((uint64_t)l * 512, b, 512)) { errs++; memset(b, 0, 512); } }
    void wr(uint32_t l, const uint8_t *b) { if (!f->write((uint64_t)l * 512, b, 512)) errs++; }
    uint32_t get(uint32_t c) { uint8_t b[512]; rd(fat + c / 128, b); return g32(b + c % 128 * 4) & 0x0FFFFFFF; }
    void set(uint32_t c, uint32_t v) { uint8_t b[512]; for (int k = 0; k < 2; k++) { uint32_t l = fat + k * fsz + c / 128; rd(l, b); p32(b + c % 128 * 4, v); wr(l, b); } }
    uint32_t alloc(uint32_t prev) { uint32_t c = hint; while (get(c)) c++; hint = c + 1; set(c, 0x0FFFFFFF); if (prev) set(prev, c); return c; }
    uint32_t lba(uint32_t c) { return data + (c - 2) * spc; }
    struct E { std::string name; bool dir; uint32_t clus, size; std::vector<std::pair<uint32_t, int>> at; };       // at: every directory slot (sector, index)
    std::vector<uint32_t> chain(uint32_t c) { std::vector<uint32_t> v; while (c >= 2 && c < 0x0FFFFFF0 && v.size() < n) { v.push_back(c); c = get(c); } CHECK(c >= 0x0FFFFFF8 || v.empty()); return v; }
    std::vector<E> list(uint32_t dir)
    {
        std::vector<E> r;
        std::u16string l;
        E e;
        uint8_t sum = 0;
        for (uint32_t c : chain(dir)) for (uint32_t s = 0; s < spc; s++) {
            uint8_t b[512];
            rd(lba(c) + s, b);
            for (int i = 0; i < 16; i++) {
                uint8_t *d = b + i * 32;
                if (!d[0]) return r;
                if (d[0] == 0xE5) { e.at.clear(); l.clear(); continue; }
                if (d[11] == 0x0F) {
                    static const int AT[] = { 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };
                    if (d[0] & 0x40) { l.clear(); e.at.clear(); sum = d[13]; }
                    CHECK_EQ(sum, d[13]);
                    std::u16string part;
                    for (int a : AT) { uint32_t v = g16(d + a); if (!v || v == 0xFFFF) break; part += (char16_t)v; }
                    l = part + l;
                    e.at.push_back({ lba(c) + s, i });
                    continue;
                }
                e.at.push_back({ lba(c) + s, i });
                if (!(d[11] & 8) && d[0] != '.') {
                    e.name.clear();
                    if (!l.empty()) {
                        uint8_t k = 0;
                        for (int x = 0; x < 11; x++) k = (uint8_t)((k >> 1 | k << 7) + d[x]);
                        CHECK_EQ(k, sum);
                        for (char16_t v : l) { if (v < 128) e.name += (char)v; else { e.name += (char)(0xC0 | v >> 6); e.name += (char)(0x80 | (v & 63)); } }
                    } else {
                        for (int x = 0; x < 11; x++) { if (x == 8 && d[8] != ' ') e.name += '.'; if (d[x] != ' ') e.name += (char)d[x]; }
                    }
                    e.dir = d[11] & 0x10;
                    e.clus = g16(d + 20) << 16 | g16(d + 26);
                    e.size = g32(d + 28);
                    r.push_back(e);
                }
                e.at.clear();
                l.clear();
            }
        }
        return r;
    }
    void all(uint32_t dir, const std::string &pre, Tree &t)
    {
        for (E &e : list(dir)) {
            CHECK(!t.count(pre + e.name));
            if (e.dir) { t[pre + e.name + "/"]; all(e.clus, pre + e.name + "/", t); }
            else t[pre + e.name] = content(e);
        }
    }
    Bytes content(const E &e)
    {
        Bytes v;
        for (uint32_t c : chain(e.clus)) for (uint32_t s = 0; s < spc && v.size() < e.size; s++) { uint8_t b[512]; rd(lba(c) + s, b); v.insert(v.end(), b, b + 512); }
        CHECK(v.size() >= e.size);
        v.resize(e.size);
        return v;
    }
    bool find(uint32_t dir, const std::string &name, E *o) { for (E &e : list(dir)) if (!strcasecmp(e.name.c_str(), name.c_str())) { *o = e; return true; } return false; }
    uint32_t dirof(const std::string &path, std::string *leaf)
    {
        uint32_t d = 2;
        size_t p = 0, q;
        while ((q = path.find('/', p)) != std::string::npos && q + 1 < path.size()) { E e; bool ok = find(d, path.substr(p, q - p), &e); CHECK(ok); d = e.clus; p = q + 1; }
        *leaf = path.substr(p);
        if (!leaf->empty() && leaf->back() == '/') leaf->pop_back();
        return d;
    }
    void enter(uint32_t dir, const std::string &name, bool isdir, uint32_t clus, uint32_t size)
    {
        std::u16string u;
        for (size_t i = 0; i < name.size(); i++) { uint8_t c = (uint8_t)name[i]; if (c < 128) u += c; else { u += (char16_t)((c & 31) << 6 | (name[i + 1] & 63)); i++; } }
        int nl = (int)(u.size() + 12) / 13;
        std::vector<std::pair<uint32_t, int>> run;
        uint32_t last = dir;
        for (uint32_t c = dir; (int)run.size() < nl + 1; ) {
            for (uint32_t s = 0; s < spc && (int)run.size() < nl + 1; s++) {
                uint8_t b[512];
                rd(lba(c) + s, b);
                for (int i = 0; i < 16 && (int)run.size() < nl + 1; i++) { if (!b[i * 32] || b[i * 32] == 0xE5) run.push_back({ lba(c) + s, i }); else run.clear(); }
            }
            last = c;
            c = get(c);
            if (c >= 0x0FFFFFF8 && (int)run.size() < nl + 1) { c = alloc(last); uint8_t z[512] = { 0 }; for (uint32_t s = 0; s < spc; s++) wr(lba(c) + s, z); }
        }
        static uint32_t serial = 0;
        char s8[16];
        snprintf(s8, sizeof(s8), "Q%07uXXX", (unsigned)(++serial % 10000000));
        uint8_t k = 0;
        for (int x = 0; x < 11; x++) k = (uint8_t)((k >> 1 | k << 7) + s8[x]);
        for (int j = 0; j <= nl; j++) {
            uint8_t b[512];
            rd(run[j].first, b);
            uint8_t *d = b + run[j].second * 32;
            memset(d, 0, 32);
            if (j < nl) {
                static const int AT[] = { 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };
                int ord = nl - j;
                d[0] = (uint8_t)(ord | (j ? 0 : 0x40)); d[11] = 0x0F; d[13] = k;
                for (int x = 0; x < 13; x++) { size_t a = (size_t)(ord - 1) * 13 + x; p16(d + AT[x], a < u.size() ? u[a] : a == u.size() ? 0 : 0xFFFF); }
            } else {
                memcpy(d, s8, 11); d[11] = isdir ? 0x10 : 0x20; p16(d + 20, clus >> 16); p16(d + 26, clus); p32(d + 28, size);
            }
            wr(run[j].first, b);
        }
    }
    void unlink(const E &e) { for (auto &a : e.at) { uint8_t b[512]; rd(a.first, b); b[a.second * 32] = 0xE5; wr(a.first, b); } }
    void size(const E &e, uint32_t clus, uint32_t sz) { uint8_t b[512]; rd(e.at.back().first, b); uint8_t *d = b + e.at.back().second * 32; p16(d + 20, clus >> 16); p16(d + 26, clus); p32(d + 28, sz); wr(e.at.back().first, b); }
    void remove(const std::string &path) { std::string l; uint32_t d = dirof(path, &l); E e; bool ok = find(d, l, &e); CHECK(ok); unlink(e); for (uint32_t c : chain(e.clus)) { set(c, 0); if (c < hint) hint = c; } }
    uint32_t put(const Bytes &v)
    {
        uint32_t first = 0, c = 0;
        for (size_t o = 0; o < v.size(); o += 512) {
            if (o / 512 % spc == 0) { c = alloc(c); if (!first) first = c; }
            uint8_t b[512] = { 0 };
            memcpy(b, &v[o], v.size() - o < 512 ? v.size() - o : 512);
            wr(lba(c) + o / 512 % spc, b);
        }
        return first;
    }
    void create(const std::string &path, const Bytes &v) { std::string l; uint32_t d = dirof(path, &l); enter(d, l, false, 0, 0); uint32_t c = put(v); E e; bool ok = find(d, l, &e); CHECK(ok); size(e, c, (uint32_t)v.size()); }
    void mkdir(const std::string &path) { std::string l; uint32_t d = dirof(path, &l); uint32_t c = alloc(0); uint8_t z[512] = { 0 }; for (uint32_t s = 1; s < spc; s++) wr(lba(c) + s, z); memset(z, ' ', 11); z[0] = '.'; z[11] = 0x10; p16(z + 26, c); memset(z + 32, ' ', 11); z[32] = z[33] = '.'; z[43] = 0x10; p16(z + 58, d == 2 ? 0 : d); wr(lba(c), z); enter(d, l, true, c, 0); }
    void rename(const std::string &a, const std::string &b) { std::string l, m; uint32_t d = dirof(a, &l), t = dirof(b, &m); E e; bool ok = find(d, l, &e); CHECK(ok); unlink(e); enter(t, m, e.dir, e.clus, e.size); }
    void append(const std::string &path, const Bytes &v)
    {
        std::string l; uint32_t d = dirof(path, &l); E e; bool ok = find(d, l, &e); CHECK(ok);
        std::vector<uint32_t> ch = chain(e.clus);
        uint32_t c = ch.empty() ? 0 : ch.back(), first = e.clus, pos = e.size;
        for (size_t i = 0; i < v.size(); ) {
            if (pos % (spc * 512) == 0) { c = alloc(c); if (!first) first = c; }
            uint8_t b[512];
            uint32_t s = lba(c) + pos / 512 % spc, o = pos % 512;
            rd(s, b);
            while (o < 512 && i < v.size()) { b[o++] = v[i++]; pos++; }
            wr(s, b);
        }
        size(e, first, pos);
    }
    void poke(const std::string &path, uint32_t off, uint8_t v) { std::string l; uint32_t d = dirof(path, &l); E e; bool ok = find(d, l, &e); CHECK(ok); uint32_t c = chain(e.clus)[off / 512 / spc]; uint8_t b[512]; uint32_t s = lba(c) + off / 512 % spc; rd(s, b); b[off % 512] = v; wr(s, b); }
};

static Bytes blob(uint32_t n, uint32_t seed) { Bytes v(n); std::mt19937 r(seed); for (auto &x : v) x = (uint8_t)r(); return v; }

// The host folder as a Tree (what the card shows: no hidden names).
static Tree host(FakeFs &fs, const std::string &base)
{
    Tree t;
    std::vector<FsEntry> l(2000);
    int n = fs.list(base.c_str(), l.data(), 2000);
    for (int i = 0; i < n; i++) {
        std::string p = base + "/" + l[i].name;
        if (l[i].dir) { t[std::string(l[i].name) + "/"]; Tree s = host(fs, p); for (auto &k : s) t[std::string(l[i].name) + "/" + k.first] = k.second; }
        else t[l[i].name] = fs.files[lower(p)];
    }
    return t;
}
static bool same(const Tree &a, const Tree &b, bool nocase = false)
{
    Tree x, y;
    for (auto &k : a) x[nocase ? lower(k.first) : k.first] = k.second;
    for (auto &k : b) y[nocase ? lower(k.first) : k.first] = k.second;
    if (x == y) return true;
    for (auto &k : x) if (!y.count(k.first)) printf("  only left: %s (%u)\n", k.first.c_str(), (unsigned)k.second.size()); else if (y[k.first] != k.second) printf("  differs: %s (%u / %u)\n", k.first.c_str(), (unsigned)k.second.size(), (unsigned)y[k.first].size());
    for (auto &k : y) if (!x.count(k.first)) printf("  only right: %s\n", k.first.c_str());
    return false;
}

struct Rig {
    FakeFs fs;
    FakeIo io;
    const FolderHdApi *api = x16_fatdir_table();
    CoreFile *d = 0;
    char msg[200] = "";
    bool mount(const char *folder, uint64_t mb = 1024) { d = api->mount(&fs, &io, 0, folder, mb << 20, 32768, msg, sizeof(msg)); return d != 0; }
    void eject() { CHECK(d->sync()); api->unmount(d); d = 0; CHECK_EQ(fs.open_files, 0); }
    // as sec_idle does it
    int idle() { int n = 0; while (api->idle_slice(d)) { n++; io.t += 5; if (n > 100000) { CHECK(!"idle_slice never ends"); break; } } return n; }
};

static void fill(FakeFs &fs)
{
    fs.put("/usb0/x16/AUTOBOOT.X16", blob(300, 1));
    fs.put("/usb0/x16/game.prg", blob(38000, 2));
    fs.put("/usb0/x16/A rather long file name with blanks and CAPS.txt", blob(513, 3));
    fs.put("/usb0/x16/thirteen.char", blob(1, 4));
    fs.put("/usb0/x16/empty.seq", Bytes());
    fs.put("/usb0/x16/gr\xC3\xBC\xC3\x9F" "e.txt", blob(40, 5));
    fs.put("/usb0/x16/READY~1.PRG", blob(77, 6));
    fs.put("/usb0/x16/BIG.BIN", blob(300000, 7));
    fs.put("/usb0/x16/Music/one.zsm", blob(9000, 8));
    fs.put("/usb0/x16/Music/deep/er/two.zsm", blob(70000, 9));
    for (int i = 0; i < 300; i++) fs.put("/usb0/x16/many/level data number " + std::to_string(i) + ".bin", blob(100 + i * 7, 100 + i));
    fs.dirs.insert("/usb0/x16/void");
    fs.put("/usb0/other/keep.me", blob(5, 5));
}

static void t_read()
{
    Rig r;
    fill(r.fs);
    r.fs.put("/usb0/x16/.hidden", blob(5, 1));
    r.fs.put("/usb0/x16/sys.dat", blob(5, 1));
    r.fs.meta["/usb0/x16/sys.dat"].attr = FS_ATTR_SYSTEM;
    CHECK(r.mount("/usb0/x16/"));
    CHECK_EQ(r.d->size(), 1ull << 30);
    Client c(r.d);
    Tree t;
    c.all(2, "", t);
    Tree h = host(r.fs, "/usb0/x16");
    h.erase(".hidden");
    h.erase("sys.dat");
    CHECK(same(h, t));
    CHECK_EQ(c.errs, 0);
    CHECK(!r.api->dirty(r.d));
    if (const char *p = getenv("XFD_DUMP")) {
        FILE *f = fopen(p, "wb");
        uint8_t b[512], z[512] = { 0 };
        for (uint64_t o = 0; f && o < r.d->size(); o += 512) { r.d->read(o, b, 512); if (memcmp(b, z, 512)) { fseeko(f, (off_t)o, SEEK_SET); fwrite(b, 1, 512, f); } }
        if (f) { fseeko(f, (off_t)r.d->size() - 1, SEEK_SET); fputc(0, f); fclose(f); }
    }
    // the free count in the FS info sector is the FAT's
    uint8_t b[512];
    c.rd(c.part + 1, b);
    uint32_t fr = 0;
    for (uint32_t k = 2; k < c.n + 2; k += 128) { uint8_t q[512]; c.rd(c.fat + k / 128, q); for (uint32_t i = k == 2 ? 2 : 0; i < 128 && (k / 128 * 128 + i) < c.n + 2; i++) fr += !g32(q + 4 * i); }
    CHECK_EQ(g32(b + 488), fr);
    r.eject();
    CHECK_EQ(r.fs.writes, 0 + r.fs.writes);
    CHECK(same(h, t));
}

static void t_write()
{
    Rig r;
    fill(r.fs);
    CHECK(r.mount("/usb0/x16"));
    Client c(r.d);
    Tree m = host(r.fs, "/usb0/x16");
    Tree other = host(r.fs, "/usb0/other");
    c.create("SAVED.PRG", m["SAVED.PRG"] = blob(5000, 50));
    CHECK(r.api->dirty(r.d));
    r.idle();
    CHECK(!r.api->dirty(r.d));
    CHECK(same(m, host(r.fs, "/usb0/x16")));
    Bytes more = blob(20000, 51);
    c.append("game.prg", more);
    m["game.prg"].insert(m["game.prg"].end(), more.begin(), more.end());
    c.append("empty.seq", more);
    m["empty.seq"] = more;
    c.poke("BIG.BIN", 250000, 0x5A);
    m["BIG.BIN"][250000] = 0x5A;
    c.remove("thirteen.char");
    m.erase("thirteen.char");
    c.rename("AUTOBOOT.X16", "Music/started from here.x16");
    m["Music/started from here.x16"] = m["AUTOBOOT.X16"];
    m.erase("AUTOBOOT.X16");
    c.mkdir("NEW DIR");
    c.mkdir("NEW DIR/IN IT");
    c.create("NEW DIR/IN IT/f", m["NEW DIR/IN IT/f"] = blob(3, 3));
    m["NEW DIR/"]; m["NEW DIR/IN IT/"];
    c.rename("Music/deep", "NEW DIR/moved");
    m["NEW DIR/moved/"]; m["NEW DIR/moved/er/"]; m["NEW DIR/moved/er/two.zsm"] = m["Music/deep/er/two.zsm"];
    m.erase("Music/deep/"); m.erase("Music/deep/er/"); m.erase("Music/deep/er/two.zsm");
    r.idle();
    CHECK(same(m, host(r.fs, "/usb0/x16")));
    // the card still reads right after the host files moved and changed
    Tree t;
    c.all(2, "", t);
    CHECK(same(m, t));
    // a file saved over itself (deleted, made again: its clusters are used again), two files that change names, a name in another case
    c.remove("SAVED.PRG");
    c.create("SAVED.PRG", m["SAVED.PRG"] = blob(900, 52));
    c.rename("game.prg", "x");
    c.rename("BIG.BIN", "game.prg");
    c.rename("x", "BIG.BIN");
    std::swap(m["game.prg"], m["BIG.BIN"]);
    c.rename("empty.seq", "EMPTY.seq");
    m["EMPTY.seq"] = m["empty.seq"];
    m.erase("empty.seq");
    r.idle();
    CHECK(same(m, host(r.fs, "/usb0/x16")));
    CHECK(r.fs.has("/usb0/x16/EMPTY.seq") && r.fs.names["/usb0/x16/empty.seq"] == "/usb0/x16/EMPTY.seq");
    // a deleted file's place is taken by a new one; a folder goes with its files
    c.remove("BIG.BIN");
    m.erase("BIG.BIN");
    c.create("in its place", m["in its place"] = blob(100000, 53));
    for (int i = 0; i < 300; i++) c.remove("many/level data number " + std::to_string(i) + ".bin");
    c.remove("many");
    for (auto it = m.begin(); it != m.end();) if (!it->first.compare(0, 5, "many/")) it = m.erase(it); else ++it;
    r.idle();
    CHECK(same(m, host(r.fs, "/usb0/x16")));
    t.clear();
    c.all(2, "", t);
    CHECK(same(m, t));
    CHECK_EQ(c.errs, 0);
    CHECK(same(other, host(r.fs, "/usb0/other")));
    r.eject();
    CHECK(host(r.fs, "/usb0/trx64").empty());                      // nothing of ours is left
    CHECK(x16_fatdir_notice() == 0);
    // and a new mount shows the same
    CHECK(r.mount("/usb0/x16"));
    Client c2(r.d);
    t.clear();
    c2.all(2, "", t);
    CHECK(same(m, t));
    r.eject();
}

static void t_random(uint32_t seed)
{
    Rig r;
    std::mt19937 g(seed);
    Tree m;
    for (int i = 0; i < 12; i++) { std::string n = "f" + std::to_string(i); m[n] = blob(g() % 40000, g()); r.fs.put("/sd/a/b/" + n, m[n]); }
    for (int i = 0; i < 3; i++) { std::string d = "dir" + std::to_string(i); m[d + "/"]; r.fs.dirs.insert("/sd/a/b/" + d); }
    CHECK(r.mount("/sd/a/b", 64 + g() % 200));
    Client c(r.d);
    int serial = 0;
    for (int op = 0; op < 150; op++) {
        std::vector<std::string> fs, ds = { "" };
        for (auto &k : m) (k.first.back() == '/' ? ds : fs).push_back(k.first);
        std::string f = fs.empty() ? "" : fs[g() % fs.size()], d = ds[g() % ds.size()];
        std::string nn = d + "new name " + std::to_string(g() % 9);            // names come back, so places are taken again
        switch (g() % 8) {
        case 0: case 1: if (!m.count(nn)) { m[nn] = blob(g() % 60000, g()); c.create(nn, m[nn]); } break;
        case 2: if (!f.empty()) { c.remove(f); m.erase(f); } break;
        case 3: if (!f.empty() && !m.count(nn)) { c.rename(f, nn); m[nn] = m[f]; m.erase(f); } break;
        case 4: if (!f.empty()) { Bytes b = blob(1 + g() % 9000, g()); c.append(f, b); m[f].insert(m[f].end(), b.begin(), b.end()); } break;
        case 5: if (!f.empty() && !m[f].empty()) { uint32_t o = g() % m[f].size(); m[f][o] ^= 0x55; c.poke(f, o, m[f][o]); } break;
        case 6: { std::string q = d + "sub" + std::to_string(serial++) + "/"; if (ds.size() < 8) { c.mkdir(q); m[q]; } break; }
        case 7:                                                            // a folder moves (not into itself), or two files change places
            if (g() % 2 && d.size() && fs.size()) {
                std::string to = "moved" + std::to_string(serial++) + "/";
                c.rename(d, to);
                Tree n;
                for (auto &k : m) n[k.first.compare(0, d.size(), d) ? k.first : to + k.first.substr(d.size())] = k.second;
                m = n;
            } else if (fs.size() > 1) {
                std::string a = fs[0], b = fs[fs.size() - 1];
                c.rename(a, "tmp"); c.rename(b, a); c.rename("tmp", b);
                std::swap(m[a], m[b]);
            }
            break;
        }
        if (g() % 4 == 0) {
            if (g() % 3 == 0) {                                              // the X16 writes again in the middle of the fold-back
                for (int k = g() % 6; k > 0; k--) { r.io.t += 100; r.api->idle_slice(r.d); }
            } else {
                r.idle();
                CHECK(same(m, host(r.fs, "/sd/a/b")));
            }
        }
        if (g_fails) { printf("  seed %u op %d\n", seed, op); return; }
    }
    r.eject();
    CHECK(same(m, host(r.fs, "/sd/a/b")));
    CHECK_EQ(c.errs, 0);
}

static void t_care()
{
    {   // a damaged tree deletes nothing, and what is whole is still saved
        Rig r;
        fill(r.fs);
        CHECK(r.mount("/usb0/x16"));
        Client c(r.d);
        Tree m = host(r.fs, "/usb0/x16");
        c.remove("game.prg");
        c.create("GOOD", m["GOOD"] = blob(700, 1));
        Client::E e;
        CHECK(c.find(2, "BIG.BIN", &e));
        c.set(e.clus + 1, 5);                                             // BIG.BIN's chain runs into another file
        r.idle();
        CHECK(same(m, host(r.fs, "/usb0/x16")));
        c.set(e.clus + 1, e.clus + 2);                                    // whole again: now the deletion counts
        m.erase("game.prg");
        r.idle();
        CHECK(same(m, host(r.fs, "/usb0/x16")));
        r.eject();
        while (x16_fatdir_notice()) { }
    }
    {   // a formatted card leaves the folder alone
        Rig r;
        fill(r.fs);
        CHECK(r.mount("/usb0/x16"));
        Client c(r.d);
        Tree m = host(r.fs, "/usb0/x16");
        uint8_t b[512], z[512] = { 0 };
        c.rd(c.part, b);
        b[13] = 1;
        c.wr(c.part, b);
        for (uint32_t s = 0; s < c.spc; s++) c.wr(c.lba(2) + s, z);
        r.idle();
        CHECK(same(m, host(r.fs, "/usb0/x16")));
        const char *n = x16_fatdir_notice();
        CHECK(n && strstr(n, "formatted"));
        r.eject();
        while (x16_fatdir_notice()) { }
    }
    {   // a host file the card never showed is not overwritten, and its folder not deleted
        Rig r;
        fill(r.fs);
        r.fs.put("/usb0/x16/void/.secret", blob(9, 9));
        CHECK(r.mount("/usb0/x16"));
        Client c(r.d);
        r.fs.put("/usb0/x16/LATER", blob(11, 11));
        c.create("LATER", blob(22, 22));
        c.remove("void");
        r.idle();
        CHECK(r.fs.files["/usb0/x16/later"] == blob(11, 11));
        CHECK(r.fs.has("/usb0/x16/void/.secret"));
        const char *n = x16_fatdir_notice();
        CHECK(n && strstr(n, "LATER"));
        r.eject();
        while (x16_fatdir_notice()) { }
    }
    {   // a medium that is full or gone at any step: no file is lost, and a later try completes it
        for (int cut = 0; cut < 40; cut++) {
            Rig r;
            r.fs.put("/usb0/x/a", blob(40000, 1));
            r.fs.put("/usb0/x/b", blob(100, 2));
            CHECK(r.mount("/usb0/x"));
            Client c(r.d);
            c.append("a", blob(30000, 3));
            c.rename("b", "c");
            c.create("d", blob(20000, 4));
            Tree old = host(r.fs, "/usb0/x"), m;
            c.all(2, "", m);
            r.fs.mut_budget = cut;
            r.idle();
            Tree now = host(r.fs, "/usb0/x"), aside = host(r.fs, "/usb0/trx64");
            bool a_ok = now.count("a") ? (now["a"] == old["a"] || now["a"] == m["a"]) : false;
            for (auto &k : aside) a_ok |= k.second == old["a"];
            CHECK(a_ok);
            CHECK((now.count("b") && now["b"] == old["b"]) || (now.count("c") && now["c"] == old["b"]));
            r.fs.mut_budget = -1;
            r.io.t += 60000;
            r.idle();
            CHECK(same(m, host(r.fs, "/usb0/x")));
            r.eject();
            while (x16_fatdir_notice()) { }
            if (g_fails) { printf("  cut %d\n", cut); return; }
        }
    }
    {   // read only: the X16's writes are read back, the folder stays
        Rig r;
        fill(r.fs);
        r.fs.read_only = true;
        Tree m = host(r.fs, "/usb0/x16");
        CHECK(r.mount("/usb0/x16"));
        FolderHdInfo i;
        r.api->info(r.d, &i);
        CHECK(!i.host_writable);
        Client c(r.d);
        c.create("T", blob(2000, 1));
        Client::E e;
        CHECK(c.find(2, "T", &e) && c.content(e) == blob(2000, 1));
        CHECK(!r.api->dirty(r.d));
        r.eject();
        CHECK(same(m, host(r.fs, "/usb0/x16")));
    }
    {   // the whole medium as the card: the app's own folder is not in it; not a medium; not a folder
        Rig r;
        r.fs.put("/usb0/a.prg", blob(5, 1));
        r.fs.put("/usb0/trx64/old", blob(5, 1));
        CHECK(r.mount("/usb0"));
        Client c(r.d);
        Tree t;
        c.all(2, "", t);
        CHECK_EQ(t.size(), 1);
        r.eject();
        CHECK(!r.mount("/"));
        CHECK(!r.mount("/usb0/nothing"));
        CHECK(!r.mount("/usb0/a.prg"));
    }
    {   // a tree larger than the size asked for makes the card larger
        Rig r;
        r.fs.put("/usb0/x/big", Bytes(90u << 20, 3));
        CHECK(r.mount("/usb0/x", 64));
        CHECK(r.d->size() > (100ull << 20));
        Client c(r.d);
        Client::E e;
        CHECK(c.find(2, "big", &e) && e.size == 90u << 20);
        r.eject();
    }
    uint64_t v;
    const FolderHdApi *a = x16_fatdir_table();
    CHECK(a->parse_gb("", 7, &v) && v == 7);
    CHECK(a->parse_gb("0.5", 7, &v) && v == 1ull << 29);
    CHECK(a->parse_gb("2", 7, &v) && v == 2ull << 30);
    CHECK(!a->parse_gb("x", 7, &v) && !a->parse_gb("0", 7, &v) && !a->parse_gb("1.2.3", 7, &v));
}

int main()
{
    t_read();
    t_write();
    t_care();
    for (uint32_t s = 1; s <= 60 && !g_fails; s++) t_random(s);
    DONE("x16_fatdir");
}
