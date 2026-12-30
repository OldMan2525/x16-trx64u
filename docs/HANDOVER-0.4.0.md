# Commander X16 v0.4.0: handover for the build of both parts (XC7A50T and XC7A100T)

Read first: in rix-multicore-management `notes/both-parts-0.4.0.md` (the common recipe; this core follows it), `notes/large-core-60hz-menu-recipe.md` and `notes/release-block.md`. Then `docs/DEVELOPMENT.md` here.

- Source: this public repository, branch `host-0.4.0` (x16-trx64u-dev is old: it stops at v0.3.7). Base: MultiCore v0.4.0, SDK 0.10.0, version 0.4.0.
- **The 50T needs a new Vivado run too.** Do not pack an older x16 bitstream: `cores/x16/rtl/cpu65c02/cpu_65c02_x16.v` changed after v0.3.10.2 (decimal mode no longer survives a reset; ADC/SBC after SED, CLD, PLP).
- 100T: `parts` is set; `tools/mono_part.py` converts `mono/build_mono.tcl`; no LOC, BEL or pblock on sites. Never built for the 100T: its WNS is unknown. The 50T had +0.184 ns in v0.3.10.2.
- `scripts/v0400.sh` builds and packs both files from one commit with the same app (tree, app, build, pack; `scripts/both.sh` has the steps all of OldMan2525's cores share). Its tree stage is `tools/build_x16.sh tree`.
  `tools/build_x16.sh` and `cores/x16/tools/build_ownapp.sh` alone build the **50T only**.
- App: the 10 test units of SDK 0.10.0 pass and every negative control fails as it must; the app links for the RISC-V with SDK 0.10.0 (1,666,128 bytes). The whole script ran with a stand-in for Vivado.
- Registry: the workflow pin is the one of 2026-12-27, which writes [t50] and [t100]. The registry knows three numbers only: a fix after v0.4.0 is not offered as an update to who has 0.4.0.
- Board (C64 Ultimate, 50T), 30 Dec 2026: v0.3.10.2 plays *Second Reality X16* to the end with the 65C02 and without stutter (one run); with the 65C816 it did before. The earlier "65C02 crashes" of v0.3.10.2 were a v0.3.10.1 file still on the card.
- Open: issues #9 and #11, the spaceship scene is choppy for two testers, probably slow storage (the scene streams 1 MB from the card).

## Build (on the VM; two Vivado runs, the 100T first, about 90 minutes)

    rm -rf ~/x16-dev-040
    git clone -q -b host-0.4.0 git@github.com:OldMan2525/x16-trx64u ~/x16-dev-040
    bash ~/x16-dev-040/scripts/v0400.sh all

It ends with `pack: OK` after size and sha256 of `~/trx64-artifacts/x16_100T-<commit>.cor` and `x16-<commit>.cor`. Any problem prints `STOP:` and the reason. After a stop in the second run, the same command again
takes the finished 100T bitstream from the build cache. The steps alone: `v0400.sh tree`, `app`, `build`, `pack`. For a release the files are `x16.cor` and `x16_100T.cor`.

## Board checklist (host 0.4.0, C64 Ultimate = the 50T file, copied to the stick as `x16.cor`; nobody has run this core on a 100T)
1. Host Settings > Core program = **SD card**, then = **Flash**: the X16 comes up to READY both times.
2. *Second Reality X16* to the end with the 65C02, then with the 65C816.
3. *Restart Core* and *Reset* a few times with the 65C02, also in the middle of the demo: it always comes back to READY (before: HW FAULT B0).
4. Picture on HDMI and the A/V port, Video system NTSC and PAL; the whole menu.
5. Sound (YM2151 and PSG); one save to the SD card; a folder as SD card; Mount folder and run; JiffyDOS load.
6. C64 keyboard, USB keyboard, USB pad; settings survive a power cycle.
