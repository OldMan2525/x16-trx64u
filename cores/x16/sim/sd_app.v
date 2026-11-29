// sd_app: bench model of the host app's SD service (coreapp sectors.h contract) on the x16_regs bus (cpu_clk): sets SD_MOUNT/SD_SIZE, polls MBOX_STATUS, reads
// MBOX_LBA, then (after `lat` clocks of think time) moves the sector between the file (read) or an overlay (written sectors) and the DDR2 staging sector
// (backdoor into the DDR2 model's array: stg_*), and writes MBOX_DONE with the tag. +sd=<image file> (raw 512 byte sectors; size = file size). +badtag=1: a
// wrong-tag answer goes out first, `lat` clocks BEFORE the staging sector is filled (the card must ignore it). Image sectors are read from the file on demand.
`timescale 1ns / 1ps
module sd_app #(parameter integer LAT = 3000) (
    input  wire         clk,
    input  wire         en,
    output reg          we = 1'b0, re = 1'b0,
    output reg  [16:0]  addr = 17'd0,
    output reg  [7:0]   wdata = 8'd0,
    input  wire [7:0]   rdata,
    output reg  [4:0]   stg_k = 5'd0,
    output reg          stg_we = 1'b0,
    output reg  [127:0] stg_wline = 128'd0,
    input  wire [127:0] stg_rline,
    output integer      n_reads = 0, n_writes = 0, n_bad = 0,
    output reg          mounted = 1'b0
);
    reg [1023:0] fname; integer fd = 0, fsz = 0, ok;
    integer badtag = 0;
    reg [7:0] sec [0:511];
    reg [31:0] ovl_lba [0:15]; reg [7:0] ovl [0:16*512-1]; integer n_ovl = 0;
    reg [127:0] tl; reg [7:0] v; reg [7:0] st; reg [31:0] lba; integer i, k, j, o, found;
    task rdr(input [11:0] a); begin
        @(posedge clk); addr <= {5'd0, a}; re <= 1; @(posedge clk); re <= 0; @(posedge clk); @(posedge clk); @(posedge clk); v = rdata; end endtask
    task wrr(input [11:0] a, input [7:0] d); begin
        @(posedge clk); addr <= {5'd0, a}; wdata <= d; we <= 1; @(posedge clk); we <= 0; @(posedge clk); end endtask
    initial begin
        if (!$value$plusargs("badtag=%d", badtag)) badtag = 0;
        if ($value$plusargs("sd=%s", fname)) begin
            fd = $fopen(fname, "rb"); ok = $fseek(fd, 0, 2); fsz = $ftell(fd);
            repeat (50) @(posedge clk);
            rdr(12'h00C); if (v[0] !== 1'b1) $display("sd_app: FEAT b0 not set (%h)", v);
            wrr(12'h184, fsz / 512); wrr(12'h185, (fsz / 512) >> 8); wrr(12'h186, (fsz / 512) >> 16); wrr(12'h187, (fsz / 512) >> 24);
            wrr(12'h180, 8'h01); mounted = 1;
            forever begin
                repeat (40) @(posedge clk);
                if (en) begin
                    rdr(12'h1A0); st = v;
                    if (st[0]) begin
                        rdr(12'h1A4); lba[7:0] = v; rdr(12'h1A5); lba[15:8] = v; rdr(12'h1A6); lba[23:16] = v; rdr(12'h1A7); lba[31:24] = v;
                        if (badtag) begin wrr(12'h1A8, {st[7:4] ^ 4'h8, 4'h0}); n_bad = n_bad + 1; repeat (LAT) @(posedge clk); end
                        else repeat (LAT) @(posedge clk);
                        if (st[1]) begin                       // write: staging sector -> overlay
                            found = -1; for (j = 0; j < n_ovl; j = j + 1) if (ovl_lba[j] == lba) found = j;
                            if (found < 0) begin found = n_ovl; ovl_lba[n_ovl] = lba; n_ovl = n_ovl + 1; end
                            for (k = 0; k < 32; k = k + 1) begin
                                stg_k <= k; @(posedge clk); @(posedge clk); #1;
                                for (i = 0; i < 16; i = i + 1) ovl[found * 512 + k * 16 + i] = stg_rline[8 * i +: 8];
                            end
                            n_writes = n_writes + 1;
                        end else begin                         // read: file/overlay -> staging sector
                            found = -1; for (j = 0; j < n_ovl; j = j + 1) if (ovl_lba[j] == lba) found = j;
                            if (found >= 0) for (i = 0; i < 512; i = i + 1) sec[i] = ovl[found * 512 + i];
                            else begin
                                for (i = 0; i < 512; i = i + 1) sec[i] = 8'h00;
                                if (lba * 512 < fsz) begin ok = $fseek(fd, lba * 512, 0); ok = $fread(sec, fd); end
                            end
                            for (k = 0; k < 32; k = k + 1) begin
                                for (i = 0; i < 16; i = i + 1) tl[8 * i +: 8] = sec[k * 16 + i];
                                stg_k <= k; stg_wline <= tl; stg_we <= 1; @(posedge clk); stg_we <= 0; @(posedge clk);
                            end
                            n_reads = n_reads + 1;
                        end
                        wrr(12'h1A8, {st[7:4], 4'h0});
                    end
                end
            end
        end
    end
endmodule
