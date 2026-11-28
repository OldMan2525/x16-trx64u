// x16_pixw: VERA's 640x480 picture -> a frame buffer in the DDR2 for the host's pixel layer (pix_layer.v). Circuit of cores/snes/trx/snes_pixw.v
// (line buffer, toggle to the ui_clk side, one MIG write per 128 bit word on the host's e_ port), geometry of the X16:
//   RGB565 (pixel 0 of a word in bits 15:0), 640 x 480, 1280 bytes (0x500) a row, 80 words of 8 pixels a row, four buffers.
//   FB_BASE   byte 0x01900000 (same as the SNES core's FB_BASE; the X16 data region is 0x01000000-0x012FFFFF, below it)
//   FB_STRIDE byte 0x00100000 (1 MiB between buffers; a frame is 600 KiB = 0x96000); buffers at 0x01900000 / 0x01A00000 / 0x01B00000 / 0x01C00000
//   pixel (x, y) of buffer b: byte  FB_BASE + b * FB_STRIDE + y * 1280 + x * 2
// clk is clk_m (25 MHz = the VGA pixel clock): one pixel per clock, `de` marks it, line_start / frame_start come with the first pixel of a line / of
// line 0 (video_vga_x16.v). The picture never stops (the machine's `hold` only gates the CPU side), so no pixel enable is needed.
// A buffer is written line by line; when the last line (479) has been acknowledged by the DDR2 side, latest / seq are updated: the app shows buffer
// latest[1:0] while seq changes. Written for this project (TREX), no upstream code.
`timescale 1ns / 1ps
module x16_pixw #(
    parameter [26:0] FB_BASE_W   = 27'h0C80000,        // 16-bit units: byte 0x01900000 >> 1
    parameter [26:0] FB_STRIDE_W = 27'h0080000         // byte 0x00100000 >> 1
) (
    input  wire         clk,                           // clk_m
    input  wire         rst,
    input  wire [3:0]   vr, vg, vb,
    input  wire         de, line_start, frame_start,
    output wire         quiet,                         // clk: no line is on its way to the DDR2
    output reg          frame_tgl = 1'b0,
    output reg  [7:0]   latest = 8'd0,                 // b7 valid, b1:0 buffer of the newest complete picture
    output reg  [7:0]   seq = 8'd0,
    output reg  [15:0]  overruns = 16'd0,
    input  wire         ui_clk,
    input  wire         ui_rst,
    output reg  [26:0]  e_addr = 27'd0,
    output reg  [2:0]   e_cmd = 3'd0,
    output reg          e_en = 1'b0,
    input  wire         e_rdy,
    output reg  [127:0] e_wdf_data = 128'd0,
    output wire [15:0]  e_wdf_mask,
    output wire         e_wdf_wren
);
    localparam integer WORDS = 80;
    // ------------------------------------------------------------------ clk side
    wire [15:0] pix = {vr, vr[3], vg, vg[3:2], vb, vb[3]};
    reg [9:0]   row = 10'h3FF;
    reg [127:0] acc = 128'd0;
    reg [2:0]   pk = 3'd0;
    reg [6:0]   grp = 7'd0;
    reg         half = 1'b0;
    reg [1:0]   fcnt = 2'd0, fwb = 2'd0;
    (* ram_style = "block" *) reg [127:0] lb [0:255];
    reg         ln_tgl = 1'b0;
    reg [9:0]   ln_row = 10'd0;
    reg [1:0]   ln_wb = 2'd0;
    reg         ln_half = 1'b0;
    reg         waiting_last = 1'b0;
    wire        ack_tgl;
    (* ASYNC_REG = "TRUE" *) reg [1:0] ack_s = 2'b00;
    assign quiet = (ack_s[1] == ln_tgl);
    wire [9:0] row_n = frame_start ? 10'd0 : (line_start ? row + 10'd1 : row);
    wire [2:0] pk_b  = line_start ? 3'd0 : pk;
    wire [6:0] grp_b = line_start ? 7'd0 : grp;
    wire       word_done = de && (pk_b == 3'd7);
    wire       last_word = word_done && (grp_b == WORDS - 1);
    wire [127:0] word = {pix, acc[127:16]};
    always @(posedge clk) begin
        ack_s <= {ack_s[0], ack_tgl};
        row <= row_n;
        if (frame_start) begin fwb <= fcnt; fcnt <= fcnt + 2'd1; waiting_last <= 1'b0; end
        if (de) begin
            acc <= word;
            pk <= pk_b + 3'd1;
            if (word_done) begin
                lb[{half, grp_b}] <= word;
                grp <= grp_b + 7'd1;
            end else grp <= grp_b;
            if (last_word) begin
                if (ack_s[1] != ln_tgl) overruns <= overruns + 16'd1;
                ln_tgl <= ~ln_tgl;
                ln_row <= row_n; ln_wb <= frame_start ? fcnt : fwb; ln_half <= half;
                half <= ~half;
                if (row_n == 10'd479) waiting_last <= 1'b1;
            end
        end
        if (waiting_last && ack_s[1] == ln_tgl) begin
            waiting_last <= 1'b0;
            frame_tgl <= ~frame_tgl;
            latest <= {1'b1, 5'd0, fwb};
            seq <= seq + 8'd1;
        end
        if (rst) begin waiting_last <= 1'b0; end
    end
    // ------------------------------------------------------------------ ui_clk side
    (* ASYNC_REG = "TRUE" *) reg [2:0] ln_s = 3'b000;
    reg         ack_r = 1'b0;
    assign ack_tgl = ack_r;
    reg [127:0] lb_q = 128'd0;
    reg [7:0]   rd_a = 8'd0;
    reg [2:0]   us = 3'd0;
    reg [6:0]   ug = 7'd0;
    reg [9:0]   u_row = 10'd0;
    reg [1:0]   u_wb = 2'd0;
    reg         u_half = 1'b0;
    reg [26:0]  buf_w = 27'd0;
    localparam U_IDLE = 3'd0, U_BASE = 3'd1, U_RD = 3'd2, U_W1 = 3'd3, U_W2 = 3'd4, U_PUT = 3'd5, U_NEXT = 3'd6;
    wire [26:0] row_w = {8'd0, u_row, 9'd0} + {10'd0, u_row, 7'd0};      // row * 640 pixels (16-bit units) = row*512 + row*128
    assign e_wdf_mask = 16'h0000;
    assign e_wdf_wren = e_en & (e_cmd == 3'b000);
    always @(posedge ui_clk) begin
        ln_s <= {ln_s[1:0], ln_tgl};
        lb_q <= lb[rd_a];
        if (ui_rst) begin
            us <= U_IDLE; e_en <= 1'b0;
        end else case (us)
        U_IDLE: if (ln_s[2] != ln_s[1]) begin
            u_row <= ln_row; u_wb <= ln_wb; u_half <= ln_half; ug <= 7'd0;
            us <= U_BASE;
        end
        U_BASE: begin
            buf_w <= FB_BASE_W + (u_wb == 2'd0 ? 27'd0 : u_wb == 2'd1 ? FB_STRIDE_W : u_wb == 2'd2 ? {FB_STRIDE_W[25:0], 1'b0} : {FB_STRIDE_W[25:0], 1'b0} + FB_STRIDE_W);
            us <= U_RD;
        end
        U_RD: begin rd_a <= {u_half, ug}; us <= U_W1; end
        U_W1: us <= U_W2;
        U_W2: begin
            e_wdf_data <= lb_q;
            e_addr <= buf_w + row_w + {17'd0, ug, 3'd0};
            e_cmd <= 3'b000;
            e_en <= 1'b1;
            us <= U_PUT;
        end
        U_PUT: if (e_rdy) begin e_en <= 1'b0; us <= U_NEXT; end
        U_NEXT: begin
            if (ug == WORDS - 1) begin ack_r <= ln_s[2]; us <= U_IDLE; end
            else begin ug <= ug + 7'd1; us <= U_RD; end
        end
        default: us <= U_IDLE;
        endcase
    end
endmodule
