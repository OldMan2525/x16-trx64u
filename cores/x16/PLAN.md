# Commander X16 for TRX64U-MultiCore: the plan

Target: OldMan2525/TRX64U-MultiCore fork of release 0.2.0. This repository is an OVERLAY of that tree: every path here
(`cores/x16/...`, later `coreapp/cores/x16*`) is the path it gets in the fork. Copy it over a checkout of the fork to build.
Later the core moves to Alex's registry; until then it stays here.

Status legend: [ ] open, [~] in progress, [x] done. Owner: **O** = Opus (architecture, integration, board debug),
**S** = Sonnet 5.5 sub-agent (well-specified, bench-checked units). Every S step ends with an iverilog bench that passes
and a commit on its own branch; O reviews and merges.

## 0. Decisions (made 2026-11-28)

| Topic | Decision | Why |
|---|---|---|
| Core class | **LARGE** (flat, `cores/x16/mono/`, `delivery = "cfw"`), modelled on `cores/snes/mono` and `cores/c64scpu/mono` | VERA's 128 KB VRAM alone is 32 RAMB36: over the 40-tile DFX budget |
| id / name | `x16` / "Commander X16" | |
| 65C02 | hoglet67/verilog-6502 `cpu_65c02.v` (Arlet core + Banks/Spittles 65C02 ext., permissive) | Verilog, small, RDY-held, async-memory style |
| 65C816 | `s816_*` VHDL copied from `cores/c64scpu/cpu` (MiSTer P65C816, GPL-3.0), wrapper modelled on `cores/c64scpu/cpu65816_c64scpu.v` | already proven in this project |
| CPU switch | both CPUs instantiated, `cpu_sel` register bit, sampled at reset; mux in `x16_cpu.v`. Setting "CPU: 65C02 / 65C816", WHEN_RESET | X16 board: the 816 is a socket swap, KERNAL detects it |
| Speed | "Speed: 8 MHz / 10 MHz", WHEN_LIVE; NCO clock enable on the machine clock | |
| Video | fvdhoef/vera-module (MIT), VGA path only (composite/modulator dropped), 640x480 RGB444 -> frame writer to DDR2 | |
| VRAM | 128 KB in block RAM (replace iCE40 SPRAM `main_ram.v` with an inferred 4 x 32 KB BRAM, same port behaviour) | VERA timing needs 1-cycle VRAM |
| Main memory | low RAM $0000-$9EFF (40 KB), banked RAM 512 KB ($A000-$BFFF, bank = $0000), ROM 512 KB ($C000-$FFFF, bank = $0001) all in DDR2 behind one cache borrowed from `cores/c64scpu/scpu_cache.v` + `c64scpu_ddrx.v`; CPU held (RDY / enable withheld) on a miss | BRAM is spent on VRAM; c64scpu proves the path |
| FM | jotego/jt51 (GPL-3.0) at 3.579545 MHz enable, $9F40/$9F41 | |
| VIA | Thomas Skibo `via6522.v` (BSD, from `cores/pet`) x2: VIA1 $9F00, VIA2 $9F10 | already in the tree |
| Keyboard/mouse | SMC model: I2C slave $42 on VIA1 PA0 (SDA) / PA1 (SCL); C64U key matrix -> IBM key-number event FIFO (1 byte/event, bit7 = release) | X16 KERNAL reads the keyboard from the SMC over I2C |
| Pads | USB pad service (skill 6d), PAD1/PAD2 words -> SNES-serial shift model on VIA1 PA (latch/clock/data lines as the X16 KERNAL `joystick_scan` expects) | user requirement |
| SD card | v2 (see section 3) | not needed to boot to BASIC |
| Licence | GPL-3.0 overall (jt51, s816); NOTICE lists every upstream commit + sha256 of pristine files (`rtl/SHA256SUMS.pristine`) | |

