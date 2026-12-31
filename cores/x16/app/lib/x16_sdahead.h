// Read-ahead for the X16's SD card (issues #9 and #11). The sector engine of the base (sectors.cc) reads one sector of 512 bytes from the medium per request, and the machine stands still in its
// program meanwhile: a USB stick needs milliseconds for that, whatever the size. A program that streams a file (the last scene of Second Reality: 1 MB in the pauses between two pictures) is late then.
// Here a run of sectors is read in pieces of 16 KB, further and further ahead of the program, into 4 MB of the core's DDR2 region that the machine does not use; its requests are answered from there.
//
// A piece is read whole as well when a second single sector of it is asked for (the FAT, the directories).
//
//   Never stale: a write by the X16, sector 0 (every start of the card reads it first) and another medium empty the whole store. Writes go to the base's engine as before.
#ifndef X16_SDAHEAD_H
#define X16_SDAHEAD_H
#include "ctx.h"

#define X16_W_AHEAD     0x400000u          // DDR2 window: 0x400000..0x7FFFFF (behind the staging sector at 0x380000, below the pictures at 0x900000)
#define X16_AH_CHUNK    16384u             // one read of the medium
#define X16_AH_CHUNKS   256u               // 4 MB
#define X16_AH_MAX      3072u              // sectors ahead at most (1.5 MB)

bool x16_sd_request(CoreCtx *c);           // answers the request in the mailbox; false: there is none
bool x16_sd_ahead(CoreCtx *c);             // one piece ahead of the program that reads now; false: nothing to do
void x16_sd_forget(void);                  // empties the store (a mount)

// A read that fails is not answered but tried again until it succeeds: a stick that failed once is dropped by its driver for good, every read after that fails too. The board's half (x16_board.cc)
// makes the driver test it again.
void x16_sd_set_wake(void (*f)(const char *drive));
const char *x16_sd_notice(void);           // a line for the person, once, or 0
#endif
