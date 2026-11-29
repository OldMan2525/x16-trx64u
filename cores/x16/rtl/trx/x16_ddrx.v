// X16 DDR2 side (ui_clk 75 MHz, the host's engine client e_*; same contract as cores/c64scpu/c64scpu_ddrx.v: a command is taken when `en && rdy`,
// a write offers command and 128 bit data at once with a byte mask (1 = not written), read data comes on rd_valid in order). Two jobs, each a toggle
// request from the core clock and a toggle back:
//   S  line fetch  (x16_cache.v)  line n at X16_BASE + 16 n,  result `fill`, `s_done_tgl`
//   SW byte write  (x16_cache.v)  byte a at X16_BASE + a,     `sw_done_tgl` once the controller took command and data
//   SD line job   (x16_sdmv)      line n (UNCACHED, the SD card's staging sector), read: result `sd_rdata`, or a full 16 byte write; `sd_done_tgl` when the
//                                 line is in (read) or controller took command and data (write). Served after S (the CPU's fills never wait for more than one SD line).
// Writes first, then fetches, then the SD line. `fill` is stable >= 8 ui clocks after its toggle (GAP) so the 25 MHz side copies it after its 3-FF synchroniser.
// DDR2 REGION: X16_BASE_W is a 16-bit WORD address: 27'h0800000 = byte 0x01000000. Same place as the SNES core's ROM block and the REU window
// (0x01000000): only one core is loaded at a time, the frame buffer (host pixel layer, written via the general port, SNES FB_BASE 0x01900000 /
// the host's own FB) is above it, and c64scpu's 0x01C00000/0x02000000 areas are not touched. Used: 0x01000000 + 0x000000..0x2FFFFF (3 MiB: ROM 512 KiB,
// low RAM at +0x80000, banked RAM at +0x100000), i.e. 0x01000000-0x012FFFFF; the app reaches it in its 26-bit window (< 64 MiB) for the ROM load.
// `wren` is `en` of a write (layer2 forwards it as e_wdf_wren together with wdata/wmask).
`timescale 1ns / 1ps
module x16_ddrx #(
    parameter [26:0] X16_BASE_W = 27'h0800000
) (
    input  wire         ui_clk,
    input  wire         ui_rst,
    input  wire         s_req_tgl,
    input  wire [19:0]  s_req_line,
    output reg          s_done_tgl = 1'b0,
    input  wire         sw_req_tgl,
    input  wire [23:0]  sw_req_addr,
    input  wire  [7:0]  sw_req_data,
    output reg          sw_done_tgl = 1'b0,
    input  wire         sd_req_tgl,
    input  wire [19:0]  sd_req_line,
    input  wire         sd_req_we,
    input  wire [127:0] sd_req_data,
    output reg          sd_done_tgl = 1'b0,
    output reg  [127:0] sd_rdata = 128'd0,
    output reg  [127:0] fill = 128'd0,
    output reg          owns = 1'b0,
    output reg          en = 1'b0,
    output reg  [2:0]   cmd = 3'b001,
    output reg  [26:0]  addr = 27'd0,
    output reg  [127:0] wdata = 128'd0,
    output reg  [15:0]  wmask = 16'hFFFF,
    output wire         wren,
    input  wire         rdy,
    input  wire         rd_valid,
    input  wire [127:0] rd_data
);
    assign wren = en && cmd == 3'b000;
    (* ASYNC_REG = "TRUE" *) reg [2:0] ss = 3'b000, sws = 3'b000, sds = 3'b000;
    wire sd_ev = sds[2] != sds[1];
    reg sd_pend = 1'b0;
    wire s_ev  = ss[2]  != ss[1];
    wire sw_ev = sws[2] != sws[1];
    reg s_pend = 1'b0, sw_pend = 1'b0;
    localparam S_IDLE = 2'd0, S_ISSUE = 2'd1, S_WAIT = 2'd2, S_GAP = 2'd3;
    reg [1:0] st = S_IDLE;
    reg [1:0] who = 2'd0;                            // 0 S, 1 SW, 2 SD
    reg [3:0] gap = 4'd0;
    always @(posedge ui_clk) begin
        ss <= {ss[1:0], s_req_tgl};
        sws <= {sws[1:0], sw_req_tgl};
        sds <= {sds[1:0], sd_req_tgl};
        if (sd_ev) sd_pend <= 1'b1;
        if (s_ev) s_pend <= 1'b1;
        if (sw_ev) sw_pend <= 1'b1;
        if (ui_rst) begin
            st <= S_IDLE; en <= 1'b0; owns <= 1'b0;
            // requests that came meanwhile are kept; an open command is asked again (as c64scpu_ddrx)
            if (st == S_ISSUE || st == S_WAIT) begin if (who == 2'd1) sw_pend <= 1'b1; else if (who == 2'd2) sd_pend <= 1'b1; else s_pend <= 1'b1; end
        end else case (st)
            S_IDLE:
                if (sw_pend) begin
                    who <= 2'd1; sw_pend <= 1'b0; cmd <= 3'b000; en <= 1'b1; owns <= 1'b1;
                    addr  <= X16_BASE_W + {4'd0, sw_req_addr[23:4], 3'b000};
                    wdata <= {16{sw_req_data}};
                    wmask <= ~(16'h0001 << sw_req_addr[3:0]);
                    st <= S_ISSUE;
                end else if (s_pend) begin
                    who <= 2'd0; s_pend <= 1'b0; cmd <= 3'b001; en <= 1'b1; owns <= 1'b1;
                    addr <= X16_BASE_W + {4'd0, s_req_line, 3'b000};
                    wmask <= 16'hFFFF;
                    st <= S_ISSUE;
                end else if (sd_pend) begin
                    who <= 2'd2; sd_pend <= 1'b0; cmd <= sd_req_we ? 3'b000 : 3'b001; en <= 1'b1; owns <= 1'b1;
                    addr <= X16_BASE_W + {4'd0, sd_req_line, 3'b000};
                    wdata <= sd_req_data;
                    wmask <= sd_req_we ? 16'h0000 : 16'hFFFF;
                    st <= S_ISSUE;
                end
            S_ISSUE: if (rdy) begin
                en <= 1'b0; owns <= 1'b0;
                if (who == 2'd1) begin sw_done_tgl <= ~sw_done_tgl; st <= S_IDLE; end
                else if (who == 2'd2 && cmd == 3'b000) begin sd_done_tgl <= ~sd_done_tgl; st <= S_IDLE; end
                else st <= S_WAIT;
            end
            S_WAIT: if (rd_valid) begin
                if (who == 2'd2) begin sd_rdata <= rd_data; sd_done_tgl <= ~sd_done_tgl; end
                else begin fill <= rd_data; s_done_tgl <= ~s_done_tgl; end
                gap <= 4'd0; st <= S_GAP;
            end
            default: begin
                gap <= gap + 4'd1;
                if (gap == 4'd7) st <= S_IDLE;
            end
        endcase
    end
endmodule
