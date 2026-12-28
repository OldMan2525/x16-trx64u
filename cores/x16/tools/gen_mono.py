#!/usr/bin/env python3
"""Derive the X16 LARGE-core glue from the fork's SNES large core (cores/snes/mono, the model, step 10 of cores/x16/PLAN.md), for TRX64U-MultiCore v0.3.10.

  python3 cores/x16/tools/gen_mono.py [--ref <TRX checkout, default: the tree this core is copied into>] [--check]

MultiCore 0.3.8 and later have no SNES core any more (the cores live in repositories of their own), and none of the host files a large core copies changed from 0.3.7 to 0.3.10
(the SNES core's own repository, trx64-mc/nintendo, still has the 0.3.7 copy byte for byte), so the model is read from the tag v0.3.7 of the git repository <ref>
(git -C <ref> fetch upstream tag v0.3.7 when it is not there). Only the core boot ROM comes from the tree itself.
Reads (read only) cores/snes/mono/host, cores/snes/layer2_snes.v, cores/c64scpu/mono/stubs/overlay_stub.v, cores/c1541/drive_leds_map.v and writes, inside cores/x16:
  mono/host/            this core's own copy of the host files (Alex's rule 'Copies instead', tools/check_large_copies.py) = the SNES copy plus
                        two edits (top.v: 25 MHz clk_m from mmcm_ddr CLKOUT3 and the port on the layer-2 instance; pins.xdc: clk_m's clock group),
                        FROM (documents it)
  mono/stubs/overlay_stub.v   the menu overlay stub (3.5 RAMB36 saved; the generic core app draws on the pixel layer), copied from c64scpu
  mono/drive_leds_map.v the 1541's LED map (cores/c1541 left the tree with 0.3.8)
  layer2_x16.v          layer2_snes.v with snes_core replaced by x16_top (+ the clk_m port); the 1541 / IEC / slot / cart tie-offs are kept
Every regex edit must match EXACTLY once or the script stops. --check regenerates into a temp dir and diffs against the tree (idempotence).
"""
import argparse, io, os, re, shutil, subprocess, sys, tarfile, tempfile, filecmp

HERE = os.path.dirname(os.path.abspath(__file__))
X16 = os.path.normpath(os.path.join(HERE, ".."))
MODEL_TAG = "v0.3.7"
MODEL = ["cores/snes/mono", "cores/snes/layer2_snes.v", "cores/c64scpu/mono/stubs/overlay_stub.v", "cores/c1541/drive_leds_map.v"]


