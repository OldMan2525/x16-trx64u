// JiffyDOS bench (run_jiffy.sh, mk_jdrom.py; issue #6): the real KERNAL with the core's patch on the real CPU, bus, cache and byte engine (x16_jiffy), through the host's iec_bus, against a behavioural
// drive (device 9) after sd2iec (iec.c, lpc17xx/fastloader-ll.c: sample and output times of the JiffyDOS cells in 0.1 us). It takes eleven bytes, then sends +n bytes.
//   +jdrom=0    the ROM is without the patch (mk_jdrom.py --plain): no drive may be found
//   +jd=0       a drive without JiffyDOS: the same program must work in the plain protocol
//   +j1541=1    the drive is slow where a 1541 with a JiffyDOS ROM is (MEGA65 iec_serial.vhdl, measured there): after the turnaround it lets CLK go at once but is ready 540 us later, and before every
//               byte it looks at DATA only 37 us after it let CLK go; DATA high before that is a start it has missed (it sends late against the host's cells)
//   +late=<ns>  the drive sees every starting edge late (a 1541 polls it with a 7 us loop)     +slow=<per mille>  its clock is off
//   +nofile=1   the drive has nothing to send (file not found): the KERNAL must report a read timeout (status $02)
`timescale 1ns / 1ps
module tb_x16_jiffy;
    reg clk = 0, ui = 0; always #20 clk = ~clk; always #6.667 ui = ~ui;
    reg reset = 1, run = 0; reg cpu_sel = 0; reg [1:0] speed = 1;
    integer maxms = 60, vlog = 200, v_n = 0, via_n = 0, i2c_n = 0, d0_n = 0, cycn = 0, k;
    initial begin
        if ($value$plusargs("cpu_sel=%d", k)) cpu_sel = k;
        if ($value$plusargs("speed=%d", k)) speed = k;
        if ($value$plusargs("maxms=%d", maxms)) ;
        if ($value$plusargs("vlog=%d", vlog)) ;
    end
    wire s_req_tgl, s_done_tgl, sw_req_tgl, sw_done_tgl; wire [19:0] s_req_line; wire [127:0] fill; wire [23:0] sw_req_addr; wire [7:0] sw_req_data;
    wire [3:0] vr, vg, vb; wire hs, vs, de, ls, fs; wire signed [15:0] ol, orr; wire ostb;
    defparam m.vera.PALETTE_INIT = "../rtl/src/vera/palette_ram.mem"; // run scripts cd into sim/
    // SD card: +sd=<image file> mounts it through the registers (sd_app plays the app); without it SD_MOUNT stays 0 (no card)
    reg cpu = 0; always #5 cpu = ~cpu;
    wire rg_we, rg_re; wire [16:0] rg_a; wire [7:0] rg_wd, rg_rd; wire m_mnt, ack_tgl; wire [31:0] m_sz; wire [3:0] ack_tag;
    wire sd_pend, sd_wr; wire [3:0] sd_seq; wire [31:0] sd_lba; wire q_tgl, q_we, q_dn; wire [19:0] q_line; wire [127:0] q_data, q_rdata;
    wire [4:0] stg_k; wire stg_we; wire [127:0] stg_wl, stg_rl; wire mounted; integer n_reads, n_writes, n_bad;
    x16_regs regs (.clk(cpu), .we(rg_we), .re(rg_re), .addr(rg_a), .wdata(rg_wd), .rdata(rg_rd), .ack(), .clk_m(clk), .m_reset(), .m_cpu_sel(), .m_speed(), .m_hold(),
        .m_run(), .m_ram_size(), .m_wbadd(), .m_pad1(), .m_pad2(), .m_sd_present(m_mnt), .m_sd_sectors(m_sz), .sd_pend(sd_pend), .sd_wr(sd_wr), .sd_seq(sd_seq), .sd_lba(sd_lba),
        .sd_ack_tgl(ack_tgl), .sd_ack_tag(ack_tag), .st_addr(16'd0), .st_dev_cyc(32'd0), .st_hit(32'd0), .st_miss(32'd0), .st_paused(1'b0));
    sd_app #(.LAT(2000)) app (.clk(cpu), .en(1'b1), .we(rg_we), .re(rg_re), .addr(rg_a), .wdata(rg_wd), .rdata(rg_rd), .stg_k(stg_k), .stg_we(stg_we), .stg_wline(stg_wl),
        .stg_rline(stg_rl), .n_reads(n_reads), .n_writes(n_writes), .n_bad(n_bad), .mounted(mounted));
    assign stg_rl = ddr.mem[20'h38000 + stg_k];
    always @(posedge cpu) if (stg_we) ddr.mem[20'h38000 + stg_k] <= stg_wl;
    reg [15:0] hold_n = 0; integer hold_clks = 0; always @(posedge clk) if (m.sd_hold) hold_clks <= hold_clks + 1;
    wire [15:0] dbg_addr; wire [31:0] dbg_dev, dbg_hit, dbg_miss;
    x16_machine m (.vpace(1'b0), .clk(clk), .reset(reset), .iec_atn_o(x_atn_o), .iec_clk_o(x_clk_o), .iec_data_o(x_data_o), .iec_clk_i(b_clk_i), .iec_data_i(b_data_i), .rst_mem(1'b0), .run(run), .ram_size(2'd0), .cpu_sel(cpu_sel), .speed(speed), .hold(1'b0), .keys(64'd0),
        .pad1(16'd0), .pad2(16'd0), .ms_stb(1'b0), .ms_dx(8'd0), .ms_dy(8'd0), .ms_btn(3'd0), .dma_req_tgl(1'b0), .dma_addr(16'd0), .dma_we(1'b0), .dma_wdata(8'd0), .dma_rom(1'b0), .wbadd(14'd0),
        .dma_done_tgl(), .dma_rdata(), .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl), .fill(fill),
        .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data), .sw_done_tgl(sw_done_tgl),
        .sd_present(m_mnt), .sd_sectors(m_sz), .sd_pend(sd_pend), .sd_wr(sd_wr), .sd_seq(sd_seq), .sd_lba(sd_lba), .sd_ack_tgl(ack_tgl), .sd_ack_tag(ack_tag),
        .q_req_tgl(q_tgl), .q_req_line(q_line), .q_req_we(q_we), .q_req_data(q_data), .q_done_tgl(q_dn), .q_rdata(q_rdata),
        .vr(vr), .vg(vg), .vb(vb), .hsync(hs), .vsync(vs), .de(de), .line_start(ls), .frame_start(fs), .out_l(ol), .out_r(orr), .out_strobe(ostb),
        .dbg_addr(dbg_addr), .dbg_dev_cyc(dbg_dev), .dbg_hit(dbg_hit), .dbg_miss(dbg_miss));
    wire owns, e_en, e_rdy, e_wren, e_rdv; wire [2:0] e_cmd; wire [26:0] e_addr; wire [127:0] e_wd, e_rd; wire [15:0] e_mask;
    x16_ddrx ddrx (.ui_clk(ui), .ui_rst(1'b0), .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl),
        .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data), .sw_done_tgl(sw_done_tgl), .fill(fill),
        .sd_req_tgl(q_tgl), .sd_req_line(q_line), .sd_req_we(q_we), .sd_req_data(q_data), .sd_done_tgl(q_dn), .sd_rdata(q_rdata),
        .owns(owns), .en(e_en), .cmd(e_cmd), .addr(e_addr), .wdata(e_wd), .wmask(e_mask), .wren(e_wren), .rdy(e_rdy), .rd_valid(e_rdv), .rd_data(e_rd));
    snes_ddr2c #(.BASE(32'h01000000)) ddr (.ui_clk(ui), .c_addr(e_addr), .c_cmd(e_cmd), .c_en(e_en), .c_rdy(e_rdy), .c_wdf_data(e_wd),
        .c_wdf_mask(e_mask), .c_wdf_wren(e_wren), .c_rd_data(e_rd), .c_rd_valid(e_rdv));
    initial begin
        $readmemh("rom/rom_iec.hex", ddr.mem, 0, 32767);
        repeat (20) @(posedge clk); reset <= 0; run <= 1;
    end
    // ---- board side of the IEC port (C64U pins: *_I = 1 while the line is low; *_O = 1 pulls it low) + iec_bus (host) + a behavioural 1541-like device (device 9)
    wire x_atn_o, x_clk_o, x_data_o, b_clk_i, b_data_i, b_atn_i, p_atn_o, p_clk_o, p_data_o;
    integer jd = 1, jdrom = 1, j1541 = 0, late = 0, slow = 0, nofile = 0, ntx = 40;
    initial begin
        if ($value$plusargs("jd=%d", k)) jd = k;
        if ($value$plusargs("jdrom=%d", k)) jdrom = k;
        if ($value$plusargs("j1541=%d", k)) j1541 = k;
        if ($value$plusargs("late=%d", k)) late = k;
        if ($value$plusargs("slow=%d", k)) slow = k;
        if ($value$plusargs("nofile=%d", k)) nofile = k;
        if ($value$plusargs("n=%d", k)) ntx = k;
    end
    reg dev_clk = 0, dev_data = 0;                                 // 1 = pulls the line low
    wire atn_low = p_atn_o, clk_low = p_clk_o | dev_clk, data_low = p_data_o | dev_data;
    iec_bus iecb (.clk(clk), .c64_atn_o(x_atn_o), .c64_clk_o(x_clk_o), .c64_data_o(x_data_o), .c64_atn_i(b_atn_i), .c64_clk_i(b_clk_i), .c64_data_i(b_data_i),
        .cpu_clk(cpu), .drv_clk_o(1'b1), .drv_data_o(1'b1), .drv_atn_i(), .drv_clk_i(), .drv_data_i(),
        .port_off(1'b0), .port_atn_i(atn_low), .port_clk_i(clk_low), .port_data_i(data_low), .port_atn_o(p_atn_o), .port_clk_o(p_clk_o), .port_data_o(p_data_o));
    // ---- the drive
    reg active = 0, eoi = 0, ab = 0, lis = 0, tlk = 0; reg [7:0] v; integer i, nrx = 0, neoi = 0, njd = 0; reg [7:0] rx [0:255];
    task us(input real d); #(d * (1000.0 + slow)); endtask                                             // d us of the drive's own clock
    task until_clk_low; while (!clk_low && !ab) begin #500; if (atn_low != inatn) ab = 1; end endtask
    task until_clk_high; while (clk_low && !ab) begin #500; if (atn_low != inatn) ab = 1; end endtask
    reg inatn = 0;
    // a byte in the plain protocol (iec.c _iec_getc), with the JiffyDOS question before the last bit of a command
    task getc;
        integer w, asked;
        begin
            ab = 0; v = 0; eoi = 0;
            until_clk_high; dev_data = 0; #2000; while (data_low && !ab) begin #500; if (atn_low != inatn) ab = 1; end
            w = 0;
            while (!clk_low && !ab && w < 256) begin #1000; w = w + 1; if (atn_low != inatn) ab = 1; end
            if (!ab && !clk_low) begin eoi = 1; dev_data = 1; us(73); dev_data = 0; until_clk_low; end
            for (i = 0; i < 8 && !ab; i = i + 1) begin
                if (inatn && i == 7) begin
                    w = 0; asked = 0;
                    while (clk_low && !ab) begin
                        #1000; w = w + 1; if (atn_low != inatn) ab = 1;
                        if (w == 218 && jd && !active && {1'b0, v[7:1]} < 8'h60 && v[5:1] == 5'd9) begin dev_data = 1; us(101); dev_data = 0; active = 1; njd = njd + 1; #1500; end
                    end
                end else until_clk_high;
                #1000; v = {!data_low, v[7:1]};
                until_clk_low;
            end
            if (!ab) begin #5000; dev_data = 1; #50000; end
        end
    endtask
    // the JiffyDOS cells
    task jrecv;
        begin
            ab = 0; dev_clk = 0; dev_data = 0; #1500;
            until_clk_high; #(late);
            if (!ab) begin
                us(17.0); v[4] = clk_low; v[5] = data_low;
                us(13.0); v[6] = clk_low; v[7] = data_low;
                us(11.0); v[3] = clk_low; v[1] = data_low;
                us(13.0); v[2] = clk_low; v[0] = data_low;
                us(13.0); eoi = !clk_low;
                us(6.0);  dev_data = 1; #60000;
            end
        end
    endtask
    task jsend(input [7:0] d, input last);
        begin
            dev_data = 0; dev_clk = 0; if (j1541) us(37); else #3000;
            while (data_low && !atn_low) #250;
            #(late);
            if (!atn_low) begin
                us(10.0); dev_clk = !d[0]; dev_data = !d[1];
                us(10.0); dev_clk = !d[2]; dev_data = !d[3];
                us(11.0); dev_clk = !d[4]; dev_data = !d[5];
                us(10.0); dev_clk = !d[6]; dev_data = !d[7];
                us(11.0); dev_clk = !last; dev_data = last;
                #3000; if (last) begin #30000; dev_data = 0; end
                while (!data_low && !atn_low) #250;
                us(10); if (!last) dev_clk = 1; us(40);
            end
        end
    endtask
    task psend(input [7:0] d, input last);                       // iec.c iec_putc
        integer q;
        begin
            us(60); dev_clk = 0; #2000;
            while (data_low && !atn_low) #500;
            if (last) begin while (!data_low && !atn_low) #500; while (data_low && !atn_low) #500; end
            dev_clk = 1; us(61);
            for (q = 0; q < 8 && !atn_low; q = q + 1) begin us(45); dev_data = !d[q]; us(22); dev_clk = 0; us(75); dev_clk = 1; us(22); dev_data = 0; us(14); end
            while (!data_low && !atn_low) #500;
            us(100);
        end
    endtask
    integer s; reg [7:0] cmd;
    initial forever begin
        wait (atn_low); inatn = 1; ab = 0; dev_clk = 0; #60000; dev_data = 1; #20000;
        while (atn_low) begin
            getc;
            if (!ab) begin
                cmd = v;
                if (cmd == 8'h3F) lis = 0; else if (cmd == 8'h5F) tlk = 0;
                else if (cmd == 8'h29) lis = 1; else if (cmd == 8'h49) tlk = 1;
                if (cmd == 8'h3F || cmd == 8'h5F) active = 0;
            end
        end
        inatn = 0; ab = 0;
        if (lis) begin
            while (!atn_low) begin
                if (active) jrecv; else getc;
                if (!ab) begin rx[nrx] = v; nrx = nrx + 1; if (eoi) neoi = nrx; end
            end
        end else if (tlk) begin
            while (clk_low && !atn_low) #500;                      // the turnaround: the host lets CLK go, the drive takes it
            dev_data = 0; dev_clk = 1; us(80);
            if (nofile) begin dev_clk = 0; wait (atn_low); end
            else begin
                if (j1541) begin dev_clk = 0; us(540); end else #400000;                                           // the sector is read
                t_first = $time;
                for (s = 0; s < ntx && !atn_low; s = s + 1) if (active) jsend(tb(s), s == ntx - 1); else psend(tb(s), s == ntx - 1);
                t_last = $time;
            end
            wait (atn_low);
        end else begin dev_data = 0; dev_clk = 0; active = 0; end
    end
    function [7:0] tb(input integer x); tb = x * 8'h53 ^ (x >> 2) ^ 8'h0F; endfunction
    integer t_first = 0, t_last = 0, nc = 0, bad = 0, z; reg [7:0] exp_ [0:10]; reg [7:0] stat = 0;
    initial begin exp_[0]=8'h54; exp_[1]=8'h2C; exp_[2]=0; exp_[3]=8'hFF; exp_[4]=8'h55; exp_[5]=8'hAA; exp_[6]=8'h0F; exp_[7]=8'hF0; exp_[8]=8'h81; exp_[9]=8'h7E; exp_[10]=8'h0D; end
    always @(posedge clk) if (m.io_wr & m.via2_cs) case (m.io_addr[3:0])
        4'h0: begin if (!nofile && m.io_wdata !== tb(nc)) begin bad = bad + 1; if (bad < 6) $display("byte %0d: %02h, sent %02h", nc, m.io_wdata, tb(nc)); end nc = nc + 1; end
        4'hA: stat = m.io_wdata;
        4'hB: begin
            for (z = 0; z < 11; z = z + 1) if (rx[z] !== exp_[z]) begin bad = bad + 1; $display("the drive got %02h for byte %0d, sent %02h", rx[z], z, exp_[z]); end
            if (nrx != 11 || neoi != 11) begin bad = bad + 1; $display("the drive got %0d bytes, EOI at %0d", nrx, neoi); end
            if (nofile ? (stat != 8'h02 || nc != 1) : (stat != 8'h40 || nc != ntx)) begin bad = bad + 1; $display("%0d bytes read, status %02h", nc, stat); end
            if (njd != (jd && jdrom ? 2 : 0)) begin bad = bad + 1; $display("%0d devices found with JiffyDOS", njd); end
            if (!nofile) $display("%0d us per byte read", (t_last - t_first) / 1000 / ntx);
            $display("%s tb_x16_jiffy", bad ? "FAIL" : "PASS"); $finish;
        end
        default: ;
    endcase
    initial begin #(maxms * 1000000); $display("FAIL tb_x16_jiffy timeout: %0d bytes to the drive, %0d read, jd %0d, engine state %0d", nrx, nc, njd, m.jiffy.st); $finish; end
endmodule
