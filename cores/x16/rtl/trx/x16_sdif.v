// x16_sdif: the SD card block of the machine (clk_m): x16_sd (the card on VERA's SPI pins), x16_sdmv (staging sector <-> buffer through x16_ddrx's third job)
// and the app's answer: MBOX_DONE arrives from cpu_clk (x16_regs) as a toggle with its tag; the tag is compared HERE with the live request tag (mb_seq), so an
// answer to a request the card has given up (CMD12, deselect, a newer request) is dropped however late it comes.
`timescale 1ns / 1ps
module x16_sdif #(
    parameter integer GRACE = 1250000               // x16_sd.v
) (
    input  wire         clk,
    input  wire         rst,
    input  wire         spi_sck, spi_mosi, spi_ss_n,
    output wire         spi_miso,
    output wire         hold,                       // the machine stands when the app has not answered for GRACE clocks
    input  wire         sd_present,
    input  wire [31:0]  sd_sectors,
    output wire         sd_pend, sd_wr,
    output wire [3:0]   sd_seq,
    output wire [31:0]  sd_lba,
    input  wire         sd_ack_tgl,
    input  wire [3:0]   sd_ack_tag,
    output wire         q_req_tgl,
    output wire [19:0]  q_req_line,
    output wire         q_req_we,
    output wire [127:0] q_req_data,
    input  wire         q_done_tgl,
    input  wire [127:0] q_rdata
);
    (* ASYNC_REG = "TRUE" *) reg [2:0] ak = 3'b000;
    always @(posedge clk) ak <= {ak[1:0], sd_ack_tgl};
    wire sd_ack = (ak[2] != ak[1]) && (sd_ack_tag == sd_seq);
    wire sd_start, sd_to_ddr, sd_done, sd_we_l; wire [4:0] sd_k; wire [127:0] sd_wd, sd_rd;
    x16_sd #(.GRACE(GRACE)) sdcard (.clk(clk), .rst(rst), .sck(spi_sck), .mosi(spi_mosi), .ss_n(spi_ss_n), .miso(spi_miso), .present(sd_present), .sectors(sd_sectors),
        .mb_pend(sd_pend), .mb_wr(sd_wr), .mb_lba(sd_lba), .mb_seq(sd_seq), .mb_ack(sd_ack),
        .sd_start(sd_start), .sd_to_ddr(sd_to_ddr), .sd_done(sd_done), .sd_k(sd_k), .sd_we(sd_we_l), .sd_wdata(sd_wd), .sd_rdata(sd_rd),
        .busy(), .hold(hold), .st_reads(), .st_writes(), .st_last_cmd());
    x16_sdmv sdmv (.clk(clk), .rst(rst), .sd_start(sd_start), .sd_to_ddr(sd_to_ddr), .sd_done(sd_done), .sd_k(sd_k), .sd_we(sd_we_l),
        .sd_wdata(sd_wd), .sd_rdata(sd_rd), .q_req_tgl(q_req_tgl), .q_req_line(q_req_line), .q_req_we(q_req_we), .q_req_data(q_req_data),
        .q_done_tgl(q_done_tgl), .q_rdata(q_rdata));
endmodule
