# shellcheck shell=bash
# The units of x16 (the layout of cores/zxnext/app/tests/units.sh). tests/coreapp/run.sh sources this file at its end, with every variable and function of the shared harness set; the test programs, sources and headers of this folder win over the shared ones for this app (CORE_TESTS, find_src, tpath).
TESTS_X16="$ROOT/cores/x16/app/tests"
own_drv_dir x16 "$T/x16tab" || { echo "coreapp: Commander X16's driver table was not generated" >&2; exit 1; }   # x16_regs.h names the registers through it
X16LIB="$ROOT/cores/x16/app/lib"
# Commander X16 is its own app (cores/x16/app). x16app CMD... builds like zxnextapp, with the core's library, its table and TEST_APP_X16: its units are in the group x16.
INC_X16=(-DTEST_APP_X16=1 -I"$TESTS_X16" -DGOLDEN_DIR=\"$TESTS_X16/golden\" -I"$X16LIB" -I"$T/x16tab/drv")
for i in "${INC[@]}"; do case "$i" in "-I$T/drv"|-DGOLDEN_DIR=*) ;; *) INC_X16+=("$i") ;; esac; done
x16app() { local INC=("${INC_X16[@]}") CORE_TESTS="$TESTS_X16" CA_APP=x16 APPLIB="$X16LIB"; "$@"; }
X16S="x16.cc cbm_prg.cc freeze.cc menuctl.cc picklist.cc filemgr.cc menukeytab.cc menuflows.cc menuvlist.cc lineedit.cc menutree.cc $DRV $BASEL"
x16app run x16 test_x16.cc $X16S
# the units its TOML B (cores/x16/app/sdk.toml) names for the steps 8 and 9 of its lane. The sources are the app's own: x16.cc and the base's (no other core). (the ROM is rom.bin: no romreq unit yet)
X16D="desc_check.cc overlay.cc descrec.cc x16.cc cbm_prg.cc $DRV $BASEL"
X16M="menuctl.cc picklist.cc filemgr.cc menukeytab.cc menuflows.cc menuvlist.cc lineedit.cc menutree.cc libfiles.cc"
RARGS="$T/bundles/desc_own.bin" x16app run x16_desc test_desc.cc $X16D
x16app run x16_hotkeys test_hotkeys.cc $X16D
x16app run x16_keywalk test_keywalk.cc $X16M instfiles.cc instcore.cc $X16D
x16app run x16_uicover test_uicover.cc uiapp.cc $X16M $SVC $X16D
RARGS="$BUN/app" x16app run x16_descgen test_descgen.cc compiled_table.cc libfiles.cc libmenu.cc bundle.cc mediumwait.cc libload.cc libscan.cc instfiles.cc instcore.cc start.cc handover.cc menuctl.cc picklist.cc filemgr.cc menukeytab.cc menuflows.cc menuvlist.cc lineedit.cc menutree.cc freeze.cc $X16D
# the controls of the unit x16 (what each defect would break): the read-back of every 8 KiB slot, the slot's window address, the release of the reset
x16app control x16_verify x16.cc 's/if (memcmp(back, p + k \* X16_SLOT_BYTES, X16_SLOT_BYTES)) {/if (false) {/' test_x16.cc $X16S
x16app control x16_slot x16.cc 's/uint32_t wb = slot \* X16_SLOT_WB;/uint32_t wb = slot;/' test_x16.cc $X16S
x16app control x16_release x16.cc 's/^    s->hold = false;$/    (void)0;/' test_x16.cc $X16S
# the 60 Hz recipe (rix notes/large-core-60hz-menu-recipe.md): Video system writes the core's own register bit, never C64_VIDEOFORMAT
x16app control x16_video x16.cc 's/    c->io->wr(X16_VID, pal ? 0 : 1);/    (void)pal;/' test_x16.cc $X16S
# the X16's rows of the host's ROM table: gen_romreq built as the X16's app, each of its rows in the host's table
t_romreq_x16() {
  local INC=("${INC_X16[@]}") CORE_TESTS="$TESTS_X16" APPLIB="$X16LIB"
  build "$T/gen_romreq_x16" "$TESTS_X16/gen_romreq.cc" $X16D
  "$T/gen_romreq_x16" > "$T/romreq_x16.inc"
  python3 -I - "$T/romreq_x16.inc" "$HA/romreq_table.inc" <<'PY' || { echo "romreq_table.inc is stale: gen_romreq's rows of the Commander X16's app are not (in this order) in host/app/lib/romreq_table.inc" >&2; exit 1; }
import sys
own = [l for l in open(sys.argv[1]) if not l.startswith("//")]
host = iter(l for l in open(sys.argv[2]) if not l.startswith("//"))
sys.exit(0 if all(any(h == r for h in host) for r in own) and own else 1)
PY
  echo "test x16_romreq: PASS"
  return 0
}
if ca_in x16 && ca_unit x16_romreq; then t_romreq_x16; PASS=$((PASS + 1)); fi
