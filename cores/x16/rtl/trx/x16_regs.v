// x16_regs: the register block the app sees at its core window (cw_*, cpu_clk), shape of snes_regs.v. Outputs are crossed into
// clk_m (m_*, 2-flop; multi-bit quasi-static values need two agreeing samples), status inputs (clk_m domain) are sampled the same way.
//   000-003 ID      "X16_" (byte 0 = 'X')
//   0A0 CTRL RW     b0 reset hold (1 after reset), b1 cpu_sel (0 = 65C02), b2 speed (0 = 8 MHz), b7:b2 -> speed code {b7,b2}: 0 = 8, 1 = 10, 2/3 = 20 MHz (experimental), b3 pause, b4 run (ROM loaded), b6:5 high RAM size (0 = 512K, 1 = 1M, 2/3 = 2M; applied at reset)
//   0A2 OPT RW   b0 VERA pacing (1 = a CPU access to VERA $9F20-$9F3F waits until 12 clk_m have passed since the previous one; 0 = off, the default; x16_bus vpace_en)
//   0A3 VID RW   b0 60 Hz raster (1 = NTSC / PAL-60 family: the idle raster the host's A/V port and menu lock to is 501 x 263 dots, 0 = 504 x 312); reset 1. Own register (not reg_bind'ed: a bound register is rewritten from its settings at every commit), written by the app's Video system op
//   0A4-0A5 WBADD RW  14 bit window address (low byte, then bits 13:8 in the high byte): added to the window offset bits 15:8, so the BASIC block
//                     (8 KiB at offset 0) lands at WBADD * 256 of the core DDR2 region: ROM 0, low RAM 0x080000 (WBADD 0x800 + cpu addr / 256; $0002-$01FF = zero page, served by x16_bus), banked RAM 0x100000 + bank * 8K (WBADD 0x1000 + bank * 0x20)
//   0B0-0B1 ADDR R   CPU address bus (a sample);  0B4-0B7 DEV_CYC R;  0B8-0BB N_HIT R;  0BC-0BF N_MISS R   (32 bit, byte 0 first;
//                    reading byte 0 of a group snapshots it so the four bytes belong together)
//   00C FEAT R   b0 = 1: the SD size register counts 512 byte sectors
//   180 SD_MOUNT RW b0 card present;  184-187 SD_SIZE RW  sectors, little endian                      (the app owns both)
//   1A0 MBOX_STATUS R  b0 pending, b1 write, b2 unit (0), b7:4 request tag;  1A4-1A7 MBOX_LBA R  little endian (valid while pending)
//   1A8 MBOX_DONE W   answers the pending request when b7:4 = its tag (the tag is compared in clk_m, against the live one)
//   0E0 MOUSE_DX W (signed, staged; right +), 0E1 MOUSE_DY W (signed, USB convention: down +; the write commits the pair: toggle into clk_m), 0E2 MOUSE_BTN RW (b0 left, b1 right, b2 middle); 0E0-0E2 read back
//   0F4-0F5 PAD1, 0F6-0F7 PAD2  RW  16 bit pad word; the low byte waits in a staging register, the write of the high byte commits.
`timescale 1ns / 1ps
module x16_regs (
    input  wire        clk,                 // cpu_clk
    input  wire        we,
    input  wire        re,
    input  wire [16:0] addr,
    input  wire [7:0]  wdata,
    output wire [7:0]  rdata,
    output wire        ack,
    input  wire        clk_m,
    output wire        m_reset, m_cpu_sel, m_hold, m_run,
    output wire        m_vpace,
    output wire        v60,                 // cpu_clk level (VID b0): the idle raster / A/V standard; synchronised into sys_clk by x16_top
    output wire [1:0]  m_speed,
    output wire [1:0]  m_ram_size,
    output wire [13:0] m_wbadd,
    output wire [15:0] m_pad1, m_pad2,
    output wire        m_ms_stb,               // clk_m: one pulse per committed pair
    output wire [7:0]  m_ms_dx, m_ms_dy,       // valid with (and after) the pulse
    output wire [2:0]  m_ms_btn,
    output wire        m_sd_present,
    output wire [31:0] m_sd_sectors,
    input  wire        sd_pend, sd_wr,         // clk_m
    input  wire [3:0]  sd_seq,
    input  wire [31:0] sd_lba,
    output reg         sd_ack_tgl = 1'b0,      // cpu_clk toggle, sd_ack_tag stable before it
    output reg  [3:0]  sd_ack_tag = 4'd0,
    input  wire [15:0] st_addr,
    input  wire [31:0] st_dev_cyc, st_hit, st_miss,
    input  wire        st_paused            // clk_m: the machine is really held (app pause OR the host's halt for the menu)
);
    wire [3:0] page = addr[15:12];
    wire [11:0] off = addr[11:0];
    wire sel = !addr[16] && page == 4'h0;
    reg [7:0] ctrl = 8'h01; reg opt = 1'b0; reg vid60 = 1'b1;
    reg [13:0] wb = 14'd0;
    reg mnt = 1'b0; reg [31:0] szr = 32'd0;
    reg [15:0] p1 = 16'd0, p2 = 16'd0; reg [7:0] s1 = 8'd0, s2 = 8'd0;
    reg [7:0] msx_s = 8'd0, msx = 8'd0, msy = 8'd0; reg [2:0] mbt = 3'd0; reg mtgl = 1'b0;
    always @(posedge clk) if (we && sel) begin
        case (off)
            12'h0E0: msx_s <= wdata;
            12'h0E1: begin msx <= msx_s; msy <= wdata; mtgl <= ~mtgl; end
            12'h0E2: mbt <= wdata[2:0];
            12'h0A0: ctrl <= wdata;
            12'h0A2: opt <= wdata[0];
            12'h0A3: vid60 <= wdata[0];
            12'h0A4: wb[7:0] <= wdata;
            12'h0A5: wb[13:8] <= wdata[5:0];
            12'h180: mnt <= wdata[0];
            12'h184: szr[7:0] <= wdata;
            12'h185: szr[15:8] <= wdata;
            12'h186: szr[23:16] <= wdata;
            12'h187: szr[31:24] <= wdata;
            12'h1A8: begin sd_ack_tag <= wdata[7:4]; sd_ack_tgl <= ~sd_ack_tgl; end
            12'h0F4: s1 <= wdata;
            12'h0F5: p1 <= {wdata, s1};
            12'h0F6: s2 <= wdata;
            12'h0F7: p2 <= {wdata, s2};
            default: ;
        endcase
    end
    // ---- cpu_clk -> clk_m: 2-flop for bits, two agreeing samples for words
    reg [7:0] c_a = 8'd1, c_b = 8'd1;
    always @(posedge clk_m) begin c_a <= {ctrl[7], ctrl[6:5], ctrl[4], ctrl[3], ctrl[2], ctrl[1], ctrl[0]}; c_b <= c_a; end
    // CTRL b3 reads back the PAUSED state in effect in the machine domain (app pause or host halt: the app's freeze waits for it): clk_m -> clk, 2 flops
    reg [1:0] hold_bk = 2'b00;
    always @(posedge clk) hold_bk <= {hold_bk[0], st_paused};
    (* ASYNC_REG = "TRUE" *) reg [1:0] vp_s = 2'b00;       // OPT b0: 2 flops into clk_m
    always @(posedge clk_m) vp_s <= {vp_s[0], opt};
    assign m_vpace = vp_s[1];
    assign v60 = vid60;
    wire c_b7; wire c_b2;
    assign {c_b7, m_ram_size, m_run, m_hold, c_b2, m_cpu_sel, m_reset} = c_b;
    assign m_speed = {c_b7, c_b2};
    reg [78:0] x_a = 0, x_b = 0, x_c = 0, x_v = 0;
    always @(posedge clk_m) begin
        x_a <= {mnt, szr, wb, p1, p2}; x_b <= x_a; x_c <= x_b;
        if (x_b == x_c) x_v <= x_b;
    end
    assign m_sd_present = x_v[78]; assign m_sd_sectors = x_v[77:46];
    assign m_wbadd = x_v[45:32]; assign m_pad1 = x_v[31:16]; assign m_pad2 = x_v[15:0];
    // mouse: the pair is stable long before the toggle reaches clk_m (3 flops); the buttons use two agreeing samples
    (* ASYNC_REG = "TRUE" *) reg [2:0] mt_s = 3'b000; reg [7:0] mdx = 8'd0, mdy = 8'd0; reg mstb = 1'b0;
    (* ASYNC_REG = "TRUE" *) reg [2:0] mb_a = 3'd0, mb_b = 3'd0; reg [2:0] mb_c = 3'd0, mb_v = 3'd0;
    always @(posedge clk_m) begin
        mt_s <= {mt_s[1:0], mtgl}; mstb <= mt_s[2] ^ mt_s[1];
        if (mt_s[2] ^ mt_s[1]) begin mdx <= msx; mdy <= msy; end
        mb_a <= mbt; mb_b <= mb_a; mb_c <= mb_b; if (mb_b == mb_c) mb_v <= mb_b;
    end
    assign m_ms_stb = mstb; assign m_ms_dx = mdx; assign m_ms_dy = mdy; assign m_ms_btn = mb_v;
    // ---- clk_m -> cpu_clk: status
    reg [111:0] y_a = 0, y_b = 0, y_c = 0, y_v = 0;
    always @(posedge clk) begin
        y_a <= {st_addr, st_dev_cyc, st_hit, st_miss}; y_b <= y_a; y_c <= y_b;
        if (y_b == y_c) y_v <= y_b;
    end
    // mailbox: {pend, wr, seq, lba} change together in clk_m; three agreeing samples
    reg [37:0] z_a = 0, z_b = 0, z_c = 0, z_v = 0;
    always @(posedge clk) begin
        z_a <= {sd_pend, sd_wr, sd_seq, sd_lba}; z_b <= z_a; z_c <= z_b;
        if (z_b == z_c) z_v <= z_b;
    end
    reg [111:0] snap = 0;
    reg [7:0] q = 8'd0; reg ack_r = 1'b0;
    wire [31:0] v_miss = snap[31:0], v_hit = snap[63:32], v_dev = snap[95:64]; wire [15:0] v_addr = snap[111:96];
    always @(posedge clk) begin
        ack_r <= 1'b0;
        if (re | we) ack_r <= 1'b1;
        if (re) q <= 8'd0;
        if (re && sel) begin
            case (off)
                12'h000: q <= "X"; 12'h001: q <= "1"; 12'h002: q <= "6"; 12'h003: q <= "_";
                12'h00C: q <= 8'h01;
                12'h180: q <= {7'd0, mnt};
                12'h184: q <= szr[7:0]; 12'h185: q <= szr[15:8]; 12'h186: q <= szr[23:16]; 12'h187: q <= szr[31:24];
                12'h1A0: q <= {z_v[35:32], 1'b0, 1'b0, z_v[36], z_v[37]};
                12'h1A4: q <= z_v[7:0]; 12'h1A5: q <= z_v[15:8]; 12'h1A6: q <= z_v[23:16]; 12'h1A7: q <= z_v[31:24];
                12'h0A0: q <= {ctrl[7:4], hold_bk[1], ctrl[2:0]};
                12'h0A2: q <= {7'd0, opt};
                12'h0A3: q <= {7'd0, vid60};
                12'h0A4: q <= wb[7:0]; 12'h0A5: q <= {2'd0, wb[13:8]};
                12'h0B0: begin snap[111:96] <= y_v[111:96]; q <= y_v[103:96]; end
                12'h0B1: q <= v_addr[15:8];
                12'h0B4: begin snap[95:64] <= y_v[95:64]; q <= y_v[71:64]; end
                12'h0B5: q <= v_dev[15:8]; 12'h0B6: q <= v_dev[23:16]; 12'h0B7: q <= v_dev[31:24];
                12'h0B8: begin snap[63:32] <= y_v[63:32]; q <= y_v[39:32]; end
                12'h0B9: q <= v_hit[15:8]; 12'h0BA: q <= v_hit[23:16]; 12'h0BB: q <= v_hit[31:24];
                12'h0BC: begin snap[31:0] <= y_v[31:0]; q <= y_v[7:0]; end
                12'h0BD: q <= v_miss[15:8]; 12'h0BE: q <= v_miss[23:16]; 12'h0BF: q <= v_miss[31:24];
                12'h0E0: q <= msx_s; 12'h0E1: q <= msy; 12'h0E2: q <= {5'd0, mbt};
                12'h0F4: q <= p1[7:0]; 12'h0F5: q <= p1[15:8]; 12'h0F6: q <= p2[7:0]; 12'h0F7: q <= p2[15:8];
                default: ;
            endcase
        end
    end
    assign rdata = q; assign ack = ack_r;
endmodule
