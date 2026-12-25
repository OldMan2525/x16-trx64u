#include "x16_jiffy.h"
#include "x16_jiffy_code.h"
#include <string.h>

#define BANK 16384u
// Signatures of kernal/cbm/serial.s as assembled. -1: any byte; a..: any byte, and the pair is an address that is kept under that letter ('a' = first of the pair).
#define X (-1)
#define W(k) (-2 - (k)), X                    // a word that is symbol k of JS_... (little endian)
#define P(k) (-100 - (k)), X, X               // "jsr <symbol k>": the place that is redirected, number k below; the target is not kept
enum { AT_NEW, AT_BIT, AT_TX, AT_RX, AT_TK, AT_N };

// list2 .. isour: pla / sta bsour / sei / jsr datahi / cmp #$3f / bne / jsr clkhi / lda d1prb / ora #8 / sta d1prb / sei / jsr clklo / jsr datahi / jsr w1ms / sei / jsr datahi / jsr debpia /
// bcs nodev / jsr clkhi / bit r2d2 / bpl
static const short sig_list[] = { 0x68, 0x8D, W(JS_BSOUR), 0x78, P(AT_NEW), 0xC9, 0x3F, 0xD0, 0x03, 0x20, W(JS_CLKHI), 0xAD, 0x00, 0x9F, 0x09, 0x08, 0x8D, 0x00, 0x9F, 0x78, 0x20, X, X,
    0x20, W(JS_DATAHI), 0x20, X, X, 0x78, P(AT_TX), 0x20, W(JS_DEBPIA), 0xB0, X, 0x20, X, X, 0x2C, W(JS_R2D2), 0x10, X };
// isr01: lda #8 / sta count / lda #1 / jsr serial_delay / lda d1prb / cmp d1prb / bne isr01 / asl / bcc frmerr / ror bsour
static const short sig_bit[] = { 0xA9, 0x08, 0x8D, W(JS_COUNT), 0xA9, 0x01, P(AT_BIT), 0xAD, 0x00, 0x9F, 0xCD, 0x00, 0x9F, 0xD0, 0xF3, 0x0A, 0x90, X, 0x6E, X, X };
// the end of tkatn: jsr clkhi / jsr debpia / bmi tkatn1 / cli / rts
static const short sig_tk[] = { 0x20, W(JS_CLKHI), P(AT_TK), 0x30, 0xFB, 0x58, 0x60 };
// serial_acptr: sei / lda #0 / sta count / sta status / jsr clkhi / jsr debpia / bpl / lda #mhz / sta d1t2h / jsr datahi / lda d1ifr / and #$20
static const short sig_rx[] = { 0x78, 0xA9, 0x00, 0x8D, X, X, 0x8D, X, X, P(AT_RX), 0x20, X, X, 0x10, 0xFB, 0xA9, X, 0x8D, 0x09, 0x9F, 0x20, X, X, 0xAD, 0x0D, 0x9F, 0x29, 0x20 };
// acp00b: lda count / beq / lda #2 / jmp csberr / jsr datalo / jsr clkhi / lda #1 / jsr serial_delay / lda #$40 / jsr udst / inc count
static const short sig_eoi[] = { 0xAD, X, X, 0xF0, 0x05, 0xA9, 0x02, 0x4C, W(JS_CSBERR), 0x20, X, X, 0x20, X, X, 0xA9, 0x01, 0x20, W(JS_SERIAL_DELAY), 0xA9, 0x40, 0x20, W(JS_UDST), 0xEE, X, X };
// the end of acptr: jsr datalo / bit status / bvc / jsr dladlh / lda bsour1 / cli / clc / rts
static const short sig_end[] = { 0x20, X, X, 0x2C, X, X, 0x50, 0x03, 0x20, W(JS_DLADLH), 0xAD, X, X, 0x58, 0x18, 0x60 };

