// A KERNAL bank the JiffyDOS patch accepts, made from the patch's own signatures (x16_jiffy.cc): the places it looks for with made-up addresses, and free bytes. No byte of a real ROM is here.
#ifndef JIFFY_ROM_H
#define JIFFY_ROM_H
#include <string.h>
#include <vector>
#include "x16_jiffy.h"
#include "x16_jiffy_code.h"
namespace jrom {
#include "x16_jiffy.cc"
static const uint16_t ADDR[JS_N] = { 0xD111, 0xD222, 0xD333, 0xD444, 0xD555, 0xD666, 0x0277, 0x0288, 0x0299, 0xD777 };   // datahi .. count, debpia
inline void place(std::vector<uint8_t> &r, uint32_t at, const short *sig, int n, std::vector<uint32_t> *hooks)
{
    static const int TO[AT_N] = { JS_DATAHI, JS_SERIAL_DELAY, JS_DATAHI, JS_CLKHI, JS_DEBPIA };
    for (int k = 0; k < n; k++) {
        uint8_t *q = &r[at + k];
        if (sig[k] >= 0) *q = (uint8_t)sig[k];
        else if (sig[k] <= -100) { int h = -100 - sig[k]; q[0] = 0x20; q[1] = (uint8_t)ADDR[TO[h]]; q[2] = (uint8_t)(ADDR[TO[h]] >> 8); (*hooks)[h] = at + k; k += 2; }
        else if (sig[k] <= -2) { q[0] = (uint8_t)ADDR[-2 - sig[k]]; q[1] = (uint8_t)(ADDR[-2 - sig[k]] >> 8); k++; }
        else *q = 0x77;
    }
}
// size: 262144; hooks: the offsets of the five calls that are redirected; the free bytes are at `room`
inline std::vector<uint8_t> make(uint32_t size, std::vector<uint32_t> *hooks, uint32_t room = 0x1F80, uint32_t len = 400)
{
    std::vector<uint8_t> r(size);
    for (uint32_t i = 0; i < size; i++) r[i] = (uint8_t)(0x40 | (i * 5 & 0x1F));
    hooks->assign(AT_N, 0);
    #define PLACE(at, s) place(r, at, s, (int)(sizeof(s) / sizeof(s[0])), hooks)
    PLACE(0x1A00, sig_list); PLACE(0x1A80, sig_bit); PLACE(0x1B00, sig_rx); PLACE(0x1B40, sig_eoi); PLACE(0x1B80, sig_end); PLACE(0x1BC0, sig_tk);
    memset(&r[room], 0xAA, len);
    return r;
}
}
#endif
