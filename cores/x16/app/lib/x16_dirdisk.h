// A folder of a medium as the disk in drive A (issue #8): the folder's programs as a .d64 that is made in memory when the drive opens it, read only. The drive library opens its images through
// CoreCtx::fs, so the image has a name in the folder that no real file has: "<folder>/<disk name> [folder].d64". This file system in front of the app's own answers for such names and passes
// everything else on; the drive, its Eject and the stored mounts ("Mount Drive A") need nothing of their own.
#ifndef X16_DIRDISK_H
#define X16_DIRDISK_H
#include "fsif.h"

#define X16_DIRDISK_SUFFIX " [folder].d64"

// The file system with the folder disks in front of `inner`; made once, the same object at every later call (whatever is passed).
CoreFs *x16_dirdisk_fs(CoreFs *inner);
// The image's name for a folder ("" as the name: the folder's own). False when it is too long.
bool x16_dirdisk_path(const char *folder, const char *name, char *out, int n);
// What the last opened folder disk left out, a sentence for the screen, or null; asked once.
const char *x16_dirdisk_notice(void);

#endif