def model(ref, tmp):
    """the model's files of the tag v0.3.7, unpacked into tmp"""
    r = subprocess.run(["git", "-C", ref, "archive", MODEL_TAG, "--"] + MODEL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode:
        sys.exit("gen_mono: %s has no tag %s (git fetch the tag from Jondalar/TRX64U-MultiCore first): %s" % (ref, MODEL_TAG, r.stderr.decode().strip()))
    with tarfile.open(fileobj=io.BytesIO(r.stdout)) as t:
        t.extractall(tmp)
    return tmp


def sub1(txt, pat, rep, what, flags=re.S):
    new, n = re.subn(pat, lambda m: rep, txt, flags=flags)
    if n != 1:
        sys.exit("gen_mono: %s: pattern matched %d times (need exactly 1): %s" % (what, n, pat[:70]))
    return new


def rd(p):
    with open(p) as f:
        return f.read()


def wr(p, t):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w") as f:
        f.write(t)


def edit_top(t):
    t = sub1(t, r"wire fb3, clk200_mmcm, clk200, clk200_locked, mclk_mmcm, mclk, cpu_mmcm, cpu_clk;",
             "wire fb3, clk200_mmcm, clk200, clk200_locked, mclk_mmcm, mclk, cpu_mmcm, cpu_clk;\n"
             "    wire clk25_mmcm, clk_m;          // X16: the machine clock, 1000 MHz / 40 = 25.000 MHz (mmcm_ddr CLKOUT3, free in the SNES copy)", "wires")
    a = ".CLKOUT2_DIVIDE(10)                                               // 100 MHz\n    ) mmcm_ddr ("
    if t.count(a) != 1:
        sys.exit("gen_mono: CLKOUT2_DIVIDE(10) block of mmcm_ddr not found exactly once")
    t = t.replace(a, ".CLKOUT2_DIVIDE(10),                                              // 100 MHz\n"
                     "        .CLKOUT3_DIVIDE(40)                                               // 25 MHz (X16 clk_m)\n    ) mmcm_ddr (")
    b = ".CLKOUT2(cpu_mmcm), .CLKOUT2B(), .CLKOUT3(),"
    if t.count(b) != 1:
        sys.exit("gen_mono: mmcm_ddr CLKOUT2(cpu_mmcm) not found exactly once")
    t = t.replace(b, ".CLKOUT2(cpu_mmcm), .CLKOUT2B(), .CLKOUT3(clk25_mmcm),")
    c = "    BUFG bgcpu (.I(cpu_mmcm), .O(cpu_clk));\n"
    if t.count(c) != 1:
        sys.exit("gen_mono: BUFG bgcpu not found exactly once")
    t = t.replace(c, c + "    BUFG bgm (.I(clk25_mmcm), .O(clk_m));\n")
    d = "        .core_reset_req(core_reset_req),\n        .cpu_clk(cpu_clk),\n        .cpu_rst(cpu_rst | dc_cpu),\n"
    if t.count(d) != 1:
        sys.exit("gen_mono: layer2 instance cpu_clk/cpu_rst not found exactly once")
    t = t.replace(d, "        .core_reset_req(core_reset_req),\n        .clk_m(clk_m),\n        .cpu_clk(cpu_clk),\n        .cpu_rst(cpu_rst | dc_cpu),\n")
    hdr = ("// X16 (step 10): this large core's copy of the SNES copy's top.v. Edits: mmcm_ddr CLKOUT3 (1000 / 40 = 25 MHz) -> BUFG clk_m, and the port clk_m on\n"
           "// the layer-2 instance (tools/gen_mono.py in cores/x16). Everything else is the host's.\n")
    return hdr + t


def edit_xdc(t):
    a = "  -group [get_clocks -of_objects [get_pins mmcm_ddr/CLKOUT2]] \\\n"
    if t.count(a) != 1:
        sys.exit("gen_mono: pins.xdc clock group of mmcm_ddr/CLKOUT2 not found exactly once")
    t = t.replace(a, a + "  -group [get_clocks -of_objects [get_pins mmcm_ddr/CLKOUT3]] \\\n")
    return ("# X16: + clk_m (mmcm_ddr/CLKOUT3, 25 MHz) as its own asynchronous group, like cpu_clk and the other mmcm_ddr outputs; every crossing into / out of it is a\n"
            "# synchroniser (cores/x16/rtl/trx/x16_top.v header). Generated by cores/x16/tools/gen_mono.py.\n") + t


def edit_l2(t):
    t = sub1(t, r"\A.*?(?=`timescale)",
             "// X16 (step 10): the Commander X16 (cores/x16/rtl: x16_top = x16_machine + x16_regs + x16_ddrx + x16_pixw + audio) as the layer-2 module of a LARGE core, derived\n"
             "// from cores/snes/layer2_snes.v by cores/x16/tools/gen_mono.py: same ports plus clk_m (25 MHz, mono/host/top.v), x16_top instead of snes_core, the app's RAM\n"
             "// window (dma_*) answered by the machine, everything the X16 does not have (cartridge slot, SID sockets, tape, paddles) tied idle as in the SNES core. The IEC bus (VIA1 port B) is the host's iec_bus to the C64U port, with the C64U's own 1541 (drive_l2, as cores/vc20) on it.\n"
             "// Machine memory: DDR2 port c_*; picture: DDR2 port e_*; both documented in rtl/trx/x16_top.v.\n", "header")
    t = sub1(t, r"module layer2_snes #\(", "module layer2_x16 #(", "module name")
    t = sub1(t, r"(    input  wire cpu_clk,\n)", "    input  wire clk_m,\n    input  wire cpu_clk,\n", "clk_m port")
    inst = """    wire n_running, n_halted;
    wire x_atn_o, x_clk_o, x_data_o, x_clk_i, x_data_i;           // IEC, clk_m, 1 = high / released
    x16_top #(.X16_BASE_W(27'h0800000)) x16 (
        .sys_clk(sys_clk), .sys_rst(sys_rst), .cpu_clk(cpu_clk), .cpu_rst(cpu_rst), .clk_m(clk_m), .mclk(mclk), .ui_clk(ui_clk), .ui_rst(ui_rst),
        .reset_req(core_reset_req), .halt_req(c64_halt_req | mc_halt_s[1] | machine_ctl[1]), .halted(n_halted), .running(n_running),
        .c64_keys(c64_keys), .pix_x(pix_x), .pix_y(pix_y), .av_v60(av_v60), .audio_sample_en(audio_sample_en), .audio_l(audio_l), .audio_r(audio_r),
        .cw_we(cw_we), .cw_re(cw_re), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(cw_rdata), .cw_ack(cw_ack),
        .px_we(px_we), .px_re(px_re), .px_rdata(px_rdata), .build(usr_access), .ddr_cal(ddr_cal),
        .dma_req_tgl(dma_req_tgl), .dma_addr(dma_addr), .dma_we(dma_we), .dma_wdata(dma_wdata), .dma_rom(dma_rom),
        .dma_done_tgl(dma_done_tgl), .dma_rdata_q(dma_rdata_q), .j_rdata(trx_j_rdata),
        .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren),
        .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_wdf_data(c_wdf_data), .c_wdf_mask(c_wdf_mask), .c_wdf_wren(c_wdf_wren),
        .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid),
        .iec_atn_o(x_atn_o), .iec_clk_o(x_clk_o), .iec_data_o(x_data_o), .iec_clk_i(x_clk_i), .iec_data_i(x_data_i));
    assign c64_halted = n_halted;
    assign c64_leds = {4'b0000, n_running};
    assign pix_color = 4'd0;
    assign cw_irq = 1'b0;
    assign trx_j_rvalid = 1'b1;
"""
    t = sub1(t, r"    wire n_running, n_halted;\n    snes_core #\(\.ID_TRX2\(0\)\) snes \(.*?\.c_rd_valid\(c_rd_valid\)\);\n    assign c64_halted = n_halted;\n    assign c64_leds = \{4'b0000, n_running\};\n", inst, "snes_core instance")
    t = sub1(t, r"    // The application's RAM window \(dma_\*, port_\*\).*?    assign dma_rdata_q = 8'd0;\n",
             "    // The application's RAM window (dma_*) is served by x16_top (the machine's ROM / RAM window, x16_win); the second port (port_*, win_port_*) is not used.\n", "dma window block")
    iec = """    // IEC bus: VIA1 port B of the machine (clk_m) <-> the C64U's IEC port through the host's iec_bus (as cores/vc20): wired AND with the board pins, 2-flop synchronisers
    // into clk_m (inside iec_bus), port_off = the app / JTAG switch (and the host's decouple / port lock). The internal drive (drive_l2 above) is on the drv_* side. Levels: 1 = high; the
    // board pins are 1 = low (handled in iec_bus). The c64_*_o outputs are the machine's pulls, for the host's debug register 0x24.
    wire b_atn_i, b_clk_i, b_data_i;
    assign c64_atn_o = x_atn_o;
    assign c64_clk_o = x_clk_o;
    assign c64_data_o = x_data_o;
    assign x_clk_i = b_clk_i;
    assign x_data_i = b_data_i;
    iec_bus iec (
        .clk(clk_m), .c64_atn_o(x_atn_o), .c64_clk_o(x_clk_o), .c64_data_o(x_data_o),
        .c64_atn_i(b_atn_i), .c64_clk_i(b_clk_i), .c64_data_i(b_data_i),
        .cpu_clk(cpu_clk), .drv_clk_o(d_clk_o), .drv_data_o(d_data_o),
        .drv_atn_i(b_drv_atn_i), .drv_clk_i(b_drv_clk_i), .drv_data_i(b_drv_data_i),
        .port_off(iec_port_off),
        .port_atn_i(IEC_ATN_I), .port_clk_i(IEC_CLOCK_I), .port_data_i(IEC_DATA_I),
        .port_atn_o(IEC_ATN_O), .port_clk_o(IEC_CLOCK_O), .port_data_o(IEC_DATA_O)
    );
"""
    t = sub1(t, r"    assign c64_atn_o = 1'b1;\n    assign c64_clk_o = 1'b1;\n    assign c64_data_o = 1'b1;\n    assign IEC_ATN_O = 1'b0;\n    assign IEC_CLOCK_O = 1'b0;\n    assign IEC_DATA_O = 1'b0;\n", iec, "IEC tie-offs")
    return t


def edit_drive(t):
    """the SNES tie-offs of the 1541 windows / drive outputs -> Gideon's drive_l2 as in cores/vc20/layer2_vc20.v (register stage on drv_io, drive LEDs via drive_leds_map)"""
    new = """    // the 1541 (as cores/vc20/layer2_vc20.v): the C64U's own drive, Gideon's drive_l2 (cache + memory in the DDR2 through the host's drive port drv_*, GCR / param windows
    // drv_io_* / gcr_io_*). Its IEC pins are on the drv side of the iec_bus below. Without a ROM image from the app it stays stopped / absent (the bus is released).
    // The default device number is 8 (the drive's own registers, set by the app): the X16's DOS keeps 8 for the SD card, cores/x16/PLAN.md.
    wire [2:0] drva_leds_n;
    drive_leds_map drv_led_map (.drv_leds_n(drva_leds_n), .drive_leds_n(drive_leds_n));
    // The drive's register bus enters through one register stage (as the VIC-20 core, T189 section 5): the host waits for the core's ack (65535-clock time-out).
    reg        drv_io_rd_q = 1'b0, drv_io_wr_q = 1'b0;
    reg [23:0] drv_io_addr_q = 24'd0;
    reg [7:0]  drv_io_wdata_q = 8'd0;
    always @(posedge cpu_clk) begin
        drv_io_rd_q    <= drv_io_rd & ~cpu_rst;
        drv_io_wr_q    <= drv_io_wr & ~cpu_rst;
        drv_io_addr_q  <= drv_io_addr;
        drv_io_wdata_q <= drv_io_wdata;
    end
    // Issue #10: until the drive's firmware runs (power-on, reset) its lines stay off the bus: the KERNAL's autoboot attempt would take them for an answer and wait for ever (x16_drvgate.v).
    // d_dbg[146:145] = the drive's power bit and its reset (c1541_drive's dbg_status in drive_unit.vhd's dbg, both cpu_clk).
    wire b_drv_atn_i, b_drv_clk_i, b_drv_data_i, d_clk_o, d_data_o, r_clk_o, r_data_o;
    wire [255:0] d_dbg;
    assign drive_dbg = d_dbg;
    x16_drvgate drvgate (.clk(cpu_clk), .rst(cpu_rst), .power(d_dbg[146]), .drv_reset(d_dbg[145]), .clk_o(r_clk_o), .data_o(r_data_o), .bus_clk_o(d_clk_o), .bus_data_o(d_data_o));
    assign drv_clk_o = d_clk_o;
    assign drv_data_o = d_data_o;
    drive_l2 drv (
        .clock(cpu_clk), .reset(cpu_rst), .tick_16MHz(drv_t16), .tick_4MHz(drv_t4), .tick_1kHz(drv_t1k),
        .drv_io_read(drv_io_rd_q), .drv_io_write(drv_io_wr_q), .drv_io_addr(drv_io_addr_q), .drv_io_wdata(drv_io_wdata_q),
        .drv_io_rdata(drv_io_rdata), .drv_io_ack(drv_io_ack), .drv_io_nc(drv_io_nc),
        .gcr_io_read(gcr_io_rd), .gcr_io_write(gcr_io_wr), .gcr_io_addr(gcr_io_addr), .gcr_io_wdata(gcr_io_wdata),
        .gcr_io_rdata(gcr_io_rdata), .gcr_io_ack(gcr_io_ack), .gcr_io_nc(gcr_io_nc),
        .dp_req_tgl(drv_tgl), .dp_addr(drv_addr), .dp_we(drv_we), .dp_wdata(drv_wdata), .dp_be(drv_be),
        .dp_done_tgl(drv_done_tgl), .dp_rdata(drv_done_rdata),
        .snoop_tag(snp_tag), .snoop_request(snp_req), .snoop_rwn(snp_rwn), .snoop_addr(snp_addr),
        .snoop_be(snp_be), .snoop_wdata(snp_wdata), .snoop_rdata(snp_rdata), .snoop_rack(snp_rack),
        .snoop_rack_tag(snp_rack_tag), .snoop_dack_tag(snp_dack_tag),
        .drive_stop(drv_c64_stop), .halt(1'b0), .c64_reset_n(drv_c64_rst_n), .iec_reset_n(iec_rst_n_cpu),
        .iec_atn_i(b_drv_atn_i), .iec_clk_i(b_drv_clk_i), .iec_data_i(b_drv_data_i),
        .iec_clk_o(r_clk_o), .iec_data_o(r_data_o), .leds_n(drva_leds_n),
        .dbg(d_dbg), .cpu_trace(), .cpu_trace_valid()
    );
"""
    t = sub1(t, r"    // the 1541 and the serial bus do not exist here.*?    assign drive_leds_n = 3'b111;\n", new, "1541 tie-offs")
    return t


def edit_tcl(t):
    t = sub1(t, r"\A.*?(?=set part xc7a50tfgg484-1)",
        "# X16: the Commander X16 as a LARGE core - one full bitstream of the XC7A50T, no partition. Derived from cores/snes/mono/build_mono.tcl by cores/x16/tools/gen_mono.py\n"
        "# (flow of cores/zxnext/mono/build_mono.tcl): the host top (mono/host/top.v, the SNES copy + clk_m = 25 MHz from mmcm_ddr CLKOUT3) and layer2_x16 (as the module \"layer2\"\n"
        "# top.v instantiates) in ONE design. Pins and timing constraints are the host's own (mono/host/*.xdc, clk_m in its asynchronous clock groups); the machine needs no\n"
        "# multicycle paths (everything runs on clk_m, 40 ns). Nothing under host/ is edited: Vivado's working directory is host/ and this script is read from cores/x16/mono/.\n"
        "#\n# Environment (all optional): TRX_BUILD output directory under host/ (default build_mono); TRX_STOP synth | place | route (default route = also writes the bitstream);\n"
        "#   TRX_FEATURES host blocks (default jtag); TRX_DEFS extra Verilog defines (NO_NET NO_C64VIDEO: no Ethernet, no VIC path, no C64 text);\n"
        "#   TRX_STUB host modules replaced by a port-compatible stub (cores/x16/mono/stubs): overlay (the menu overlay, 3.5 RAMB36; the generic core app draws on the pixel layer).\n"
        "# The host files this build reads are this core's OWN COPY in cores/x16/mono/host/ ($hd; mono/host/FROM). Where a comment below says host/X, it means mono/host/X.\n", "tcl header")
    t = sub1(t, r"set hd     \.\./cores/snes/mono/host\nset snes   \.\./cores/snes\n", "set hd     ../cores/x16/mono/host\nset x16    ../cores/x16\n", "hd/snes vars")
    t = sub1(t, r"puts \"=== T142 mono: defines \$defs\"", "puts \"=== x16 mono: defines $defs\"", "defines puts")
    t = sub1(t, r"read_verilog \[list \$hd/top\.v ", "set host_v [list $hd/top.v ", "host list head")
    t = sub1(t, r"\$hd/dfx_decouple\.v\]\nread_vhdl -library work \$gvhdl\n",
        "$hd/dfx_decouple.v]\n# a variant may leave a host block out: its file is replaced by a stub with the same ports (cores/x16/mono/stubs), mono/host stays as it is\n"
        "if {[info exists ::env(TRX_STUB)]} {\n  foreach m $::env(TRX_STUB) {\n    set k [lsearch -exact $host_v $hd/$m.v]\n"
        "    if {$k < 0} { error \"TRX_STUB: no host file $m.v\" }\n    set host_v [lreplace $host_v $k $k $x16/mono/stubs/${m}_stub.v]\n"
        "    puts \"=== x16 mono: host block $m stubbed\"\n  }\n}\nread_verilog $host_v\n# the 1541's LED map (the drive itself, drive_l2 / drive_unit / drive_mem and Gideon's 1541, is in $gvhdl above; iec_bus.v is in host_v)\nread_verilog $x16/mono/drive_leds_map.v\nread_vhdl -library work $gvhdl\n", "stub block")
    t = sub1(t, r"# layer 2: the machine as tools/snes_gen\.py makes it.*?\nset fh \[open \$snes/layer2_snes\.v\]",
        "# layer 2: the X16 (core_sources.tcl: rtl/trx glue, VERA, CPUs, jt51, VIA); layer2_x16.v becomes the module \"layer2\" that top.v instantiates\n"
        "set x16_out $bdir\nsource $x16/core_sources.tcl\nx16_read\nset fh [open $x16/layer2_x16.v]", "layer2 head")
    t = sub1(t, r"set n \[regsub \{module layer2_snes \} \$txt \{module layer2 \} txt\]\nif \{\$n != 1\} \{ error \"layer2_snes\.v: 'module layer2_snes ' not found exactly once\" \}\n",
        "set n [regsub {module layer2_x16 } $txt {module layer2 } txt]\nif {$n != 1} { error \"layer2_x16.v: 'module layer2_x16 ' not found exactly once\" }\n", "module rename")
    t = sub1(t, r"read_verilog \[concat \[list \$snes/gen/snes\.v\] \[lsort \[glob \$snes/trx/\*\.v\]\] \[list \$bdir/layer2_mono\.v\]\]\n",
        "read_verilog $bdir/layer2_mono.v\n", "layer2 read")
    t = sub1(t, r"# the machine's multicycle paths \(cells exist after synthesis\)[^\n]*\nsource \$snes/core_timing\.tcl\n", "", "core_timing")
    t = sub1(t, r"read_xdc \.\./cores/snes/mono/avid_pins\.xdc", "read_xdc ../cores/x16/mono/avid_pins.xdc", "avid_pins path")
    t = t.replace("snes_mono.bit", "x16_mono.bit").replace("T142 mono", "x16 mono")
    return t


def edit_sh(t):
    t = t.replace("Super Nintendo", "Commander X16").replace("snes", "x16").replace("(T142)", "(step 10 of cores/x16/PLAN.md)")
    return t


def check_l2(t):
    """every output port of layer2_x16 is driven exactly once (assign or an x16_top output connection)"""
    outs = re.findall(r"^\s*output\s+wire\s+(?:signed\s+)?(?:\[[^\]]*\]\s+)?(\w+)", t, re.M)
    body = t[t.index(");\n", t.index("module layer2_x16")):]
    bad = []
    for o in outs:
        n = len(re.findall(r"assign\s+%s\b" % o, body)) + len(re.findall(r"\.\w+\(%s(?:\[[^\]]*\])?\)" % o, body))
        if n != 1:
            bad.append((o, n))
    return outs, bad


def build(ref, out):
    tmp = tempfile.mkdtemp()
    try:
        return build_from(ref, model(ref, tmp), out)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def build_from(ref, mdl, out):
    snes = os.path.join(mdl, "cores/snes")
    hd = os.path.join(snes, "mono/host")
    dst = os.path.join(out, "mono/host")
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(hd, dst)
    # T320 (MultiCore #392): the snes copy carries the old large-core boot ROM (fbd3547c); v0.3.7's host/bootrom_pkg.vhd is the HOST's (it takes the fast-start marker FTST
    # for a failed fast start and waits for JTAG: Core program = Flash hangs). A large core carries host/bootrom_core_pkg.vhd under the name bootrom_pkg.vhd (the VC-20's).
    shutil.copy(os.path.join(ref, "host/bootrom_core_pkg.vhd"), os.path.join(dst, "bootrom_pkg.vhd"))
    wr(os.path.join(dst, "top.v"), edit_top(rd(os.path.join(hd, "top.v"))))
    wr(os.path.join(dst, "pins.xdc"), edit_xdc(rd(os.path.join(hd, "pins.xdc"))))
    # the menu overlay stub (ports checked against the host copy's overlay.v)
    stub = os.path.join(mdl, "cores/c64scpu/mono/stubs/overlay_stub.v")
    def ports(p):
        m = re.search(r"module\s+overlay\s*\((.*?)\);", rd(p), re.S)
        return re.findall(r"\b(\w+)\s*(?:,|\Z)", re.sub(r"//[^\n]*", "", m.group(1)).replace("\n", " ").replace("reg", " "))
    os.makedirs(os.path.join(out, "mono/stubs"), exist_ok=True)
    shutil.copy(stub, os.path.join(out, "mono/stubs/overlay_stub.v"))
    if set(ports(stub)) != set(ports(os.path.join(hd, "overlay.v"))):
        sys.exit("gen_mono: overlay_stub.v and host overlay.v port lists differ")
    shutil.copy(os.path.join(mdl, "cores/c1541/drive_leds_map.v"), os.path.join(out, "mono/drive_leds_map.v"))
    l2 = edit_drive(edit_l2(rd(os.path.join(snes, "layer2_snes.v"))))
    outs, bad = check_l2(l2)
    if bad:
        sys.exit("gen_mono: layer2_x16.v outputs not driven exactly once: %s" % bad)
    wr(os.path.join(out, "layer2_x16.v"), l2)
    shutil.copy(os.path.join(snes, "mono/avid_pins.xdc"), os.path.join(out, "mono/avid_pins.xdc"))   # the A/V port balls (T259 P6), a copy of the snes file
    wr(os.path.join(out, "mono/build_mono.tcl"), edit_tcl(rd(os.path.join(snes, "mono/build_mono.tcl"))))
    wr(os.path.join(out, "mono/build.sh"), edit_sh(rd(os.path.join(snes, "mono/build.sh"))))
    os.chmod(os.path.join(out, "mono/build.sh"), 0o755)
    files = sorted(os.path.relpath(os.path.join(r, f), dst) for r, _, fs in os.walk(dst) for f in fs if f != "FROM")
    frm = rd(os.path.join(hd, "FROM"))
    frm = frm[:frm.index("Files:")] if "Files:" in frm else frm
    frm = ("Copy of cores/snes/mono/host of TRX64U-MultiCore v0.3.7 at commit d33b827fbc519e30181480ce65eabea62a4c81b3 (its own FROM follows), made by cores/x16/tools/gen_mono.py.\n"
           "Edits to the copy for the Commander X16: top.v (mmcm_ddr CLKOUT3_DIVIDE 40 -> BUFG clk_m = 25 MHz, port clk_m on the layer-2 instance; header says so),\n"
           "pins.xdc (clk_m = mmcm_ddr/CLKOUT3 in the asynchronous clock groups); bootrom_pkg.vhd is host/bootrom_core_pkg.vhd (T320, MultiCore #392: the core's boot ROM, blob 886c4cff07\n"
           "as the VC-20's; the snes copy's own file and host/bootrom_pkg.vhd hang Core program = Flash). The snes copy already has x1 flash configuration and no TRNG (checked at v0.3.7).\n"
           "MultiCore 0.3.8 moved the cores out of its tree; none of these files changed since v0.3.7, so the copy stays the one of that tag for host 0.3.10.\n"
           "Why the snes copy and not host/ (as cores/cpm): the X16's picture is a frame buffer in the DDR2 shown by the host's pixel layer, and the A/V port is hdmi_out's scan-out of it with\n"
           "the standard from layer 2's av_v60 (layer2_x16.v drives it from the VID register bit); the snes copy is that path, with the layer-2 port list of layer2_snes.v this core is derived from.\n"
           "The menu overlay is replaced at build time by mono/stubs/overlay_stub.v (TRX_STUB=overlay), so overlay.v and mem/ are in the copy but not read.\n\n--- the SNES copy's FROM ---\n" + frm + "Files:\n" + "\n".join(files) + "\n")
    wr(os.path.join(dst, "FROM"), frm)
    return files


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ref", default=os.path.normpath(os.path.join(HERE, "..", "..", "..")))
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    if a.check:
        tmp = tempfile.mkdtemp()
        try:
            files = build(a.ref, tmp)
            same = True
            for rel in ["layer2_x16.v", "mono/build_mono.tcl", "mono/build.sh", "mono/stubs/overlay_stub.v", "mono/avid_pins.xdc", "mono/drive_leds_map.v", "mono/host/FROM"] + ["mono/host/" + f for f in files]:
                if not os.path.isfile(os.path.join(X16, rel)) or not filecmp.cmp(os.path.join(tmp, rel), os.path.join(X16, rel), shallow=False):
                    print("differs: " + rel)
                    same = False
            have = sorted(os.path.relpath(os.path.join(r, f), os.path.join(X16, "mono/host")) for r, _, fs in os.walk(os.path.join(X16, "mono/host")) for f in fs if f != "FROM")
            if have != files:
                print("differs: the host folder's file list")
                same = False
            print("gen_mono --check: " + ("identical" if same else "differs"))
            sys.exit(0 if same else 1)
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
    files = build(a.ref, X16)
    print("gen_mono: wrote layer2_x16.v, mono/host (%d files), mono/build_mono.tcl, mono/build.sh, mono/stubs/overlay_stub.v" % len(files))


if __name__ == "__main__":
    main()
