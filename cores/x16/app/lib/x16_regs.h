// The Commander X16 core's register block as the application uses it. Source: cores/x16/rtl/trx/x16_regs.v (ID, CTRL, OPT, VID, WBADD, debug, pads, mouse, SD mailbox),
// x16_top.v (CAPS, BUILD, the frame-writer registers 0C0..0CB) and x16_win.v (the ROM window); cores/x16/app/gateware.toml has the same list.
#ifndef COREAPP_X16_REGS_H
#define COREAPP_X16_REGS_H

// The registers are named by the driver table of the app (drvtab.h, made from the TOML A: cores/x16/app/gateware.toml and the blocks of the base that sdk.toml names); the offset the
// core's register interface (RegBind, CoreIo rd/wr) takes is the address in the table minus the address of the block "ident", which sits at the start of the core's window.
#include "drvtab.h"
#define X16_OFS(addr)  ((addr) - DRV_ident_ADDR)

#define X16_FEAT  X16_OFS(DRV_x16_features_feat_ADDR) // b0 the SD size register (X16_SD_MOUNT + 4) is in 512 byte sectors
#define X16_SD_MOUNT  X16_OFS(DRV_x16_sd_sd_mount_ADDR) // b0 a card is present; the size in sectors at +4
#define X16_MBOX_STATUS  X16_OFS(DRV_x16_mbox_mbox_status_ADDR) // b0 pending, b1 write, b2 unit, b7:4 request tag (DONE carries it back in b7:4)
#define X16_MBOX_LBA  X16_OFS(DRV_x16_mbox_mbox_lba_ADDR)
#define X16_MBOX_DONE  X16_OFS(DRV_x16_mbox_mbox_done_ADDR)
#define X16_CTRL  X16_OFS(DRV_x16_machine_ctrl_ADDR) // b0 reset hold (1 after reset), b1 cpu_sel (0 = 65C02, 1 = 65C816), b2 speed (0 = 8 MHz, 1 = 10 MHz; b7 = 1: 20 MHz clock enables, experimental, IEC traffic runs at 8), b3 pause, b4 run (ROM loaded), b6:5 high RAM size (0 = 512K, 1 = 1MB, 2/3 = 2MB)
#define X16_CTRL_HOLD   0x01
#define X16_CTRL_CPU    0x02
#define X16_CTRL_SPEED  0x04
#define X16_CTRL_FAST   0x80            // speed code {b7,b2} = 2: 20 MHz CPU clock enables (effective ~18 MHz on a BASIC-like mix)
#define X16_CTRL_PAUSE  0x08
#define X16_CTRL_RUN    0x10
#define X16_CTRL_RAM_SHIFT 5
#define X16_OPT  X16_OFS(DRV_x16_machine_opt_ADDR) // b0 VERA pacing (1: every CPU access to VERA waits until 12 clk_m (a real 8 MHz X16's STA abs spacing) have passed since the previous one; 0 = off, default). Own register: CTRL has no free bit
#define X16_OPT_VPACE   0x01
#define X16_VID         X16_OFS(DRV_x16_machine_vid_ADDR)   // 0A3 b0 the 60 Hz raster / A/V standard bit (reset 1): the Video system setting's op writes it; NOT reg_bind'ed (a bound register is rewritten from its settings at every commit)
#define X16_WBADD  X16_OFS(DRV_x16_machine_wbadd_ADDR) // 14 bit window address: low byte, then bits 13:8 (write the high byte too). The BASIC block's offset (0..8191) + WBADD * 256 = the byte of the core's DDR2 area. ROM slot k of 8 KiB = WBADD k * 0x20; low RAM (cpu address a) = WBADD 0x800 + a / 256; banked RAM bank b = WBADD 0x1000 + b * 0x20; $0002-$01FF (zero page, stack) are served by the bus, not DDR2, through the same addresses
#define X16_ADDR  X16_OFS(DRV_x16_diag_addr_ADDR) // debug: CPU address sample; 0B4 DEV_CYC, 0B8 N_HIT, 0BC N_MISS (32 bit)
#define X16_PAD1  X16_OFS(DRV_x16_pad_pad1_ADDR) // 16 bit, low byte first, the high byte commits (bit n = pad button n: Up Down Left Right B Y Select Start A X L R)
#define X16_PAD2  X16_OFS(DRV_x16_pad_pad2_ADDR)
#define X16_MOUSE_DX  X16_OFS(DRV_x16_mouse_mouse_dx_ADDR) // W signed 8 bit x delta (right +), staged; USB y is down +
#define X16_MOUSE_DY  X16_OFS(DRV_x16_mouse_mouse_dy_ADDR) // W signed 8 bit y delta (down +): the write commits the pair
#define X16_MOUSE_BTN  X16_OFS(DRV_x16_mouse_mouse_btn_ADDR) // RW b0 left, b1 right, b2 middle

// The frame writer (SNES convention: FB_LATEST b7 valid / b1:0 buffer, FRAME_SEQ, FB_BASE and FB_STRIDE 32 bit little endian, written by the app from the descriptor)
#define X16_FB_LATEST  X16_OFS(DRV_x16_video_fb_latest_ADDR)
#define X16_FRAME_SEQ  X16_OFS(DRV_x16_video_frame_seq_ADDR)
#define X16_FB_OVERRUNS  X16_OFS(DRV_x16_video_fb_overruns_ADDR) // R 16 bit little endian: lines the frame writer could not hand to the DDR2 in time (counts to 65535, then wraps to 0; reset only by a core reload)
#define X16_FB_BASE  X16_OFS(DRV_x16_video_fb_base_ADDR)
#define X16_FB_STRIDE  X16_OFS(DRV_x16_video_fb_stride_ADDR)

// The ROM goes through the BASIC block of the host's ROM aperture (offset 0, 8 KiB per write run); x16_win.v adds wbadd << 8.
#define X16_SLOT_BYTES  8192u
#define X16_SLOT_WB     0x20u           // WBADD step per slot
#define X16_ROM_256K    262144u
#define X16_ROM_512K    524288u

// DDR2 window offsets (from 0x01000000): ROM 0, low RAM 0x80000 (64 KiB slot), banked RAM 0x100000 (2 MiB slot), frame buffers 0x900000 (= 0x01900000, fixed in x16_top.v).
// 640 x 480 RGB565 = 1280 bytes per row, 614400 per picture; four buffers at a 1 MiB stride end at 0xD00000. The frame writer must use exactly these.
#define X16_W_FB        0x900000u
#define X16_W_STAGE    0x380000u       // the SD staging sector
#define X16_FB_STRIDE_V 0x100000u

#endif
