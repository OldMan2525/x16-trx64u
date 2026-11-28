// X16 app ROM window (step 5): the host's dma_win handshake (a toggle per byte, the rest stable until done; dma_addr = byte offset in the host's ROM
// block: CHAR 0x0000, KERNAL 0x2000, BASIC 0x4000) -> the cache's window port (x16_cache.v w_*), so reads/writes are coherent with the CPU's cache
// and the cache needs no flush. Clock `clk` = clk_m (the dma_* signals are stable until done, so the toggle is sampled through 3 FFs).
// Rule (skill 6b): the app writes each 8 KiB image through the BASIC aperture at offset 0 (dma_rom = 1, dma_addr 0x4000..0x5FFF); this module undoes
// the host remap (subtract 0x4000, 13 bit offset) and adds wbadd << 8, so wbadd = slot * 0x20 places 8 KiB slot k at k * 8 KiB; 64 slots = 512 KiB
// rom.bin at DDR2 region offset 0. NOTE wbadd is 11 bit here (slot 63 = 0x7E0 does not fit 8 bit); the reg block must supply 11 bits.
// Accesses with dma_rom = 0 or outside 0x4000..0x5FFF are acknowledged without effect (read data 0).
// The window works with the machine running or held in reset; the cache stays coherent either way (no flush needed).
`timescale 1ns / 1ps
module x16_win (
    input  wire         clk,
    input  wire         rst,
    input  wire         dma_req_tgl,
    input  wire [15:0]  dma_addr,
    input  wire         dma_we,
    input  wire  [7:0]  dma_wdata,
    input  wire         dma_rom,
    input  wire [10:0]  wbadd,
    output reg          dma_done_tgl = 1'b0,
    output reg   [7:0]  dma_rdata = 8'h00,
    output reg          w_req = 1'b0,
    output reg          w_we = 1'b0,
    output reg  [23:0]  w_addr = 24'd0,
    output reg   [7:0]  w_wdata = 8'd0,
    input  wire  [7:0]  w_rdata,
    input  wire         w_ack
);
    (* ASYNC_REG = "TRUE" *) reg [2:0] rs = 3'b000;
    reg busy = 1'b0;
    wire ev = rs[2] != rs[1];
    wire in_rng = dma_rom && dma_addr[15:13] == 3'b010;
    wire [12:0] off = dma_addr[12:0];                    // dma_addr - 0x4000
    always @(posedge clk) begin
        rs <= {rs[1:0], dma_req_tgl};
        if (rst) begin w_req <= 1'b0; busy <= 1'b0; rs <= {3{dma_req_tgl}}; dma_done_tgl <= dma_req_tgl; end
        else begin
            if (ev && !busy) begin
                if (in_rng) begin
                    busy <= 1'b1; w_req <= 1'b1; w_we <= dma_we; w_wdata <= dma_wdata;
                    w_addr <= {11'd0, off} + {5'd0, wbadd, 8'd0};
                end else begin dma_rdata <= 8'h00; dma_done_tgl <= ~dma_done_tgl; end
            end
            if (busy && w_ack) begin
                w_req <= 1'b0; busy <= 1'b0; dma_rdata <= w_rdata; dma_done_tgl <= ~dma_done_tgl;
            end
        end
    end
endmodule
