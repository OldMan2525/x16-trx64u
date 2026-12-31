# Commander X16 core for TRX64U-MultiCore

A Commander X16 (65C02 or 65C816 at 8/10 MHz, VERA video, YM2151 + PSG audio, SD card, USB pads, keyboard)
for the [TRX64U-MultiCore](https://github.com/jondalar/TRX64U-MultiCore) host on the Commodore 64 Ultimate.
It is a large (flat, `.cfw`) core: host and core are one bitstream. Credits: [CREDITS.md](CREDITS.md).

Status: experimental, core id `x16`. v0.4.0 is built from TRX64U-MultiCore 0.4.0 with SDK 0.10.0 (see "New in v0.4.0"): *Second Reality X16* runs to the end on a C64 Ultimate (XC7A50T, 2026-12-30) without stutter or sound
problems; with slow storage the end of the demo may still stutter. On an XC7A100T it ran to the end as well (2026-12-31). With
v0.3.7 on a C64 Ultimate it boots to READY on both CPUs; keyboard, FM/PSG audio, SD card, IEC drive, mouse, pads, Run PRG, the 18/20 MHz speeds, folders as SD card
or disk, and loading with JiffyDOS work (board tests 24 and 25 Dec 2026).

## Install
Download the file for your FPGA from the [latest release](../../releases/latest): `x16.cor` for the XC7A50T (C64 Ultimate) or `x16_100T.cor` for the XC7A100T (the host refuses the other one),
and put it as `x16.cor` in the cores folder of the host.

## ROM you must supply
The Commander X16 system ROM as `rom.bin` in `cores/x16/roms/` on the stick: 262,144 bytes (current releases),
524,288 bytes also accepted. It is not included or distributed here; the app loads it into the core.
For an SD card, supply a FAT32 image or use a folder (below), mounted through the app menu.

## A folder as SD card or disk
- **SD card:** Home, RETURN on the SD row, "Mount folder as SD card", open the folder, "Use this folder", then RETURN at the size. The X16 restarts with that folder as the root
  of its SD card. What the X16 saves, renames or deletes is written back to the folder about a second later. Use a copy of a folder until you trust it.
- **Mount folder and run:** in the Library, on a `.PRG` or `.P00` file: its folder becomes the SD card and the program starts, so it finds its data files.
- **Disk:** Home, RETURN on the drive's row, "Mount folder as disk": the folder's files as a read-only 1541 disk (up to 664 blocks and 144 files; what does not fit is reported).
- Limits: 16,384 files and folders on a card; files added to the folder from outside appear at the next mount; hidden files are left out. A folder in the internal flash
  can only be used through "Mount folder and run", and is read only there.

## JiffyDOS
Set **JiffyDOS** to On and reset. Loads from an IEC drive that speaks JiffyDOS are then much faster: a 64-block file took 8 seconds instead of 35 (virtual 1541 with a JiffyDOS ROM).
- The drive needs its own JiffyDOS support: a JiffyDOS 1541 ROM that you supply ("Set as 1541 ROM" in the Library), or an SD2IEC (not tested on the hardware yet). A drive without it works as before.
- No modified X16 ROM is needed. The app patches the KERNAL in the core's memory while it loads `rom.bin`; your file is not changed. ROM releases R43 to R49 are recognised; another ROM runs unpatched, with a message.
- Tested on the hardware: loading. Saving with JiffyDOS On has not been reported on yet.

## Build
This repository is an overlay of a TRX64U-MultiCore **v0.4.0** tree (`cores/x16/...`; the core has its own app in `cores/x16/app`).
On the build machine (Vivado 2024.1 container, `build_core.sh` in `~/bin`): `bash tools/build_x16.sh` makes that tree, the bitstream, the app
(SDK 0.10.0) and the `.cor` for the XC7A50T, about 45 minutes; `bash scripts/v0400.sh all` makes the files for both FPGAs. Benches: `cores/x16/sim/run_all.sh` (iverilog). The single steps are in `docs/DEVELOPMENT.md`.

## Versioning
Core tag `vX.Y.Z` is built from TRX64U-MultiCore `X.Y.Z`; a fourth number is a later core built from the same release.

| Core | Built from |
|---|---|
| v0.2.0 | 0.2.0 |
| v0.2.1 | 0.2.1 |
| v0.3.5 | 0.3.5 |
| v0.3.7 | 0.3.7 |
| v0.3.10, v0.3.10.1, v0.3.10.2 | 0.3.10 |
| v0.4.0, v0.4.0.1 | 0.4.0 |

The menu and the download page of the host know three numbers only: v0.4.0 and v0.4.0.1 both show as 0.4.0, and an installed v0.4.0 is not offered v0.4.0.1 as an update. Take the file from the [releases](../../releases).

The number says what the core was built from, not which host it needs: host and core are one bitstream, and a core runs on older and newer hosts.

New in v0.4.0.1 (the bitstreams of v0.4.0 with a new app):
- **SD card** (#9, #11): a program that reads a file from the card gets the next part of it read ahead into 4 MB of unused memory. Programs that stream while they draw (the spaceship at the end of *Second Reality X16*) no longer wait for a
  slow USB stick at every sector. Images and folders; writing is unchanged.
- **A drive that fails** is no longer read as zeros: the X16 waits, the stick is tested again and the read is repeated.
- **F8, Support, Bug report** writes its file.

New in v0.4.0:
- Built on the 0.4.0 release with SDK 0.10.0.
- First file for the XC7A100T.
- **65C02** (#9): decimal mode no longer survives a reset (the red screen "HW FAULT B0" after a crash), and ADC/SBC directly after SED, CLD or PLP use the new decimal setting.

New in v0.3.10.2:
- **65C02** (#9): it now behaves as the chip in a real X16 where it did not: WAI waits for an interrupt, an interrupt clears decimal mode and is never taken for a BRK, indexed instructions touch a device
  register once and never one on the page below, and only a real interrupt switches the ROM to bank 0. Meant for *Second Reality X16*, which failed with the 65C02 and ran with the 65C816; not yet confirmed on the hardware.
- **Volume**: the sound is twice as loud (+6 dB). Volume 100 % now is what 200 % was before, so turn it down before the first start.

New in v0.3.10.1 (*Second Reality X16* ran to the end without stutter with the 65C816 at 8 MHz, VERA pacing Off):
- **SD card** (#9): the machine runs on while it waits for a sector, as with a real card, so music plays on while a program loads (Second Reality's end credits). It is only stopped when an
  answer takes longer than 50 ms. The app also answers one sector after the other at once, not one per poll.

Known in v0.3.10 and v0.3.10.1 (#9): with **CPU** set to **65C02**, *Second Reality X16* crashes: an interrupt did not clear decimal mode, so the music player overwrote the demo's code (seen in two memory
dumps). v0.3.10.2 clears it. The 65C816 is not affected.

New in v0.3.10 (on the hardware so far: the start with the drive enabled, and the *Second Reality X16* demo played through):
- **CPU speed** (#9, #11): 8 and 10 MHz are kept in ordinary code. Clock ticks lost while the memory was busy are made up; before, 8 MHz was about 7.5 MHz, less in code that
  draws through VERA from scattered memory. Accesses to VERA and the other chips do not get closer together than before. **VERA pacing** stays Off by default: it only slows programs down.
- **SD card** (#9): the machine waits at most 5 ms, not up to 20, until the app notices that it wants a sector.
- **READY with the drive enabled and no SD card** (#10, confirmed on the hardware): the virtual 1541 stays off the IEC bus until its own ROM has started.
- *Reset* and *Restart Core* are the first two rows of the Home page (SDK 0.9.0). *Restart Core* also loads the ROM files again and takes the place of *Reload ROMs, reset*.

New in v0.3.7: built on the 0.3.7 release; a folder as SD card or as disk, and "Mount folder and run" (#8); JiffyDOS on the IEC bus (#6).
New in v0.3.5: built on the 0.3.5 release with its own app; new setting **Video system** (NTSC 60 Hz / PAL 50 Hz, HDMI and the A/V port);
analog A/V output; "Core program = Flash" starts the core; Pad map is on the Input tab.
New in v0.2.1: the IEC serial bus is wired to the C64U's IEC port (a real 1541 was tested; the drive must be device 9 or higher), and a USB mouse (3 buttons) works. RUN/STOP is Pause/Break.

## Licence
GPL-3.0, see [LICENSE](LICENSE); bundled parts keep their own notices (`cores/x16/rtl/NOTICE`).
The host-shell copies in `cores/x16/mono/host` are credited to Alex (Jondalar), see CREDITS.md.

## Provenance and ROM check
Third-party and derived parts, with upstream commits and licence terms: `NOTICE` and `PROVENANCE.md`.
`tools/check_no_roms.sh` (copied from TRX64U-MultiCore, unchanged) scans the repository, or the paths given, for ROM content; it only has Apple //e ROM hashes, so it is not a check for X16 ROM images.
