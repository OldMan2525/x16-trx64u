# Commander X16 core for TRX64U-MultiCore

A Commander X16 (65C02 or 65C816 at 8/10 MHz, VERA video, YM2151 + PSG audio, SD card, USB pads, keyboard)
for the [TRX64U-MultiCore](https://github.com/jondalar/TRX64U-MultiCore) host on the Commodore 64 Ultimate.
It is a large (flat, `.cfw`) core: host and core are one bitstream. Credits: [CREDITS.md](CREDITS.md).

Status: experimental, core id `x16`. On a C64 Ultimate with the 0.2.0 host it boots to READY on both CPUs,
FM/PSG audio and the keyboard work, and BASIC/SD card programs run (29 Nov 2026 board tests).
TODO(user): confirm the current state of the SD card app side (branch work `x16-sd`/`x16-sdapp`) and the version number (core.toml says 0.0.1).

## Install
Download `x16.cor` from the [latest release](../../releases/latest/download/x16.cor) and put it in the cores
folder of the host. TODO(user): confirm the folder; the build produces `x16-<hash>.cor`, release assets are named `x16.cor` (rename at release time)
when attaching it to a release.

## ROM you must supply
The Commander X16 system ROM as `rom.bin` in `cores/x16/roms/` on the stick: 262,144 bytes (current releases),
524,288 bytes also accepted. It is not included or distributed here; the app loads it into the core.
For an SD card, supply a FAT32 image (mounted through the app menu).

## Build
Built inside a TRX64U-MultiCore 0.2.1 tree (0.2.0 for core v0.2.0): this repository is an overlay of it (`cores/x16/...`, `coreapp/cores/x16*`).
Copy it over a checkout of the fork, register the core (`cores/x16/tools/register_x16.py`) and run
`build_core.sh x16` (Vivado 2024.1; about 27 min), or `cores/x16/mono/build.sh` for the flat bitstream and
`--pack-cor` for the `.cor`. Benches: `cores/x16/sim/run_all.sh` (iverilog). See `docs/DEVELOPMENT.md`.
TODO(user): verify the build from a clean checkout.

## Versioning
Core tag `vX.Y.Z` is built and tested against TRX64U-MultiCore host `X.Y.Z`.

| Core | Host |
|---|---|
| v0.2.0 | 0.2.0 |
| v0.2.1 | 0.2.1 (update the host first: install the host `.txu` and copy its `.u2a` apps to `/cores/apps/`) |

A core built for host 0.2.1 runs only on host 0.2.1 or higher. If you recently upgraded the host app to 0.3.0, use the 0.2.1 core until I
release a 0.3.0 build. It will work fine, it just won't have analog NTSC/PAL video out, requiring an HDMI display.

New in v0.2.1: the IEC serial bus is wired to the C64U's IEC port (a real 1541 was tested; the drive must be device 9 or higher), and a USB mouse (3 buttons) works. RUN/STOP is Pause/Break.

## Licence
GPL-3.0, see [LICENSE](LICENSE); bundled parts keep their own notices (`cores/x16/rtl/NOTICE`).
The host-shell copies in `cores/x16/mono/host` are credited to Alex (Jondalar), see CREDITS.md.

## Provenance and ROM check
Third-party and derived parts, with upstream commits and licence terms: `NOTICE` and `PROVENANCE.md`.
`tools/check_no_roms.sh` (copied from TRX64U-MultiCore, unchanged) scans the repository, or the paths given, for ROM content; it only has Apple //e ROM hashes, so it is not a check for X16 ROM images.
