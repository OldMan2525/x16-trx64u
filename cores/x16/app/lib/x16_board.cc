// The board side of the X16's SD card (x16_sdahead.h). Board code: it builds only for the RISC-V application (the native tests stand without it).
#include "x16_sdahead.h"
#include "board.h"
#include "FreeRTOS.h"
#include "task.h"
#include "file_device.h"

// The USB storage driver (usb_scsi.cc) marks a stick as failed after one read command that went wrong and does not look at it again until it is pulled and plugged in. "Unknown" is the state it has when it
// is plugged in: the driver's poll tests it, and takes it back when it answers. A drive that is not there (pulled) is not in the list.
static void medium_wake(const char *drive)
{
    bool failed = false;
    portENTER_CRITICAL();
    if (FileDevice *d = FileDevice::find(drive)) {
        BlockDevice *b = d->get_block_device();
        if (b && (b->get_state() == e_device_failed || b->get_state() == e_device_error)) {
            b->set_state(e_device_unknown);
            failed = true;
        }
    }
    portEXIT_CRITICAL();
    if (failed) {
        printf("[x16sd] drive %s had failed: it is tested again\n", drive);
    }
}

void x16_lib_init(const BoardProfile &)
{
    x16_sd_set_wake(medium_wake);
}
