// JiffyDOS in the X16's KERNAL (issue #6): a patch for the ROM image in the core's memory, made for the image at hand. No ROM content is in this repository and the user's file is not changed:
// the places are found by the signatures of the KERNAL's serial routines, the added code (app/jiffy/x16_jiffy.s) goes into the KERNAL bank's unused bytes.
#ifndef X16_JIFFY_H
#define X16_JIFFY_H
#include <stdint.h>

#define X16_JD_PIECES 6
#define X16_JD_MAX 256
struct X16JiffyPatch {
    struct { uint16_t at, len; uint8_t old_[X16_JD_MAX], new_[X16_JD_MAX]; } p[X16_JD_PIECES];     // at: offset in the ROM image (bank 0)
    bool ok;
    const char *why;                                                                               // not ok: what is missing
};
// rom: the first 16 KiB (the KERNAL bank). Fills `out` and answers out->ok.
bool x16_jiffy_find(const uint8_t *rom, X16JiffyPatch *out);
#endif
