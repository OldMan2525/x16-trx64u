# Commander X16 core for TRX64U-MultiCore

A Commander X16 (65C02 or 65C816 at 8/10 MHz, VERA video, YM2151 + PSG audio, SD card, USB pads, keyboard)
for the [TRX64U-MultiCore](https://github.com/jondalar/TRX64U-MultiCore) host on the Commodore 64 Ultimate.
It is a large (flat, `.cfw`) core: host and core are one bitstream. Credits: [CREDITS.md](CREDITS.md).

Status: experimental, core id `x16`. Release v0.3.7 is built on and for the TRX64U-MultiCore **0.3.7** host. On a C64 Ultimate with
that host it boots to READY on both CPUs; keyboard, FM/PSG audio, SD card, IEC drive, mouse, pads, Run PRG, the 18/20 MHz speeds, folders as SD card
or disk, and loading with JiffyDOS work (board tests 24 and 25 Dec 2026).

## Install
Download `x16.cor` from the [latest release](../../releases/latest/download/x16.cor) and put it in the cores
folder of the host.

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
This repository is an overlay of a TRX64U-MultiCore **v0.3.7** tree (`cores/x16/...`; the core has its own app in `cores/x16/app`).
Copy `cores/x16/` into a checkout of tag v0.3.7, run `python3 cores/x16/tools/gen_mono.py --check` and
`python3 cores/x16/tools/register.py --no-logos`, commit, then `bash cores/x16/tools/build_ownapp.sh x16 <tree>` (Vivado 2024.1 container,
about 40 min): flat bitstream, the core's own app, packed `.cor`. Benches: `cores/x16/sim/run_all.sh` (iverilog). See `docs/DEVELOPMENT.md`.

## Versioning
Core tag `vX.Y.Z` is built and tested against TRX64U-MultiCore host `X.Y.Z`.

| Core | Host |
|---|---|
| v0.2.0 | 0.2.0 |
| v0.2.1 | 0.2.1 (update the host first: install the host `.txu` and copy its `.u2a` apps to `/cores/apps/`) |
| v0.3.5 | 0.3.5 |
| v0.3.7 | 0.3.7 |

A core runs only on the host it was built for, or higher where the host says so. v0.3.7 needs host 0.3.7.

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
