// x16_sdmv: moves the SD card's 512 byte buffer (x16_sd) to and from the staging sector in the core's DDR2 region, 32 lines of 128 bit, one at a time,
// UNCACHED, through the third job of x16_ddrx (toggle handshake as x16_cache's s_*/sw_*): the staging sector is written by the app straight into DDR2
// (its own window), so a line served from x16_cache could be stale, and the CPU never touches the sector. Replaces the line mover of zxn_mem.
//   sd_start/sd_to_ddr/sd_k/sd_we/sd_wdata/sd_rdata/sd_done: the contract of zxn_sd (sd_rdata is the buffer's line sd_k, complete 20 clocks after sd_k changed;
//   a line written into the buffer (sd_we) takes 17 clocks to go in).
//   STAGE_LINE = staging sector as a line number in the region (byte offset 0x380000 / 16).
// A write to DDR2 counts as done when the controller took command and data (x16_ddrx); the mailbox announces the block after the last one.
`timescale 1ns / 1ps
module x16_sdmv #(
    parameter [19:0] STAGE_LINE = 20'h38000
) (
    input  wire         clk,
    input  wire         rst,
    input  wire         sd_start,
    input  wire         sd_to_ddr,
    output reg          sd_done = 1'b0,
    output reg  [4:0]   sd_k = 5'd0,
    output reg          sd_we = 1'b0,
    output reg  [127:0] sd_wdata = 128'd0,
    input  wire [127:0] sd_rdata,
    // x16_ddrx job (clk domain; req_we/req_data stable from before the toggle to the done toggle)
    output reg          q_req_tgl = 1'b0,
    output reg  [19:0]  q_req_line = 20'd0,
    output reg          q_req_we = 1'b0,
    output reg  [127:0] q_req_data = 128'd0,
    input  wire         q_done_tgl,
    input  wire [127:0] q_rdata
);
    (* ASYNC_REG = "TRUE" *) reg [2:0] dn = 3'b000;
    wire dn_ev = dn[2] != dn[1];
    reg [2:0] st = 3'd0;
    reg       dir = 1'b0;
    reg [5:0] w = 6'd0;
    localparam S_IDLE = 3'd0, S_RD = 3'd1, S_REQ = 3'd2, S_WAIT = 3'd3, S_NEXT = 3'd4, S_PUT = 3'd5;
    always @(posedge clk) begin
        dn <= {dn[1:0], q_done_tgl};
        sd_done <= 1'b0; sd_we <= 1'b0;
        if (rst) begin st <= S_IDLE; sd_k <= 5'd0; end
        else case (st)
        S_IDLE: if (sd_start) begin dir <= sd_to_ddr; sd_k <= 5'd0; w <= 6'd0; st <= sd_to_ddr ? S_RD : S_REQ; end
        S_RD: begin                                   // buffer -> DDR2: wait until the card has read line sd_k out of its buffer
            w <= w + 6'd1;
            if (w == 6'd24) begin q_req_data <= sd_rdata; q_req_line <= STAGE_LINE + {15'd0, sd_k}; q_req_we <= 1'b1; st <= S_REQ; end
        end
        S_REQ: begin
            if (!dir) begin q_req_line <= STAGE_LINE + {15'd0, sd_k}; q_req_we <= 1'b0; end
            q_req_tgl <= ~q_req_tgl; st <= S_WAIT;
        end
        S_WAIT: if (dn_ev) begin
            if (dir) st <= S_NEXT;
            else begin sd_wdata <= q_rdata; sd_we <= 1'b1; w <= 6'd0; st <= S_PUT; end
        end
        S_PUT: begin                                  // DDR2 -> buffer: the card takes 17 clocks per line
            w <= w + 6'd1;
            if (w == 6'd20) st <= S_NEXT;
        end
        default: begin                                // S_NEXT
            w <= 6'd0;
            if (sd_k == 5'd31) begin sd_done <= 1'b1; sd_k <= 5'd0; st <= S_IDLE; end
            else begin sd_k <= sd_k + 5'd1; st <= dir ? S_RD : S_REQ; end
        end
        endcase
    end
endmodule
