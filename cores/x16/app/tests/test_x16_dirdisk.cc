// A folder as the disk in drive A (x16_dirdisk.cc, issue #8): the image is read with the application's own .d64 reader (d1541_fs.cc) and its BAM counted against the chains.
#include "check.h"
#include "fakes.h"
#include "x16_dirdisk.h"
#include "d1541_fs.h"
#include <random>
#include <set>
static std::vector<uint8_t> blob(uint32_t n, uint32_t seed) { std::vector<uint8_t> v(n); std::mt19937 r(seed); for (auto &x : v) x = (uint8_t)r(); return v; }
static int spt(int t) { return t < 18 ? 21 : t < 25 ? 19 : t < 31 ? 18 : 17; }

// Every chain of the directory and the directory itself against the BAM: a sector is used once and marked used, all others are free. Returns the free blocks.
static int bam_ok(CoreFile *f)
{
    DiskReader r(f, false);
    uint8_t b[256], s[256];
    std::set<int> used;
    CHECK(r.read_sector(18, 0, b));
    CHECK(b[0] == 18 && b[1] == 1 && b[2] == 0x41 && b[0xA5] == '2' && b[0xA6] == 'A');
    used.insert(18 * 32);
    int t = 18, k = 1, n = 0, fr = 0;
    std::vector<std::pair<int, int>> files;
    while (t) {
        CHECK(used.insert(t * 32 + k).second && t == 18 && ++n <= 18);
        CHECK(r.read_sector(t, k, s));
        for (int i = 0; i < 8; i++) if (s[32 * i + 2]) { files.push_back({ s[32 * i + 3], s[32 * i + 4] }); CHECK(s[32 * i + 2] & 0x80); }
        t = s[0]; k = s[1];
        if (n > 18) return -1;
    }
    for (auto &p : files) for (t = p.first, k = p.second; t; t = s[0], k = s[1]) { bool one = used.insert(t * 32 + k).second; CHECK(one); if (!one) return -1; CHECK(t != 18 && k < spt(t)); r.read_sector(t, k, s); }
    for (t = 1; t <= 35; t++) {
        int c = 0;
        for (k = 0; k < 24; k++) { bool free_ = b[4 * t + 1 + k / 8] >> (k % 8) & 1; c += free_; CHECK_EQ(free_, k < spt(t) && !used.count(t * 32 + k)); }
        CHECK_EQ(c, b[4 * t]);
        if (t != 18) fr += c;
    }
    return fr;
}

int main()
{
    FakeFs base;
    base.put("/usb0/g/Hello World.prg", blob(5000, 1));
    base.put("/usb0/g/data.seq", blob(254, 2));
    base.put("/usb0/g/readme", blob(255, 3));
    base.put("/usb0/g/empty.prg", {});
    base.put("/usb0/g/a very long program name one.prg", blob(10, 4));
    base.put("/usb0/g/a very long program name two.prg", blob(11, 5));
    std::vector<uint8_t> p00(0x1A, 0);
    std::vector<uint8_t> body = blob(300, 6);
    p00.insert(p00.end(), body.begin(), body.end());
    base.put("/usb0/g/wrapped.p00", p00);
    base.put("/usb0/g/.hidden.prg", blob(10, 7));
    base.put("/usb0/g/sub/inner.prg", blob(10, 8));
    CoreFs *fs = x16_dirdisk_fs(&base);
    CHECK(fs != &base && x16_dirdisk_fs(fs) == fs && x16_dirdisk_fs(&base) == fs);
    char p[FS_PATH_MAX];
    CHECK(x16_dirdisk_path("/usb0/g/", "", p, sizeof(p)));
    CHECK_STR(p, "/usb0/g/g [folder].d64");
    CHECK(x16_dirdisk_path("/usb0/g", "MY DISK", p, sizeof(p)));
    CHECK_STR(p, "/usb0/g/MY DISK [folder].d64");
    uint64_t sz = 0;
    bool dir = true;
    CHECK(fs->stat(p, &sz, &dir) && sz == 174848 && !dir);
    CHECK(!fs->stat("/usb0/none/x [folder].d64", &sz, &dir));
    CHECK(!base.has(p));
    CoreFile *f = fs->open(p, true);
    CHECK(f && !f->writable() && f->size() == 174848);
    static DiskEntry e[200];
    DiskReader r(f, false);
    CHECK_EQ(r.list(e, 200), 7);
    static uint8_t buf[200000];
    auto is = [&](const char *name, int type, const std::vector<uint8_t> &v) {
        for (int i = 0; i < 7; i++) if (e[i].pet_len == strlen(name) && !memcmp(e[i].pet, name, strlen(name))) {
            CHECK_EQ(e[i].type, type);
            int n = r.read_file(e[i].track, e[i].sector, buf, sizeof(buf));
            CHECK_EQ(n, (int)v.size());
            CHECK_EQ(e[i].blocks, v.size() ? (v.size() + 253) / 254 : 1);
            return n == (int)v.size() && !memcmp(buf, v.data(), v.size());
        }
        return false;
    };
    CHECK(is("HELLO WORLD", 2, blob(5000, 1)));
    CHECK(is("DATA", 1, blob(254, 2)));
    CHECK(is("README", 1, blob(255, 3)));
    CHECK(is("EMPTY", 2, {}));
    CHECK(is("WRAPPED", 2, body));
    CHECK(is("A VERY LONG PROG", 2, blob(10, 4)));
    CHECK(is("A VERY LONG PR01", 2, blob(11, 5)));
    CHECK_EQ(bam_ok(f), 664 - 20 - 1 - 2 - 1 - 1 - 1 - 2);
    uint8_t b[256];
    r.read_sector(18, 0, b);
    CHECK(!memcmp(b + 0x90, "MY DISK\xA0\xA0", 9));
    CHECK(x16_dirdisk_notice() == 0);
    fs->close(f);
    CHECK_EQ(base.open_files, 0);
    // more than a disk holds: what fits is there, the rest is told; and 144 names
    for (int i = 0; i < 20; i++) base.put("/usb0/big/f" + std::to_string(i) + ".prg", blob(20000, 50 + i));
    f = fs->open("/usb0/big/x [folder].d64", false);
    CHECK(f);
    DiskReader r2(f, false);
    CHECK_EQ(r2.list(e, 200), 8);                                 // 79 blocks each
    CHECK_EQ(bam_ok(f), 664 - 8 * 79);
    const char *n = x16_dirdisk_notice();
    CHECK(n && strstr(n, "12 do not fit"));
    CHECK(x16_dirdisk_notice() == 0);
    fs->close(f);
    for (int i = 0; i < 150; i++) base.put("/usb0/many/f" + std::to_string(i) + ".prg", blob(3, i));
    f = fs->open("/usb0/many/x [folder].d64", false);
    DiskReader r3(f, false);
    CHECK_EQ(r3.list(e, 200), 144);
    CHECK_EQ(bam_ok(f), 664 - 144);
    fs->close(f);
    // everything else goes through
    CHECK(fs->save("/usb0/n.txt", "hi", 2) && base.has("/usb0/n.txt"));
    f = fs->open("/usb0/n.txt", true);
    CHECK(f && f->writable());
    fs->close(f);
    CHECK_EQ(base.open_files, 0);
    DONE("x16_dirdisk");
}
