// A folder of a medium as the X16's SD card (issue #8). The sector engine (sectors.cc) mounts a folder through a table of functions (folderhd_api.h, T128: made for the Amiga's folder hard
// disk) and serves the sectors of the CoreFile it gets; this is the X16's implementation of that table: the folder tree as an MBR with one FAT32 partition, computed when a sector is read.
//
//   read      MBR, boot sector, FS info, both FATs and the directories (with long names) come from an index of the tree made at the mount; file sectors come from the host files.
//   write     every sector the X16 writes goes to an overlay (the first ones in the heap, the rest in <medium>/trx64/x16card.scratch) and is read back from it.
//   fold-back when the X16 has not written for a second (and at eject / before a reset) the card's tree is walked through its own FAT and directories and the host folder is brought to
//             it: folders made, files renamed, created, replaced (written to a temporary file first, then renamed), deleted. A tree that does not add up (a broken or crossed chain, a
//             formatted card) deletes nothing.
// The layout is frozen for the life of the mount: files put into the folder from outside meanwhile are seen at the next mount, and never overwritten by the fold-back.
#ifndef X16_FATDIR_H
#define X16_FATDIR_H

#include "fsif.h"
#include "io.h"
#include "folderhd_api.h"

#define XFD_ENTRIES_MAX 16384            // files and folders in the tree
#define XFD_MIN_MB 64                    // FAT32 needs at least 65525 clusters
#define XFD_MAX_MB 32768
#define XFD_HEAP_SECTORS 1024            // overlay sectors kept in the heap; a read only medium has nothing else
#define XFD_OVERLAY_MAX 131072           // sectors one mount can take in writes (64 MB)
#define XFD_SLICE_MS 20

const FolderHdApi *x16_fatdir_table(void);

// What went wrong since the last call (one sentence for the screen), or null.
const char *x16_fatdir_notice(void);

#endif
