# Provenance

Every third-party or derived part of this repository: where it comes from, under which terms, what we changed. State: 2026-12-25.
The short record is `NOTICE` (and `cores/x16/rtl/NOTICE`, `cores/x16/rtl/SHA256SUMS.pristine`); this file adds the terms as written in each file's header.
Rights holders who see a problem with any part listed here: please contact us, and we remove the part concerned.

No file header is edited; credit lines stay in every file. Changes to upstream code are made only by patch files (`cores/x16/rtl/*.patch`) or by
replacement files under `cores/x16/rtl/vera/`, never by editing `cores/x16/rtl/src/`. No ROM, BIOS or game data is in the repository
(`tools/check_no_roms.sh`).

## 1. Upstream parts

The sha256 below are those of the pristine upstream files at the stated commit, taken from a fresh shallow clone on 2026-12-01; "unchanged" means the file
here has the same hash.

### 1.1 hoglet67/verilog-6502

https://github.com/hoglet67/verilog-6502, commit ef2cc5ab453b0c35e8c9f459b52eb72be70b71d7 (2025-12-14), files at the upstream root.

Header terms as written (cpu_65c02.v; ALU.v carries no licence text): "Based on original 6502 "Arlet 6502 Core" by Arlet Ottens (C) Arlet Ottens, <arlet@c-scape.nl>
Feel free to use this code in any project (commercial or not), as long as you keep this message, and the copyright notice. This code is provided "as is",
without any warranties of any kind. Support for 65C02 instructions and addressing modes by David Banks and Ed Spittles (C) 2016 David Banks and Ed Spittles"
(the same permission sentence is repeated for the 2016 part). README.md names Arlet Ottens (6502 core) and David Banks and Ed Spittles (65C02 extensions).
The upstream repository holds no licence file at that commit (root: ALU.v, README.md, cpu.v, cpu_65c02.v).

| File (under cores/x16/rtl/src/cpu65c02/) | Here | sha256 of the pristine upstream file |
|---|---|---|
| ALU.v | unchanged | bf0caeb6c5960883bc96aadab4505d4a6bc2517ace471ae4313398cc0213bec3 |
| README.md | unchanged | 58fa829aac258e251c7f8a935ac7beaaa5d244b3ffe7ab85b960b33a54ebec9f |
| cpu_65c02.v | unchanged | b88b7873abf5fccbbdce3cdf43be3528ee7633296aa886bd00da1888ad5804ca |

Derived here: `cores/x16/rtl/cpu65c02/cpu_65c02_x16.v` = `cpu_65c02.v` + `cores/x16/rtl/cpu65c02-x16.patch` (DIMUX = DI, WAI, D and B on interrupts, idle and vector pull outputs; the header, with its notice, is kept as is).
Not taken from upstream: cpu.v.

### 1.2 jotego/jt51

https://github.com/jotego/jt51, commit 2ca6601e6e69e1a3a529920506ee0657ccd30513 (2026-10-19), directory hdl/ (only the .v files listed).

Header terms as written (every file below, same text): "This file is part of JT51. JT51 is free software: you can redistribute it and/or modify it under the terms of
the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. ...
Author: Jose Tejada Gomez. Twitter: @topapate". Licence text: `cores/x16/rtl/src/jt51/LICENSE` (GPL-3.0).