static bool match(const uint8_t *rom, const short *sig, int n, uint16_t *sym, uint16_t *hook)
{
    int found = -1;
    for (uint32_t i = 0; i + (uint32_t)n <= BANK; i++) {
        int k = 0;
        while (k < n && (sig[k] < 0 || sig[k] == rom[i + (uint32_t)k])) {
            k++;
        }
        if (k == n) {
            if (found >= 0) {
                return false;                                 // twice: not this KERNAL
            }
            found = (int)i;
        }
    }
    if (found < 0) {
        return false;
    }
    const uint8_t *r = rom + found;
    for (int k = 0; k < n; k++) {
        if (sig[k] <= -100) {
            if (r[k] != 0x20) {
                return false;                                 // no jsr there: patched by somebody else
            }
            hook[-100 - sig[k]] = (uint16_t)(found + k);
        } else if (sig[k] <= -2) {
            sym[-2 - sig[k]] = (uint16_t)(r[k] | r[k + 1] << 8);
        }
    }
    return true;
}
#define MATCH(s) match(rom, s, (int)(sizeof(s) / sizeof(s[0])), sym, hook)

bool x16_jiffy_find(const uint8_t *rom, X16JiffyPatch *o)
{
    uint16_t sym[JS_N + 1], hook[AT_N];
    memset(sym, 0, sizeof(sym));
    memset(o, 0, sizeof(*o));
    if (!MATCH(sig_list) || !MATCH(sig_bit) || !MATCH(sig_tk) || !MATCH(sig_rx) || !MATCH(sig_eoi) || !MATCH(sig_end)) {
        o->why = "its serial routines are not the ones known";
        return false;
    }
    // the redirected calls must go where the code will send them on
    #define TO(h) (rom[hook[h] + 1] | rom[hook[h] + 2] << 8)
    if (TO(AT_NEW) != sym[JS_DATAHI] || TO(AT_TX) != sym[JS_DATAHI] || TO(AT_RX) != sym[JS_CLKHI] || TO(AT_BIT) != sym[JS_SERIAL_DELAY] || TO(AT_TK) != sym[JS_DEBPIA]) {
        o->why = "its serial routines are not the ones known";
        return false;
    }
    // the longest run of the linker's fill byte below the jump table; 8 bytes on either side stay free
    uint32_t best = 0, len = 0;
    for (uint32_t i = 0; i < 0x3E98; ) {
        uint32_t j = i;
        while (j < 0x3E98 && rom[j] == 0xAA) {
            j++;
        }
        if (j - i > len) {
            len = j - i;
            best = i;
        }
        i = j + 1;
    }
    if (len < JD_END + 16) {
        o->why = "its KERNAL bank has no room for the code";
        return false;
    }
    best += 8;
    uint16_t at = (uint16_t)(0xC000 + best);
    o->p[0].at = (uint16_t)best;
    o->p[0].len = JD_END;
    memcpy(o->p[0].old_, rom + best, JD_END);
    memcpy(o->p[0].new_, jd_code, JD_END);
    sym[JS_SELF] = at;
    for (unsigned k = 0; k < sizeof(jd_fix) / sizeof(jd_fix[0]); k++) {
        uint8_t *q = o->p[0].new_ + jd_fix[k].at;
        uint16_t v = (uint16_t)((q[0] | q[1] << 8) + sym[jd_fix[k].sym]);
        q[0] = (uint8_t)v;
        q[1] = (uint8_t)(v >> 8);
    }
    static const uint8_t entry[AT_N] = { JD_NEW, JD_BIT, JD_TX, JD_RX, JD_TK };
    for (int k = 0; k < AT_N; k++) {
        uint16_t v = (uint16_t)(at + entry[k]);
        o->p[1 + k].at = hook[k];
        o->p[1 + k].len = 3;
        memcpy(o->p[1 + k].old_, rom + hook[k], 3);
        o->p[1 + k].new_[0] = 0x20;
        o->p[1 + k].new_[1] = (uint8_t)v;
        o->p[1 + k].new_[2] = (uint8_t)(v >> 8);
    }
    o->ok = true;
    return true;
}