Clocks: the machine domain `clk_m` = 25 MHz (VERA's native clock; cpu_clk 100 MHz / 4, by MMCM output if one is free in the mono top,
else BUFR divide-4 + BUFG). The CPU, VIAs, jt51 enable, SMC, cache front side all run on `clk_m` with enables, so the CPU<->VERA bus is
synchronous (VERA's `extbus_*` async strobes are replaced by a synchronous port: small patch, `rtl/x16-vera.patch`). CPU enable
8 MHz = 8/25, 10 MHz = 10/25 by a 32-bit phase accumulator (trx-core-glue-patterns "NCO"). VGA timing at 25.000 vs 25.175 MHz gives
59.5 Hz: fine, the picture goes through the DDR2 frame buffer and the host scaler.
Unverified: whether the mono top has a free MMCM output (O checks in step 9).

Memory map (CPU side, 16-bit; the 65C816's bank byte is ignored as on the X16 board, which decodes A0-A15 only):
```
$0000        RAM bank register (write: bank 0..63 for 512 KB; reads back)      -- also RAM
$0001        ROM bank register (0..31)                                         -- also RAM
$0002-$9EFF  low RAM (DDR2 via cache)
$9F00-$9F0F  VIA1   $9F10-$9F1F VIA2   $9F20-$9F3F VERA   $9F40-$9F41 YM2151
$9F42-$9FFF  open bus (expansion; reads $9F, the high address byte, like the board)
$A000-$BFFF  banked RAM: DDR2 base_ram + bank*8K
$C000-$FFFF  ROM: DDR2 base_rom + bank*16K (writes ignored)
```
DDR2 layout (byte offsets in the core's DDR2 region, away from the frame buffer): ROM 0x000000 (512 KB), low RAM 0x080000 (64 KB slot),
banked RAM 0x100000 (2 MB slot, 512 KB used). App loads rom.bin through the ROM aperture with the WBADD slot trick (skill 6b), 64 x 8 KB;
check whether 0.2.0's SNES path (`coreapp/cores/snes.cc`) has a bulk DDR2 loader that is better for 512 KB and reuse it if so.

## 1. Steps to a core that boots to the BASIC prompt

| # | Step | Owner | Bench / proof |
|---|---|---|---|
| 1 | [x] Vendor upstreams into `rtl/src`, sha256 of pristine files, this plan | O | — |
| 2 | [x] `rtl/trx/x16_cpu.v`: common bus wrapper around both CPUs (addr[15:0], dout, din, we, cyc valid, rdy/ce in, irq, nmi, reset, `cpu_sel`); 65C02 = cpu_65c02, 65C816 = s816_cpu (emulation mode after reset, VDA/VPA -> cyc; internal cycles take their slot but are not bus cycles) | S | `sim/tb_x16_cpu.v`: tiny ROM program (LDA/STA/JSR/RTS/BRA/STZ/PHX, an IRQ) run by both CPUs gives the same RAM result; with cpu_sel=1 an XCE/REP sequence runs native mode |
| 3 | [x] `rtl/trx/x16_clk.v`: NCO enables on clk_m: cpu_ce (8 or 10 MHz, `hold` input), via_ce (= cpu_ce: the VIA timers run at PHI2), ym_ce 3.579545 MHz | S | `sim/tb_x16_clk.v`: rates measured over 20 ms within 0.01 %, switch live |
| 4 | [x] `rtl/trx/x16_bus.v`: address decode, bank registers $0000/$0001, I/O select, open bus, read mux, the cache request side (req/addr24/we/wdata, ack -> releases the CPU) | S | `sim/tb_x16_bus.v` with a behavioural DDR2/cache model (copy idea of `cores/snes/sim/ddr2_model.v`): bank switching, ROM write ignored, I/O never goes to the cache |
| 5 | [x] Cache + DDR2: adapt `cores/c64scpu/scpu_cache.v` + `c64scpu_ddrx.v` to x16 (`x16_cache.v`, `x16_ddrx.v`), and the app ROM window (`x16_win.v`: dma_addr remap per skill 6b + WBADD) | S | bench: write via window, read back via CPU path; miss holds CPU; host address behaviour modelled (skill 8 last bullets) |
| 6 | [x] VERA adaptation: synchronous CPU port patch, `main_ram.v` -> BRAM 128 KB, drop composite/modulator/SPI-SD (tie-offs), expose RGB444 + hsync/vsync/de + audio samples (tap before `dacif`) | S | VERA's own `sim/tb.v` ported to iverilog, plus a bench that writes a tile and a palette entry and sees the pixel at the right x,y |
| 7 | [x] `x16_smc.v`: I2C slave ($42: keyboard scancode reg 0x07, mouse 0x21 returns none, reset/power regs accepted), driven from VIA1 PA0/PA1 open-drain model; `x16_keys.v`: C64U key matrix -> PS/2 set-2 make/break FIFO (map table, X16 layout) | S | bench with a bit-banged I2C master doing exactly what the KERNAL's `i2c_read_byte` does (check x16-rom `kernal/drivers/x16/i2c.s`) |
| 8 | [x] `x16_pad.v`: PAD1/PAD2 words (regs 0F4-0F7, skill 6d) -> SNES serial shift registers on the VIA1 joystick lines (check pins in x16-rom `kernal/drivers/x16/joystick.s`) | S | `sim/tb_x16_pad.v` |
| 9 | [x] Machine top `x16_machine.v` + glue: regs block (ID 'X16 ', ctrl: reset, cpu_sel, speed, pause, WBADD; status), pixw frame writer 640x480 (trx-core-glue-patterns "DDR2 frame writer"), audio mix VERA PSG/PCM + jt51 -> 48 kHz | O | `sim/tb_x16.v`: boots a real `rom.bin` (user supplies locally, never committed) to the first VERA writes; then to the screen-clear |
| 10 | [x] Mono build: `cores/x16/mono/` (core.toml, build.sh, build_mono.tcl, top.v diff) derived from `cores/snes/mono` by a generator script; `core_sources.tcl`; OOC synth util report: confirm LUT/BRAM fit (budget: VRAM 32 + VERA ~5 + cache 2 + jt51 1 + host) | O | synth check on the VM |
| 11 | [x] App: `coreapp/cores/x16.cc` + `x16_regs.h`, ROM spec `rom.bin` 512 KB (required), settings CPU / Speed / Pad map, pad tasks, video geometry 640x480 scale 1 centred (x0 640, y0 300) or scale 2 if the scaler allows; registration script per skill 6c (idempotent, tested on a clone of 0.2.0) | S (draft) + O (gates) | tests/coreapp groups |
| 12 | [x] Build on the VM (`build_core.sh x16`), board test, boot-debug order of skill section 8 | user + O | photo of the READY prompt |

Dependencies: 2,3 independent; 4 needs 2's bus; 5 needs 4; 6, 7, 8 independent; 9 needs 2-8; 10 needs 9; 11 can start after 9's regs map.
Parallel S batches: {2, 3, 6} then {4, 7, 8} then {5, 11-draft}.

## 1b. Boot results (2026-11-28, `sim/run_boot.sh rom.bin +maxms=450 +text=1`, user's 256 KB rom.bin, git fbe32a60)
- **65C02: boots to BASIC** in simulation: logo, "**** COMMANDER X16 BASIC V2 ****", "512K HIGH RAM", "38655 BASIC BYTES FREE"
  (~250-450 ms simulated; ~35 min wall per run). KERNAL I2C keyboard polling runs every frame (IRQ alive).
- **VERA firmware warning**: fixed on branch x16-vera2. KERNAL (x16-rom bannex/splash.s) writes VERA_CTRL=$7E (DC_SEL=63) and reads
  $9F29='V', $9F2A (major, nonzero = OK), else $9F2B>=3 minor and $9F2C != 3. Vendored X16Community/vera-module @ 6e8bea68
  (VERA firmware 48.0.1, MIT) replaces fvdhoef fa40dbee; vera_x16 re-derived (x16-vera.patch regenerated, same ports).
  New in that firmware: addr_data.v (VERA FX), mult_accum.v (iCE40 SB_MAC16 -> rtl/vera/mult_accum.v, bit-exact behavioural model
  from yosys cells_sim), main_ram nibble write enables (rtl/vera/main_ram_bram.v, 8 x 32Kx4 lanes), 16-bit psg/pcm audio
  (audio_x16 takes mix17[16:1]). tb_vera checks the version bytes. FX multiplier/accumulate is only bench-checked for the
  version, not functionally (no FX test yet). 
  **Boot bench with the new VERA** (65C02, +maxms=450, same ROM): banner "COMMANDER X16 BASIC V2 / 512K HIGH RAM / 38655 BASIC BYTES
  FREE" and NO deprecated-firmware warning (the KERNAL then goes on to autoboot: it calls LISTEN ($FFB1) instead of printing the
  warning). palette_ram.mem now loads in the boot bench (defparam in tb_x16_boot.v). **New finding:** right after that (~255 ms) the
  SD-card init in ROM bank 3 is interrupted by a VSYNC IRQ; the core reads the IRQ vector $FFFE from the current ROM bank (bank 3 =
  $AA fill) and the CPU runs off. The newer KERNAL assumes hardware VPB support (README: "hardware sets the ROM bank to 0
  immediately before reading a ROM vector", NMI is trampolined). x16_bus needs: force romb=0 for vector pulls ($FFFA-$FFFF reads
  right after the 3 interrupt pushes; hoglet 65C02 has no VPB pin, the s816 core has VPB). This is also the likely cause of the
  65C816 crash below (IRQ at splash time in bank 12). Trace aid: tb_x16_boot +tr0=<us> +tr1=<us>.
- **65C816 crash: root cause found (VPB).** Trace (`sim/tb_x16_boot.v +trace_from/+detect_from/+dbg_from`): at cycle 5004990 (~200 ms) the
  816 fetches `STA $0107,X` at $FA9D (jsrfar in ROM bank 12 = BANNEX, called from BASIC's splash/CHROUT), an IRQ is taken before the
  operand fetch (legal), pushes PC/P, then reads the vector at $FFFE/$FFFF **from the current ROM bank 12**, whose vector bytes are
  the `$AA` fill -> PC=$AAAA, BRK. The real X16 glue forces ROM bank 0 during vector pulls (VPB; x16-rom README: "sets the hardware
  ROM bank to 0 immediately before reading a ROM vector"; R44+ requires it). Fix (verified against x16-emulator `vp6502()` = `memory_set_rom_bank(0)`: the bank stays 0 after the pull, while zp $01 still reads the old value, and the 816 IRQ entry `__irq_65c816_first` lives in ROM bank 0 at $F80A): `x16_cpu` outputs `vpb_n` (816: VPB pin; 65C02, which
  the vendored core has no pin for: read of $FFFA-$FFFF), `x16_bus` maps ROM bank 0 for the pull, then clears the hardware `romb`; reads of $0001 return a shadow (`romb_sh`, last written value). Both CPUs now reach the BASIC banner at 450 ms in sim (cpu_sel=1 and 0; the 65C02 had the same latent bug, seen at ~255 ms with the new VERA firmware). The 65C02 only survived because its
  IRQs so far hit bank 0 / luck: it had the same latent bug.

- **2026-11-28, main @ merge of x16-vera2 + x16-816fix: BOTH CPUs boot to `READY.`** (`run_boot.sh +maxms=600 +text=1`, user's rom.bin):
  banner, 512K HIGH RAM, 38655 BASIC BYTES FREE, READY. - no VERA warning, no crash past the SD-card autoboot attempt.
  Next: step 10 synth check on the VM (BRAM fit), then step 12.

- **2026-11-29: first full build** on the VM: `x16-9cb42029.cor` (3,457,851 bytes), core WNS +0.019 ns (tight), 27 min. Board test next.

- **2026-11-29: ON THE BOARD** (C64U, release 0.2.0 fork): boots to READY on 65C02 and 65C816 at 8 and 10 MHz, colours right. Bugs: keyboard sends PS/2 set-2 bytes but the KERNAL wants IBM key numbers (bit 7 = up) -> branch x16-keys; quiet hum at idle (58.7 Hz + comb ~17.4 Hz apart near 1 kHz) -> branch x16-audio.

- 2026-11-29 board: FM and PSG notes correct and at the same pitch (the sim "octave low" was a bench error). Hum persists after FMINIT/PSGINIT -> temporary audio diagnostic port $9F60-$9F6F (x16_adiag.v; remove once solved). Menu keys leaked: CTRL b3 PAUSED never confirmed the app's freeze -> fixed (8c838f9). Shift Lock lag/misses also on the Atari ST core: open.

- 2026-11-29 board, build 8c838f9: **hum gone** - root cause was the jt51 shift registers not flushed by a too-short reset (fix: ym_rst stretched to >= 2048 clk, eedb53a); the earlier board build predated it. The $9F60 audio diagnostic port (x16_adiag.v, in baea5de) is no longer needed: remove before a release. Keyboard legends mostly right.

- 2026-11-29 board, build d602c35: **keyboard complete** (all legends incl. C= graphics; only C=+SHIFT toggles case), **menu keys no longer leak**, **SHIFT LOCK instant**: the host app's hotkey poll (menukeys.cc) pulses BLING lock_off; 20 ms left-SHIFT release filter in x16_top. Audio diag port test: ^G bell comes from VERA (muted by $9F60 = 1/4/8, not by 2). Next: SD card (section 2). Later fine tuning: X16-only keys (e.g. on unused shifted / C= combos), possibly as menu hotkeys.

- 2026-11-29 board, build d66ef1f6 (main 9f61eeb): **SD card works** - DOS"$ directory, CD, SAVE/LOAD/RUN on a 256 MB FAT32 image, Attack of the PETSCII Robots runs. WNS +0.187 ns. A 2.88 MB image showed 0 KB / 2047 GB free and the file was not found: expected, the X16 DOS supports FAT32 only and a 2.88 MB volume cannot be FAT32 (FAT12) - not a core bug.

- 2026-11-29 board (effacd8): Reset, "Mount SD image and reset" and the reset hotkey all restart to READY (x16_init no longer cleared the ROM-loaded flag).

- 2026-12-03 board, build x16-cbd1bf66 (TRX x16-0.2.1, overlay host-0.2.1 9029b1c), WNS +0.079 ns: **real 1541 on device 9 works** (C64U IEC port via host iec_bus; the X16 DOS keeps device 8 for the SD card), **USB mouse works** (MOUSE 1, MX/MY/MB), **RUN/STOP stops BASIC** (sends Pause/Break; Ctrl+C also works). Open: joystick start-up lag in PETSCII Robots (already in 0.2.0, left for testers); a virtual 1541 for D64 images would need a drive emulation and more BRAM.

## 2. After it boots (v1.1)
- [~] **SD card** (branch x16-sd, 2026-11-29; sim-verified, not yet on the board). Design: VERA's SPI pins go to a gateware SDHC card in SPI mode,
  `x16_sd.v` (borrowed from `cores/zxnext/trx/zxn_sd.v`: CMD0/1/8/9/10/12/13/16/17/18/24/25/55/58/59, ACMD41; the KERNAL uses only CMD0, 8, 55/41, 58, 17, 24).
  The card serves the APP's blocks: each read/write posts a request to a mailbox and the machine is HELD (`hold` into x16_clk, like the menu pause; the
  hold needs 8 polled bytes, gives up after 2^28 clk_m = 10.7 s) until the app answers; the KERNAL then finds its token at the first poll.
  - Registers (cpu_clk window, `x16_regs`, same semantics as the Next's): 00C FEAT b0 = 1 (size in 512 byte sectors); 180 SD_MOUNT b0 (RW, the app);
    184-187 SD_SIZE sectors LE (RW, the app); 1A0 MBOX_STATUS (R: b0 pending, b1 write, b2 unit 0, b7:4 tag); 1A4-1A7 MBOX_LBA (R, LE);
    1A8 MBOX_DONE (W: answers when b7:4 = the pending tag; the tag is compared in clk_m against the live tag, so a late answer to a given-up request is dropped).
    CDC: mount/size = two agreeing samples into clk_m; status/LBA = three-sample filter into cpu_clk; DONE = toggle + tag, 3-FF in clk_m.
  - Staging sector: byte 0x380000 of the core's DDR2 region = `X16_BASE` (0x01000000) + 0x380000, i.e. DDR2 window offset 0x380000 for the app (same window as the
    frame buffer at 0x900000). Free: ROM 0..0x7FFFF, low RAM 0x80000..0x8FFFF, banked RAM 0x100000..0x17FFFF (slot to 0x2FFFFF), FB 0x900000+.
    Read request: app writes the 512 bytes there, then DONE. Write request (mb_wr = 1): the card has put the block there before the request is announced.
  - DDR2 port sharing: no new port. `x16_ddrx` (owner of the host's c_* port) got a THIRD job after the cache's write buffer and line fetch: one UNCACHED 16 byte
    line read or full write (`sd_req_*`/`sd_done_tgl`/`sd_rdata`, toggle handshakes as the cache's). `x16_sdmv` runs 32 such lines per block (the app writes the sector
    straight into DDR2, so nothing may come from `x16_cache`; the CPU never touches 0x380000). The CPU/cache path is untouched (an extra idle-state branch only).
  - SPI timing (rtl/src/vera/spi/spictrl.v, mode 0, MOSI changes at the SCK fall): SCK is a clk_m register; fast = clk/2 (12.5 MHz, high 1 clk, low 1 clk),
    slow = an edge every 32nd clk of a free-running divider (390 kHz, first edge up to 32 clk after the start). MISO is sampled AT the rising edge (the value of the
    clock before). The card therefore drives MISO combinationally from (bit index, byte): the index advances one clock after each rise, so the next bit is valid a
    whole clock before it is sampled; the next byte's first bit comes from `txn`, set by the byte decision 2 clk after the 8th rise (earliest next sample: 3 clk).
  - Not done: CRC7 of responses and CRC16 of host blocks are not checked; no SD write-protect/removal; one unit.
  - Results (2026-11-29, 65C02, 8-10 MHz, user's rom.bin): all benches pass (cpu, bus, regs, top, smc, audio, vera, mem, clk, sd; tb_x16_sd also with +badtag=1, +ag=17,
    +gap=1/5; with the tag check removed +badtag=1 FAILS, so the bench does test it). Boot with the 64 MB FAT32 image (`mk_sdimg.py`, AUTOBOOT.X16 = `10 PRINT "SD OK"`):
    the KERNAL inits the card, reads MBR (lba 0), the boot sector (2048), FAT (2049) and root dir/file (4066, 4067) = 5 mailbox reads, autoboots, **"SD OK" then READY. at 280 ms**
    simulated (no card: the SD init timeouts make READY later); the machine was held 655 clk_m in total (the bench app answers within 20 us).
  - Resources (estimate, no synthesis here): +1 RAMB18 (512 x 8 buffer), about +900 FF (five 128 bit line registers: sd_rdata, wd, sdmv wdata/req data, ddrx sd_rdata) and
    +800-1000 LUT (16 byte write enables, 16:1 byte muxes, the card FSM): < 1 % of the part. Core WNS was +0.019 ns: the new crossings are unconstrained async groups like the others.
  - Open: app side (coreapp x16.cc: SD_MOUNT/SD_SIZE, mailbox service through sectors.h, stage_off 0x380000, feat_sectors = bit 0 of 00C); board test; CMD18/25 are only bench-tested
    (the KERNAL uses single blocks); 65C816 boot with a card not run (the SD logic is CPU independent).
  - Benches: `sim/run_sd.sh` (tb_x16_sd: VERA spictrl driven like fat32/sdcard.s, init in slow mode, CMD17 slow/fast autotx, CMD24 + read-back, CMD18+CMD12, CMD25 + stop
    token, `+badtag=1` tag check, `+ag=` autotx spacing, `+gap=`); `run_boot.sh ... +sd=img +sdstop=1` with `sim/mk_sdimg.py` (64 MB FAT32 image, AUTOBOOT.X16 =
    `10 PRINT "SD OK"`); `sim/run_all.sh` runs every bench but the boot. App model: `sim/sd_app.v`.
- [ ] RTC/NVRAM ($6F on I2C, MCP7940N model) with the host's clock if the app exposes one.
- [ ] Banked RAM size setting 512 KB / 1 MB / 2 MB.
- [ ] Rockwell/WDC bit instructions (RMB/SMB/BBR/BBS) and WAI/STP in the 65C02 (the real X16 ships a WDC 65C02S); the ROM avoids them, some
  programs do not. Patch the hoglet core or swap CPUs; bench against the 65C02 test suite (Klaus Dormann 65C02 extended opcodes test).
- [ ] PS/2 mouse via the SMC from a USB mouse if the host offers one.

## 3. Later: a fast mode (NOT now; only once the core runs)
- [~] EXPERIMENTAL 20 MHz (branch x16-20mhz, sim only, not yet built): CTRL speed code {b7,b2} 2 = 20 MHz enables. x16_bus reworked: same-clock ce for
  bank regs, ZP+stack RAM ($0002-$01FF, distributed RAM, DDR2 copy unused), L0 line-buffer hits (4 x 16 B, filled from x16_cache), posted writes; read miss ce on
  mem_ack (3 clk_m for a cache hit); I/O unchanged (2 clk_m, one strobe). IEC lines low (+1 ms) force 8 MHz. Effective MHz (sim/run_perf.sh, 65C02): old bus
  3.4 / 4.1 / 4.2 (8 / 10 / 20 raw); new bus 7.5 / 9.6 / 16.6. Menu label "Fast (~18 MHz)". Real KERNAL boots to READY at 20 MHz on both CPUs (~180 ms vs ~550 ms).
  Caveats: VERA bus timing (stays synchronous, fine), VIA timers must keep PHI2 = CPU rate (software timing depends on it), DDR2 miss
  rate goes up. Menu word rule (skill 6c): the setting must NOT be called "Turbo" (forbidden by desc_check) - use "Fast" / speed values.
- [ ] Possibly a faster 65C816 option borrowing the SuperCPU 20 MHz rate accumulator (`cores/c64scpu/scpu_mem.v`).

## 4. Risks / unverified (to check on the first run)
- BRAM budget of a flat build with 32 tiles of VRAM: confirm in step 10 before all glue is final. Fallback: VRAM 64 KB + a 64 KB DDR2-backed
  half (most software uses < 64 KB VRAM) or drop the host overlay as c64scpu does (stub, -3.5 tiles).
- KERNAL I2C timing against the SMC model (the real SMC clock-stretches).
- VERA's `extbus` patch: read data latency must fit a CPU cycle at 10 MHz (2.5 clk_m cycles): reads use the registered rddata at the
  start of the cycle; check against VERA sim.
- 65C816 in the X16 KERNAL: emulation mode only until software switches; vectors at $FFE4.. come from ROM bank 0.

## Virtual 1541 (issue #5, branch x16-vdrive)
- Gateware: layer2_x16.v (generated, tools/gen_mono.py edit_drive) carries Gideon's drive_l2 as cores/vc20 does (register stage on drv_io, drive_leds_map, iec_bus drv side = the drive); mono/build_mono.tcl reads cores/c1541/drive_leds_map.v. The host (mono/host: gideon_vhdl.tcl, iec_bus.v, top.v with the drv_* / snoop / drv_io / gcr_io routing and DDR2 port) already had everything: nothing to change there. The Gideon via6522 clash is untouched (x16_via6522 rename).
- gen_mono.py: mono/host is the hand-kept 0.2.1 copy, so it is left alone unless --host is given (before, --check failed on host/top.v).
- App (coreapp/cores/x16.cc): caps iec + drive_a, optional 1541 ROM, the library's settings (Drive On/Off = DR_POWER: drive_l2 releases CLK/DATA when off, so real drives work alone; Drive Bus ID default 9, 8..11; Extra RAM; swap delay; LED), tasks, media Drive A, .d64/.g64/.rom actions, cbm1541_service in x16.service. Run Disk / Mount & Run need a type_op: x16.type_script only reports that typing is not available yet (T206 test_desc demands one).
- Cost estimate (no synthesis here): +1 RAMB18 (floppy_param_mem; the drive's RAM/ROM/GCR tracks are in the DDR2, drive_mem's 32-line cache is LUT RAM), about +2,000 LUT, +1,400 FF. Check with synth_check_drive.tcl before the flat build.

## Run PRG (issue #7, branch x16-runprg)
Menu: Library -> `.prg` / `.p00`: **Run PRG** (reset, wait for READY, place the program, type `RUN` or `SYS <addr>`) and **Load PRG (no reset, no start)**; `run_op = x16.run_prg`
(Mount & Run of a PRG inside a .d64 reads the file from the image and uses it); `type_op = x16.type_script` is real now (Run Disk / Mount & Run: the library's text
`LOAD"*",<id>,1` / `RUN` typed after READY). A "Program" media row shows the last program.
- **Gateware (minimal).** `WBADD` (0A4/0A5) is 14 bit (was 11): the window address `WBADD * 256 + offset` now reaches the whole 4 MiB below the frame buffer, so the same
  window that loads the ROM reaches low RAM (`0x080000 + cpu addr`: WBADD 0x800 + a/256) and banked RAM (`0x100000 + bank * 8 KiB`: WBADD 0x1000 + bank * 0x20, up to bank 255).
  Those go through `x16_cache` (window writes update the line and pulse `inval`, which clears the bus's L0 line buffers), so the CPU sees them at once, machine running or held.
  Zero page and stack ($0002-$01FF) are not in DDR2 on this line (`zpm` in `x16_bus`): `x16_win` sends a window access whose sum lies in 0x080002-0x0801FF to a new `z_*` port
  (same req/ack protocol), `x16_bus` serves it: ack in the first clock the CPU does not write zero page itself (the write takes the single zpm write port then), read data from
  a second copy of the array (`zpm2`, same writes) so the CPU's read port is never disturbed. All in clk_m (the window already is); nothing new crosses a clock. Stock behaviour with
  the window unused is unchanged (benches). `x16_top` ports unchanged, so `layer2_x16.v` / `gen_mono.py` need no regeneration. Cost: one more 512 x 8 distributed RAM (~64 LUT).
- **App (x16.cc).** Own small job, not `cbm_run`: its READY test reads a C64 screen or keyboard buffer, which the X16 has neither in reach (VERA's screen is not readable). Reuses
  `cbm_prg_relink` and `cbm_key_for` (library, 0.2.0 = 0.2.1 identical) and `CoreIo::matrix_keys` (the T206 method of c64scpu). BASIC file = load address $0801: relinked to TXTTAB
  (zero page $DF, through the window's zp port; $0801 if it reads implausible), VARTAB/ARYTAB/STREND ($03E1/3/5, x16-rom `basic/declare.s`, `.assert VARTAB = $03E1`) set behind it,
  `RUN` typed. Other files go to their header address (>= $0400, end <= $9EFF) and get `SYS<decimal>`. Larger / banked-RAM files are refused before the machine is touched.
  Placement is read back and compared. WBADD is put back to 0 afterwards.
- **READY (documented choice).** Not detectable from the screen. After a reset: at least 2.0 s of machine run time (menu gaps not counted), then TXTTAB (zp) plausible and VARTAB != 0 (BASIC's
  cold start ran), then 1.2 s more (the KERNAL's attempt to load AUTOBOOT.X16 from the SD card), then place + type. No READY within 12 s more: the job is dropped with a notice, nothing is typed.
- **Typing.** Key down 80 ms, up 80 ms (KERNAL scans at 60 Hz), L SHIFT 50 ms ahead of a shifted key; `|` separators of the library's pieces dropped (the X16 keyboard buffer is not the limit
  here). A line that starts with `LOAD` waits for BASIC's VARTAB to move (BASIC sets it when the load ends, `basic/code26.s` cld65/cld70), at most 240 s, then 0.6 s, before the next line
  (`RUN`); other lines wait 0.6 s. Device number = what the host gives (Drive Bus ID, default 9: the 1541; 8 is the SD card).
- **Tested in the workspace (no board, no ROM).** iverilog: new `sim/tb_x16_wram.v` (`run_wram.sh`, part of `run_all.sh`): real cpu + clk + bus + win + cache + ddrx + DDR2 model, the program is loaded
  into ROM through the window and the CPU runs it; the app writes low RAM / zero page / banked RAM (bank 0, 3, 63, 255 with 2 MB) while it loops, the CPU echoes what it read, the app reads
  the echo back through the window; random zp/low RAM writes read back; the CPU's own zp counter keeps counting under app zp traffic; zero page never reaches DDR2; ROM window still works
  running. Passes for 65C02 and 65C816, speed 0 and 2; negative controls: without the `inval` handling and without the app's zpm write the bench FAILS. All other benches in `run_all.sh`
  stay green (regs bench extended to 14 bit). App: `tests/coreapp` x16 group (test_x16: model of the window with 4 MiB, key log decoded back to text: Run PRG BASIC with relink to a
  different TXTTAB and pointers, SYS for machine code, no key before READY, READY never reached, refusals, Load PRG, typed LOAD/RUN with the VARTAB wait) and `desc_check`/golden (`menu_x16.txt` regenerated).
- **Must be tested on the board.** (1) READY timing: the 2.0 + 1.2 s margins (SD present / absent, 1541 on, Fast speed); (2) that a BASIC PRG placed through the window runs
  (RUN finds it: zp TXTTAB at $DF is right for this ROM, the log line `TXTTAB reads $...` shows a fallback if not) and an ML PRG via SYS; (3) the typed keys arrive intact (shifted `"`, `*`, `,`
  and digits through x16_keys; if a character drops, lengthen `X16_KEY_HOLD_MS` / `GAP`); (4) Run Disk / Mount & Run with the 1541 on device 9 (LOAD waits for VARTAB); (5) the zero-page window
  port in the real machine (the new combinational ack path: timing report at the next build, WNS was +0.079 ns on the 0.2.1 line).
- **Not done / limits.** No banked-RAM or VRAM loading of files (the window could reach banked RAM, the job does not use it); Load PRG while a program runs is the user's business; the
  typed LOAD wait relies on VARTAB changing (a load of a file that leaves VARTAB as it was waits the full 240 s limit).

## VERA access pacing (branch x16-vera-pace, 2026-12-07)
Report: DDT's mandelbr8 (X16 build) draws cleanly at 8 MHz, but at 10 MHz and Fast (v0.2.1.1: real 10 / ~18 MHz, before ~5 MHz effective) stray pixels / dashes
appear, also in the black border. Hypothesis: the CPU's VERA accesses now come closer together than on a real X16 (>= 3 CPU cycles = 375 ns) and VERA's internal
sequence (increment, ib write, fetch-ahead into DATA0/1) has not finished. **Result: this could NOT be reproduced in simulation; no RTL fix was made.**
- What VERA does after a CPU access (rtl/src/vera addr_data.v / vram_if.v, deterministic, clk_m): write of ADDR/DATA at clk M (`wr` strobe) -> address incremented and
  `fetch_ahead` registered at M+1 -> ib write at M+1 (`ib_do_access`) -> ib fetch-ahead read at M+2 (if0 = highest priority on the VRAM port, never starved or
  overwritten: a second access at M+2 or later only sets up the ib_* registers for M+3) -> DATA0/1 holds the new byte from M+4. So: VRAM writes are right at any
  spacing >= 2 clk, a DATA read returns the right byte from spacing 3 on (a `rd` strobe at M+3 or earlier gets the previous prefetch), and the layer fetches
  starve only when the CPU takes 2 of every 3 slots (picture corrupt at spacing 3, clean at 4). One latent oddity (`save_result_port_r <= fetch_ahead_port_r` takes the
  port of the NEWEST access, so a read of the other port 1 clk after an access would save into the wrong DATA register) needs spacing 1: unreachable.
- What the CPU + x16_bus can produce (measured by the bench, 65C02 and 65C816): strobe-to-strobe on DATA/ADDR >= 4 clk (write -> read), >= 5 (write -> write) at Fast;
  only read-modify-write instructions on a VERA register (INC/ASL/DEC abs: R, R, W on consecutive cycles) give 2-3 clk, and a real X16 has the same.
  So the access spacing at 10 MHz / Fast stays inside VERA's margin (spacing >= 4 clk).
- Benches (all pass): `sim/run_vstress.sh` (tb_x16_vstress: real CPU + x16_clk/bus/cache/DDR2 model + vera_x16 at speeds 0/1/2 on both CPUs; seeded random program in
  mandelbr8's style: long STA/STY DATA0 runs, STA ADDR_L/M/H then DATA0 at once, DATA0 reads, `STA DATA0; LDA ADDR_L; LDY DATA0; STA ADDR_L` (mandelbr8 l.2222),
  ADDR readbacks, DCSEL/ADDRSEL switches, ADDR0 + ADDR1, palette/sprite-attribute area writes, RAM copy loops, (zp),Y, banked RAM, stack, JSR/RTS, ALU/RMW on RAM,
  self-modifying code (+ram=1), random IRQs whose handler saves/restores CTRL and both ADDRs like the KERNAL, layers on so the renderers compete for VRAM. Checks:
  every VERA register read and all 128 KB VRAM against an ideal VERA model fed by the CPU's own strobes, every RAM/banked-RAM/ROM read the CPU gets against a RAM
  model, and one RAM + VRAM hash that must be identical at all 6 speed/CPU combinations); `sim/run_vgap.sh` (tb_vera_gap: spacing 2..8 clk direct drive, table above);
  `sim/run_vvid.sh` (tb_vera_vid, ~100 s, not in run_all: picture intact while DATA0 is written non-stop, +g=3 fails, +g=4.. passes). run_vstress/run_vgap are in run_all.sh.
  Also run over seeds 1-6, +ram=0/1, +cpu_sel=0/1, speeds 1/2 with no failure (80 runs).
- Not VERA, candidates for the board symptom ("also in the black border" cannot come from wrong VRAM writes; it points at the display path): the frame writer x16_pixw
  writes each line to the host's e_ DDR2 port with a 2-line buffer and counts `overruns` (FB_OVERRUNS, app regs 0C2-0C3); when the host's DDR2 arbitration lets the
  Fast CPU's c_ traffic delay e_ writes by more than ~1 line (32 us) lines are dropped / mixed, which looks like dashes anywhere in the picture. The bench cannot see
  this (separate DDR2 models, no host arbiter). Other candidates: DDR2 refresh/latency effects on the CPU path that the model's fixed random latency does not hit.
- **Board test (one build tests both hypotheses, no rebuild)** (branches x16-vera-pace, x16-runprg). Run-time switches in the app (tab X16 / Home):
  - Setting **VERA pacing: Off | On** (default Off, live) = register OPT 0A2 b0 (x16_regs.v; CTRL has no free bit) -> 2 flops into clk_m -> `x16_bus` `vpace_en`. On: every CPU
    access to $9F20-$9F3F waits until 12 clk_m (a real 8 MHz X16's STA abs spacing) have passed since the previous one (5-bit down counter, reload 12 at each VERA start);
    only VERA accesses wait. Off: identical to the release (`vcnt` never loads).
  - Task **Show frame stats** (Home, next to Reset): notice "Frame writer overruns: N (16 bit counter, wraps at 65536; since the core was loaded). Pacing of VERA accesses: off|on."
    N = FB_OVERRUNS (0C2-0C3) of x16_pixw: lines still on the way to the DDR2 when the next one was complete (dropped / mixed lines = dashes).
  - Procedure: load mandelbr8; for speed in {10 MHz, Fast}: (1) Show frame stats, note N0; (2) pacing Off, run mandelbr8 until the strays show, Show frame stats (N1), look at the
    picture; (3) pacing On (live, no reset), same run, Show frame stats (N2), look. Reading: N grows with speed and pacing On changes nothing -> frame writer / DDR2 contention
    (not VERA; next: bigger line buffer / stall the CPU when `quiet` is low). N stays put and pacing On removes the strays -> VERA access spacing (then try the spacing:
    `VPACE` parameter 8 / 6 / 5 in x16_bus and find the smallest that is clean). Neither -> the cause is elsewhere (CPU/bus under real DDR2 latency).
  - Cost of pacing On in simulation: VERA-heavy stress program (~1 VERA access per 25 clk) +0.4 % cycles at 8 MHz, +5.6 % at 10 MHz, +32 % at Fast; `run_perf.sh` BASIC-like loop
    7.52 / 9.60 / 16.63 MHz off, 7.52 / 9.60 / 16.61 on. Benches: `run_vstress.sh` passes at speeds 0-2 on both CPUs with pacing off and on (`PARAMS=-Ptb_x16_vstress.VPACE_P=1`);
    tb_x16_regs covers OPT (default, cross, read back).
