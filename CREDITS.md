# Credits

Third-party sources are listed with exact upstream commits in `cores/x16/rtl/NOTICE`
(pristine copies, sha256 in `cores/x16/rtl/SHA256SUMS.pristine`; changes are only made by patch files).

## Upstream projects (cores/x16/rtl/src)
- **verilog-6502** (hoglet67, `ef2cc5ab`): 65C02 core by Arlet Ottens; 65C02 extensions by David Banks
  and Ed Spittles. Permissive notice in the file headers.
- **vera-module** (X16Community / Frank van den Hoef), `6e8bea68`, VERA firmware v48.0.1: MIT,
  see `cores/x16/rtl/src/vera/LICENSE`.
- **jt51** (Jotego), `2ca6601e`: YM2151, GPL-3.0, see `cores/x16/rtl/src/jt51/LICENSE`.
- **P65C816** (MiSTer SNES core by srg320), as copied in TRX64U-MultiCore 0.2.0 `cores/c64scpu/cpu`: GPL-3.0.
- **via6522.v** (Thomas Skibo), as copied in TRX64U-MultiCore 0.2.0 `cores/pet`: BSD-2-Clause.
- **hdmi encoder** under `cores/x16/mono/host/hdmi_enc` (MIT / Apache-2.0, see `LICENSE-MIT`, `LICENSE-APACHE` there).

## TRX64U-MultiCore host files (Alex / Jondalar)
The files under `cores/x16/mono/host/` are copies of the host shell of
[TRX64U-MultiCore](https://github.com/jondalar/TRX64U-MultiCore) by Alex (Jondalar), taken via
`cores/snes/mono/host` of the 0.2.0 line (see `cores/x16/mono/host/FROM`). They stay under that project's licence (GPL-3.0-or-later), with headers unchanged. Credit: "Copied from TRX64U-MultiCore
(https://github.com/Jondalar/TRX64U-MultiCore, commit aa45528c2, as recorded in `FROM`; TODO(user): confirm the commit) by Alex Damhuis, GPL-3.0-or-later."
See `PROVENANCE.md` and `NOTICE`.
Small edits to the copies are listed in `FROM`.

## This repository
- X16 glue (`cores/x16/rtl/trx`: DDR2 line cache, bus, CPU switch, frame writer, SMC/keyboard model, SD card, pads,
  register block), core app `coreapp/cores/x16.cc`, tools and benches: OldMan2525, with Claude (Anthropic) as
  coding assistant. `x16_sd.v` derives from the author's own `zxn_sd.v` in the TRX64U-MultiCore fork.

## Licence
GPL-3.0 for the project (see `LICENSE`); permissive parts keep their own notices.
