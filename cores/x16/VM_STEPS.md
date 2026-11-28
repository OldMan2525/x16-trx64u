# Commander X16, large (flat) build: steps on the VM

Every command is copy/paste. One Vivado run at a time: before step 3 or 4 run
`docker ps --format '{{.Image}} {{.Status}}' | grep vivado || echo 'no Vivado running'`.

## 1. Put the overlay into the fork checkout (new branch)

```
cd ~ && rm -rf ~/x16-trx64u && git clone -b x16-mono git@github.com:OldMan2525/x16-trx64u.git ~/x16-trx64u
cd ~/TRX64U-MultiCore && git status --short | head -3 && git checkout -b x16-core
rsync -a --delete ~/x16-trx64u/cores/x16/ ~/TRX64U-MultiCore/cores/x16/
git add -A cores/x16 && git -c user.name=OldMan2525 -c user.email=noreply@users.noreply.github.com commit -q -m "x16: Commander X16 large core (mono build, overlay import)"
git log --oneline | head -1 && git status --short | wc -l
```
Expected: the last command prints `0` (build_core.sh refuses untracked files). `git status --short | head -3` before the checkout should print nothing.
`ls ~/TRX64U-MultiCore/cores/x16/rtl/src/vera/palette_ram.mem cores/snes/mono/host/top.v` must both exist (the copy of the SNES host files is regenerated from the fork's SNES core).

Check that the generated glue still equals what the fork's SNES core would produce (the files in the overlay were made from the same 0.2.0 tree):
```
cd ~/TRX64U-MultiCore && python3 cores/x16/tools/gen_mono.py --check
```
Expected: `gen_mono --check: identical`. If it prints `differs`, paste the line; do not rebuild.

## 2. Optional: the benches (iverilog, about 4 minutes)
```
cd ~/TRX64U-MultiCore/cores/x16/sim && sh run_top.sh
```
Expected last line `TB_X16_TOP PASS`.

## 3. Synthesis check of x16_top (about 5 to 10 minutes)
```
cd ~/TRX64U-MultiCore && time docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v ~/TRX64U-MultiCore:/w -w /w/host vivado-env:2024.1 vivado -mode batch -nojournal -nolog -source /w/cores/x16/synth_check.tcl 2>&1 | grep -E "ERROR|CRITICAL|=== |Finished Synth" | tee ~/x16-synth.txt
rm -rf ~/TRX64U-MultiCore/x16-synth-out
```
Paste back `~/x16-synth.txt` (`cat ~/x16-synth.txt`): the lines `=== Slice LUTs`, `Slice Registers`, `Block RAM Tile`, `RAMB36`, `RAMB18`, `DSPs` and the hierarchical table, plus every ERROR / CRITICAL line.
Expected: about 32 RAMB36 for VERA's VRAM, in total about 40 to 45 RAMB36-equivalents; the host adds about 20. The flat device has 75.
(The synth removes `x16-synth-out`; the `rm` keeps the checkout clean.)

## 4. The flat bitstream (about 30 minutes, tmux)
```
tmux new -s build
cd ~/TRX64U-MultiCore && docker run --rm --name x16-mono -v ~/TRX64U-MultiCore:/src -w /src vivado-env:2024.1 nice -n 15 timeout 3h cores/x16/mono/build.sh --stop route 2>&1 | tee ~/x16-mono.log | grep -E "ERROR|CRITICAL|=== |WNS|timing failed|no bitstream"
```
Output: `~/TRX64U-MultiCore/host/build_mono_x16/x16_mono.bit`, `timing.rpt`, `utilization.rpt`, `utilization_hier.rpt`, `route_status.rpt`, `vivado.log`. The bitstream alone, without the application.
Paste back: the `WNS` line, then
```
cd ~/TRX64U-MultiCore/host/build_mono_x16 && grep -E "Slice LUTs|Block RAM Tile|RAMB36|RAMB18|DSPs" utilization.rpt && sed -n 1,12p route_status.rpt && ls -l x16_mono.bit
```

## 5. The complete .cor (needs step 11, the app descriptor `coreapp/cores/x16.cc`, merged in the checkout)
```
cd ~/TRX64U-MultiCore && time build_core.sh x16 2>&1 | tail -25
ls -l ~/trx64-artifacts/x16-*.cor ~/trx64-artifacts/x16-*.sha256
```
The artifact lands in `~/trx64-artifacts/x16-<sha8>.cor` (+ `.sha256`); copy it to the C64U stick as for the other cores. Without the registered app descriptor this step stops at the application image; the bitstream of step 4 is then the result to paste back.

## 6. Clean up
```
rm -rf ~/TRX64U-MultiCore/host/build_mono_x16 ~/x16-trx64u
```