| File (under cores/x16/rtl/src/jt51/) | Here | sha256 of the pristine upstream file |
|---|---|---|
| LICENSE | unchanged (upstream LICENSE, repository root) | 589ed823e9a84c56feb95ac58e7cf384626b9cbf4fda2a907bc36e103de1bad2 |
| jt51.v | unchanged | 756228a33c9922a96a4a6878c42c79bbfd90e59834a590fb9dbf41bc8f2c2e5d |
| jt51_acc.v | unchanged | cf31aee03b925069819e0aaf360b3c1109cfb0442364ed9ab6cb64430378f9b7 |
| jt51_csr_op.v | unchanged | b129bf97cc155bc0e4312287af79b2c7985852ef65c1768f23ffa31badd5b648 |
| jt51_eg.v | unchanged | b8934a6609f4e470939ae305ebbde57f4ec3d8604cae4d087de442017f356407 |
| jt51_exp2lin.v | unchanged | cecc44acf6d7c8a81e80638e4a6eeb46f17d6c8d809e7a928338553bb23fb400 |
| jt51_exprom.v | unchanged | c9f33ede4c1c0af6f54ae45620d986a2c5a2f0ef16b453dc7d2eeeac85f8cbb5 |
| jt51_kon.v | unchanged | 576ffa438b84a722a3e5da700445fe994d3be6b33d0f812b2faafb8730d3b8bb |
| jt51_lfo.v | unchanged | 2bb0e19b51982f761fd50eb992c90f6dbadf467528ac09fa033b48020cd8d193 |
| jt51_lin2exp.v | unchanged | c4351ea7711364ab394ab510326111dc5047f4e57830bddef15163cbc4dcb98e |
| jt51_mmr.v | unchanged | 26ec8404c7715671c3a58f8155321e5b5eebb2a60c04a18b2de20eebd66e8c30 |
| jt51_mod.v | unchanged | 1a04fe51a56756a98b577547bbd95cf984283288f2da2e4946d75063a69d357c |
| jt51_noise.v | unchanged | d9a651bc67f9e9686d0d831fefcc4a00afaa98780c1ceaa87fce7c786a7a2aaf |
| jt51_noise_lfsr.v | unchanged | 6b58949a51dbfe8c96f19eac3aa84aaace7fcc5cc4e1902c084a93d3d1c4da91 |
| jt51_op.v | unchanged | 5dbb743c49af67e6dff7e6c65691a66371aaf5a126834525f9501a8af1420bbf |
| jt51_pg.v | unchanged | d52c369e535196ee260243b2342c6a526a1d95425440512037f3f3b5185f0a8a |
| jt51_phinc_rom.v | unchanged | 41fefe0b9bc9a3b71a036d12d723666e4b588c57625228eee278f9704a6f53b1 |
| jt51_phrom.v | unchanged | b3fb0623737dd22befa0bfa9a130d7b1437e81ff3e1842538251d5cd29a75c89 |
| jt51_pm.v | unchanged | 9625bda77a523371fc4704ac66cfec95a9d1aff343c2e770ea5aba11eb50c8f3 |
| jt51_reg.v | unchanged | 9f2712e2a041752a2dfdfdc290f2785dfa742ec827ccb8d6ff137ffb4425daa8 |
| jt51_reg_ch.v | unchanged | 2303d898fa49bf67fa8aace6c1a1e00e48d2951f9a221e75058233953f670aad |
| jt51_sh.v | unchanged | 71246f6b6989f922220cdd370cee52ecd56c7244e11073ddc618028a4136f0aa |
| jt51_timers.v | unchanged | 0fec23730c901060b34b0bf1fe946cdd055130f4a5a7db0896b3872578da1e66 |

Changed here: nothing in the files; the glue `cores/x16/rtl/trx/x16_machine.v` (own code) stretches the jt51 reset.

### 1.3 X16Community/vera-module

https://github.com/X16Community/vera-module, commit 6e8bea68a5a04687149e27b1b7b3726fb01405f4 (2025-01-06), directory fpga/source (VERA firmware v48.0.1).

Header terms as written: the .v files carry no header and no licence text. The upstream `LICENSE` is the MIT licence, "Copyright (c) 2022 Frank van den Hoef"
(copy: `cores/x16/rtl/src/vera/LICENSE`); the MIT notice is kept with the files.

