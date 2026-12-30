# Commander X16 v0.4.0: handover for the build of both parts (XC7A50T and XC7A100T)

Read first: in rix-multicore-management `notes/both-parts-0.4.0.md` (the common recipe; this core follows it), `notes/large-core-60hz-menu-recipe.md` and `notes/release-block.md`. Then `docs/DEVELOPMENT.md` here.

- Source: this public repository, branch `host-0.4.0` (x16-trx64u-dev is old: it stops at v0.3.7). Base: MultiCore v0.4.0, SDK 0.10.0, version 0.4.0.
- **The 50T needs a new Vivado run too.** Do not pack an older x16 bitstream: `cores/x16/rtl/cpu65c02/cpu_65c02_x16.v` changed after v0.3.10.2 (decimal mode no longer survives a reset; ADC/SBC after SED, CLD, PLP).
- 100T: `parts` is set; `tools/mono_part.py` converts `mono/build_mono.tcl`; no LOC, BEL or pblock on sites. Never built for the 100T: its WNS is unknown. The 50T had +0.184 ns in v0.3.10.2.
- `bash tools/build_x16.sh tree` makes the build tree (~/trx-x16-040) and runs the checks. `cores/x16/tools/build_ownapp.sh` builds and packs the **50T only**: for the 100T use the recipe's steps (lane `x16_100t`, pack with `--fpga xc7a100t`, `x16_100T.cor`). Both files from one commit, the same app.
- App: the 10 test units of SDK 0.10.0 pass. The app was not linked for the RISC-V yet (no toolchain in the session that moved it): link it before Vivado.
- Registry: the workflow pin is the one of 2026-12-27, which writes [t50] and [t100]. The registry knows three numbers only: a fix after v0.4.0 is not offered as an update to who has 0.4.0.
- Board (C64 Ultimate, 50T), 30 Dec 2026: v0.3.10.2 plays *Second Reality X16* to the end with the 65C02 and without stutter (one run); with the 65C816 it did before. The earlier "65C02 crashes" of v0.3.10.2 were a v0.3.10.1 file still on the card.
- Board test of v0.4.0: the demo with both CPUs, *Restart Core* a few times with the 65C02 (also in the middle of the demo), sound, one save to the SD card. Nobody has run this core on a 100T.
- Open: issues #9 and #11, the spaceship scene is choppy for two testers, probably slow storage (the scene streams 1 MB from the card).