| File (under cores/x16/rtl/src/vera/) | Here | sha256 of the pristine upstream file |
|---|---|---|
| LICENSE | unchanged (upstream LICENSE, repository root) | 85eb364d52c3eef12f4ae0bd61970dbd415f411f1bc3acb4acc63c77638be15e |
| addr_data.v | unchanged | 8586ddc19d4d4f27d6252ed918e1a6963aed53388b58bad9e5ef54c8a80b850b |
| audio/.gitignore | unchanged | d672cf70bb1e18b2ac0d97934e88f99f0dd6adb9bde71f619d72dbb9c9cd020b |
| audio/audio.v | unchanged | 39c86fa6bf6531455a42880cc1d36a316518908003af6c7e9ff39704d3ef77df |
| audio/audio_fifo.v | unchanged | 3e47723716e837b0cbf9e6a710713c58dc452b234bee16247b07cf53b3214255 |
| audio/dacif.v | unchanged | 766d2d3a16c10cf5f8b101e7e8ddb60d092d8439450639c11a53c82d217f81ed |
| audio/pcm.v | unchanged | 46046683491b8b264e63ad069c85c30157f3de1ec773a9af3a51393c2af43b29 |
| audio/psg.v | unchanged | f5c07182bb5c3f1af2c952c8a709f203d911bf8bc82897ed1dac66a0427b7110 |
| audio/sim/audio_attr_ram.v | unchanged | symlink to ../../sim/audio_attr_ram.v (as upstream, target not in upstream either) |
| audio/sim/dpram.v | unchanged | symlink to ../../dpram.v (as upstream, target not in upstream either) |
| audio/sim/sim.sh | unchanged | 2c674229aa57778380bc6b15100fb2625742306cb7f0047d7d7a47e2e8e4a34e |
| audio/sim/tb.gtkw | unchanged | 500eb2caf060507ab345e01932f9bbb22a93459aea016999ade02782a109810e |
| audio/sim/tb.v | unchanged | bb8ca9b543413300c0821c21d1f6c91d0f11d0504e425d574582074c7e7f7c8e |
| dpram.v | unchanged | 6b3ad6ce1c1131e63e36dccbb21f02f67d117679bf90fb7bd0a8222120c0ecc4 |
| graphics/composer.v | unchanged | b4c0fc904c05ba404be3b7306395dfa1001c2a8ef11c93cfe5f9f998f544efa0 |
| graphics/layer_line_buffer.v | unchanged | 03a967eb1415bda320cd55a6f8546e23e995509a364bd60087f4cb2ea8460b3b |
| graphics/layer_renderer.v | unchanged | e3d94da689a6a5ed0ac0085208dd86c0c1023ab8e07c7f66a8187e88204e8325 |
| graphics/sprite_line_buffer.v | unchanged | 707d4f5c119dda3dae62cd14ca49098b89fb7cb7e013081488eb8aed6dfc12af |
| graphics/sprite_renderer.v | unchanged | 33cbb1f13f6516b036ea59f1ee760637bbf92fc4106e15c1a4e21e59692268b2 |
| main_ram.v | unchanged | 13038c4c500ab6d9d12b1229241f661c86e56403da615f256e5af0d0d83401bb |
| mult_accum.v | unchanged | 6eac1a49eb5a49d1bf013e31942c2f5ab4da3551fb1affad64eeaea5d2ae0bd9 |
| palette_ram.mem | unchanged | b361ddb23668cfc76e2cddadcf234215e3211880cd7e54928b0f48ae4d0b4cc0 |
| reset_sync.v | unchanged | dd19f9a3468071ac5424a86a5e3b2d2f1d69793a823409cb589aedbfa0914c19 |
| spi/sim/.gitignore | unchanged | d672cf70bb1e18b2ac0d97934e88f99f0dd6adb9bde71f619d72dbb9c9cd020b |
| spi/sim/sim.sh | unchanged | 65fa19f39ce486f6d5cea508d444997f96cd80d5daab8952c4b46d0a0e63fb9b |
| spi/sim/tb.gtkw | unchanged | 2a3ac184d53ab200b699625758b2f78b4afa07e2db89ed0b66b08c36f187909b |
| spi/sim/tb.v | unchanged | eec0cc270be07036be0de9f0f5355ea65a7dca116d93f744d23114bad2c94742 |
| spi/spictrl.v | unchanged | 80f011a79c6eda363b6b142ec4aaae96ec69be956998186c2718a01ad22bd914 |
| top.v | unchanged | 017d95c9e1084aa139e0370eddd01fc881cc43946f2742e55f02104f3147ccd9 |
| video/gen-sinlut.py | unchanged | fc80f6ed137ecda9f5724dc39e153761683577958e406983e7b4bfd1fb746306 |
| video/video_composite.v | unchanged | 2370395bc106df70dd5db02928309b40063522552e6c2cec32876099cd84c32b |
| video/video_modulator.v | unchanged | e516154b614c1480b903b0b49fe2b5567a88f844cf4e82345dd9c001a7e894ef |
| video/video_modulator_coslut.v | unchanged | 47783c6f76d076c27bec9d0e07b5c4df7e80f370e00cee41d8643e7df6d06631 |
| video/video_modulator_mult_u8xu8_pair.v | unchanged | f6b830fb4b02b024682fdbc2689b1660bc6495cd6bff12945035e776a3d9ddee |
| video/video_modulator_sinlut.v | unchanged | 707d6ba48a0d21b2602532114e1caa56d05ff6cfc18e7f3b06289055802ce8af |
| video/video_vga.v | unchanged | d25364e72ef25fd017584b98ca7719281ca9558eed4cdaec7fda82f5522e9d3e |
| vram_if.v | unchanged | c1642f07c2343280a787a097efd646e514ff6b503dd1821704ac2bc817fabc72 |

Replaced or derived here (own files in `cores/x16/rtl/vera/`, MIT notice above applies; no header was added or edited in upstream files):

| File here | Upstream file | Change |
|---|---|---|
| vera_x16.v | src/vera/top.v | `cores/x16/rtl/x16-vera.patch` (iCE40 top turned into the X16 VERA wrapper; version registers 'V',48,0,1) |
| audio_x16.v | src/vera/audio/audio.v | "Derived from" (own header line): dacif/I2S removed, 16 bit sample strobe |
| video_vga_x16.v | src/vera/video/video_vga.v | "Derived from" (own header line): de / line_start / frame_start strobes |
| main_ram_bram.v | src/vera/main_ram.v | replacement: iCE40 SPRAM replaced by inferred block RAM, same module name |
| mult_accum.v | src/vera/mult_accum.v | replacement: behavioural model of the iCE40 SB_MAC16 configuration |
| palette_ram.v, sprite_ram.v | Lattice IP "palette_ram", "sprite_ram" | replacements written here for the Lattice IP blocks of the iCE40 design |

Not read by the build: src/vera/top.v, main_ram.v, video/* (see `cores/x16/core_sources.tcl`).

## 2. Copied from TRX64U-MultiCore

Copied from TRX64U-MultiCore (https://github.com/Jondalar/TRX64U-MultiCore, tag v0.3.7, commit d33b827f) by Alex Damhuis, GPL-3.0-or-later.

Applies to `cores/x16/mono/host/` (regenerated for core v0.3.7 from `cores/snes/mono/host` of tag v0.3.7 by `cores/x16/tools/gen_mono.py`; `cores/x16/mono/host/FROM`
is the record). Files edited after the copy, per `FROM`: top.v (mmcm_ddr CLKOUT3_DIVIDE 40 to BUFG clk_m = 25 MHz, port clk_m on the layer-2 instance), pins.xdc (clk_m in the
asynchronous clock groups), and bootrom_pkg.vhd, which is the tree's `host/bootrom_core_pkg.vhd` (the core boot ROM). The menu overlay
(overlay.v, mem/) is in the copy but replaced at build time by `cores/x16/mono/stubs/overlay_stub.v`. Headers are unchanged. Unchanged for core v0.3.10 and v0.4.0.
`cores/x16/mono/drive_leds_map.v` is `cores/c1541/drive_leds_map.v` of the same tag. sha256 of Alex's pristine files: TODO(user): not
recorded (the clone of his repository available here does not hold the host directory).

Third-party parts inside that copy keep their own notices: `host/hdmi_enc/` is the host's copy of the HDMI encoder by Sameer Puri (https://github.com/sameer, hdl-util/hdmi; `LICENSE-MIT`
"Copyright (c) 2019 Sameer Puri", `LICENSE-APACHE`), upstream commit TODO(user); `host/rv_icache.vhd` carries "Gideon's Logic B.V. - Copyright 2023".
The remaining host files carry no licence text in the header (checked by grep for licence/copyright/SPDX); TODO(user): confirm terms with Alex.

Derived from Alex's tree and not stored as copies (source commit: 07729bd583780d64f209d94b502e1a6ef45e1f17 [TODO(user): confirm; no source commit is recorded for these files, 07729bd is the tip of the checked clone, 2026-12-01]):

| File here | Source in TRX64U-MultiCore | Change |
|---|---|---|
| cores/x16/layer2_x16.v | cores/snes/layer2_snes.v | GENERATED by cores/x16/tools/gen_mono.py: same ports plus clk_m, x16_top instead of snes_core |
| cores/x16/mono/build_mono.tcl | cores/snes/mono/build_mono.tcl | generated by gen_mono.py (X16 large core, one full bitstream) |
| cores/x16/mono/stubs/overlay_stub.v | cores/c64scpu (same file as cores/neogeo/mono/stubs) | copied |
| cores/x16/rtl/trx/x16_sd.v | cores/zxnext/trx/zxn_sd.v (OldMan2525 fork, same author, no upstream code) | SPI bit level rewritten for VERA's spictrl, moved to clk_m |
| tools/check_no_roms.sh | tools/check_no_roms.sh | copied, header and credit unchanged (it holds Apple //e ROM hashes only) |

### 2.1 P65C816 and via6522, vendored through TRX64U-MultiCore 0.2.0

Copied from TRX64U-MultiCore (https://github.com/Jondalar/TRX64U-MultiCore, commit 07729bd583780d64f209d94b502e1a6ef45e1f17 [TODO(user): confirm; no source commit is recorded for these files, 07729bd is the tip of the checked clone, 2026-12-01]) by Alex Damhuis, GPL-3.0-or-later.

| File here (cores/x16/rtl/src/) | Origin | Header terms as written |
|---|---|---|
| s816/s816_*.vhd (7 files) | cores/c64scpu/cpu of TRX64U-MultiCore 0.2.0, itself "own copy of cores/snes/rtl/65C816/*.vhd (MiSTer SNES, GPL-3.0), made by tools/scpu_vendor816.py" (srg320's P65C816) | first line of each file: "T182 step 2: own copy of cores/snes/rtl/65C816/<name>.vhd (MiSTer SNES, GPL-3.0) ... do not edit"; no other licence text in the files |
| via/via6522.v | cores/pet/rtl/src/via6522.v of TRX64U-MultiCore 0.2.0 | Thomas Skibo, "Copyright (C) 2011, Thomas Skibo. All rights reserved." followed by the BSD two-clause conditions as written in the file |

The s816 files are renamed copies (entities and file names changed by the vendoring script), so their hashes differ from MiSTer SNES. Upstream commit of the MiSTer SNES core
(https://github.com/MiSTer-devel/SNES_MiSTer) and of Thomas Skibo's source: TODO(user): not recorded. sha256 of the files as vendored here (pristine upstream hashes: TODO(user)):

| File | sha256 as vendored |
|---|---|
| via/via6522.v | 1e002e7e48890db3f23567cd6b1fb8eaf27121e74957e8acbe52667f2e458e3d |
| s816_addrgen.vhd | 62baa5bd9194d0f9920d1cf64801dc03d4b908b7071c6bb250bcaed5596f5828 |
| s816_addsubbcd.vhd | 2a3adf9d836f7ee42d3195427c22865d92db895165f96ccca5cba5c2c6d35451 |
| s816_alu.vhd | bd245fcd9ab434c1438c1a7c7696f173d4e2cc033a0c0beedf31d9fafc9af908 |
| s816_bcdadder.vhd | e0fae9e9f7a3f65040fa5d233cce659555427aff27df4c38ed6235c2bd5f1391 |
| s816_cpu.vhd | 74875d3cecb0c30be87ae6c5dca65f635604819e8b76df37887eca5aa90c15cb |
| s816_mcode.vhd | cfc261bfaf723bef4563f5288c9c7fb3e555b17e79bb2dfd2e0d8a7a8cfa4642 |
| s816_pkg.vhd | f212dcaccfb56f0baf5c58ab14af9df607134b5fd271908ca5a9c9dfc9e53b98 |

## 3. Written for this project

`cores/x16/rtl/trx/` (except x16_sd.v above), `cores/x16/app/`, `cores/x16/sim/`, `cores/x16/tools/` (gen_mono.py derives from Alex's SNES large core, see section 2), `synth_check.tcl`,
`core_sources.tcl`, `docs/`: OldMan2525; GPL-3.0 (`LICENSE`).
