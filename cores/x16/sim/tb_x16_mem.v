// step 5 bench: host dma_win address behaviour -> x16_win -> x16_cache -> x16_ddrx -> DDR2 model (variable latency, ready 3/4 of clocks)
`timescale 1ns / 1ps
module tb_x16_mem;
    reg clk = 0, ui = 0, hclk = 0;           // clk_m 25 MHz, ui_clk 75 MHz, host C64 clk ~31.5 MHz
    always #20 clk = ~clk;
    always #6.667 ui = ~ui;
    always #15.9 hclk = ~hclk;
    reg rst = 1;
    // CPU port
    reg mem_req = 0, mem_we = 0; reg [23:0] mem_addr = 0; reg [7:0] mem_wdata = 0;
    wire [7:0] mem_rdata; wire mem_ack;
    // window
    reg dma_req_tgl = 0, dma_we = 0, dma_rom = 0; reg [15:0] dma_addr = 0; reg [7:0] dma_wdata = 0; reg [13:0] wbadd = 0;
    wire dma_done_tgl; wire [7:0] dma_rdata;
    wire w_req, w_we, w_ack; wire [23:0] w_addr; wire [7:0] w_wdata, w_rdata;
    x16_win win (.clk(clk), .rst(rst), .dma_req_tgl(dma_req_tgl), .dma_addr(dma_addr), .dma_we(dma_we), .dma_wdata(dma_wdata),
        .dma_rom(dma_rom), .wbadd(wbadd), .dma_done_tgl(dma_done_tgl), .dma_rdata(dma_rdata),
        .w_req(w_req), .w_we(w_we), .w_addr(w_addr), .w_wdata(w_wdata), .w_rdata(w_rdata), .w_ack(w_ack), .z_req(), .z_addr(), .z_we(), .z_wdata(), .z_rdata(8'd0), .z_ack(1'b0));
    wire s_req_tgl, s_done_tgl, sw_req_tgl, sw_done_tgl; wire [19:0] s_req_line; wire [127:0] fill;
    wire [23:0] sw_req_addr; wire [7:0] sw_req_data; wire [31:0] n_hit, n_miss;
    x16_cache dut (.clk(clk), .rst(rst), .flush(1'b0), .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata),
        .mem_rdata(mem_rdata), .mem_ack(mem_ack), .w_req(w_req), .w_we(w_we), .w_addr(w_addr), .w_wdata(w_wdata), .w_rdata(w_rdata), .w_ack(w_ack),
        .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl), .fill(fill),
        .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data), .sw_done_tgl(sw_done_tgl), .n_hit(n_hit), .n_miss(n_miss));
    wire owns, e_en, e_rdy, e_wren, e_rdv; wire [2:0] e_cmd; wire [26:0] e_addr; wire [127:0] e_wd, e_rd; wire [15:0] e_mask;
    x16_ddrx ddrx (.ui_clk(ui), .ui_rst(1'b0), .sd_req_tgl(1'b0), .sd_req_line(20'd0), .sd_req_we(1'b0), .sd_req_data(128'd0), .sd_done_tgl(), .sd_rdata(), .s_req_tgl(s_req_tgl), .s_req_line(s_req_line), .s_done_tgl(s_done_tgl),
        .sw_req_tgl(sw_req_tgl), .sw_req_addr(sw_req_addr), .sw_req_data(sw_req_data), .sw_done_tgl(sw_done_tgl), .fill(fill),
        .owns(owns), .en(e_en), .cmd(e_cmd), .addr(e_addr), .wdata(e_wd), .wmask(e_mask), .wren(e_wren), .rdy(e_rdy), .rd_valid(e_rdv), .rd_data(e_rd));
    snes_ddr2c #(.BASE(32'h01000000)) ddr (.ui_clk(ui), .c_addr(e_addr), .c_cmd(e_cmd), .c_en(e_en), .c_rdy(e_rdy), .c_wdf_data(e_wd),
        .c_wdf_mask(e_mask), .c_wdf_wren(e_wren), .c_rd_data(e_rd), .c_rd_valid(e_rdv));

    reg [7:0] ref_m [0:4194303];
    integer errs = 0, i, j, seed = 7, t0, cyc = 0;
    always @(posedge clk) cyc <= cyc + 1;
    function [7:0] pat(input integer k); pat = (k * 8'd37) ^ (k >> 8) ^ (k >> 3) ^ 8'h5A; endfunction

    // host side: app offset -> host dma_addr (BASIC block at 0x4000, dma_rom = 1), toggle handshake on the host clock
    task app_xfer(input we, input [12:0] off, input [7:0] d, output [7:0] q);
        begin
            @(posedge hclk); dma_rom <= 1; dma_addr <= 16'h4000 + off; dma_we <= we; dma_wdata <= d;
            @(posedge hclk); dma_req_tgl <= ~dma_req_tgl; @(posedge hclk);
            while (dma_done_tgl !== dma_req_tgl) @(posedge hclk);
            q = dma_rdata;
        end
    endtask
    task cpu(input we, input [23:0] a, input [7:0] d, output [7:0] q, output integer n);
        begin
            @(posedge clk); mem_req <= 1; mem_we <= we; mem_addr <= a; mem_wdata <= d; n = 1;
            @(posedge clk); while (!mem_ack) begin @(posedge clk); n = n + 1; end
            q = mem_rdata; mem_req <= 0;
        end
    endtask
    reg [7:0] q; integer n, sh, sm, nh, nm, a, tot_h, tot_m;
    initial begin
        for (i = 0; i < 4194304; i = i + 1) ref_m[i] = 0;
        repeat (10) @(posedge clk); rst <= 0; repeat (10) @(posedge clk);
        // 1. load 64 KB through the window, 8 slots of 8 KB (wbadd = slot*0x20), read back through the window
        for (j = 0; j < 8; j = j + 1) begin
            wbadd = j * 32;
            for (i = 0; i < 8192; i = i + 1) begin app_xfer(1, i, pat(j * 8192 + i), q); ref_m[j * 8192 + i] = pat(j * 8192 + i); end
        end
        for (j = 0; j < 8; j = j + 1) begin
            wbadd = j * 32;
            for (i = 0; i < 8192; i = i + 1) begin app_xfer(0, i, 0, q); if (q !== pat(j * 8192 + i)) begin errs = errs + 1; if (errs < 5) $display("win rd bad %0d %0d got %h", j, i, q); end end
        end
        $display("window load/readback done, errs=%0d hit=%0d miss=%0d", errs, n_hit, n_miss);
        // wbadd 11 bit: slot 63 lands at 0x7E000 (512K - 8K)
        wbadd = 14'h07E0; app_xfer(1, 13'h1FFF, 8'hA7, q); ref_m[24'h7FFFF] = 8'hA7; app_xfer(0, 13'h1FFF, 0, q); if (q !== 8'hA7) begin errs = errs + 1; $display("slot63 bad"); end
        // 2. CPU random reads of the pattern
        for (i = 0; i < 6000; i = i + 1) begin a = {$random(seed)} % 65536; cpu(0, a, 0, q, n); if (q !== pat(a)) begin errs = errs + 1; if (errs < 8) $display("cpu rd bad %h got %h", a, q); end end
        // 3. timing: sequential reads over fresh lines: 1 miss + 15 hits per line
        tot_h = 0; tot_m = 0; nh = 0; nm = 0;
        for (i = 0; i < 4096; i = i + 1) begin
            cpu(0, 24'h100000 + i + 16384, 0, q, n);   // banked RAM region, never touched: reads 0
            if (i[3:0] == 0) begin tot_m = tot_m + n; nm = nm + 1; end else begin tot_h = tot_h + n; nh = nh + 1; end
            if (q !== 8'h00) errs = errs + 1;
        end
        $display("cycles/access (clk_m, req to ack inclusive): hit %0d.%02d  miss %0d.%02d", tot_h / nh, (tot_h * 100 / nh) % 100, tot_m / nm, (tot_m * 100 / nm) % 100);
        // 4. CPU writes to RAM regions, read-after-write, and into the ROM-region (cache coherency, window sees them)
        for (i = 0; i < 4000; i = i + 1) begin
            a = (i % 2) ? 24'h080000 + ({$random(seed)} % 65536) : 24'h100000 + ({$random(seed)} % 2097152);
            if (i % 5 == 0) a = {$random(seed)} % 65536;
            q = $random(seed); cpu(1, a, q, q, n); ref_m[a] = mem_wdata;
            cpu(0, a, 0, q, n); if (q !== ref_m[a]) begin errs = errs + 1; if (errs < 12) $display("raw bad %h exp %h got %h", a, ref_m[a], q); end
        end
        for (i = 0; i < 6000; i = i + 1) begin a = {$random(seed)} % 65536; cpu(0, a, 0, q, n); if (q !== ref_m[a]) begin errs = errs + 1; if (errs < 16) $display("rd2 bad %h", a); end end
        // window readback sees CPU writes to ROM region (slot 0..7)
        wbadd = 0; for (i = 0; i < 8192; i = i + 1) begin app_xfer(0, i, 0, q); if (q !== ref_m[i]) begin errs = errs + 1; if (errs < 20) $display("win after cpu bad %0d", i); end end
        // 5. drain and compare the DDR2 contents with the reference
        repeat (200) @(posedge clk);
        for (i = 0; i < 4194304; i = i + 1)
            if (ddr.mem[i >> 4][8 * (i & 15) +: 8] !== ref_m[i]) begin errs = errs + 1; if (errs < 24) $display("ddr bad %h", i); end
        $display("hits %0d misses %0d errs %0d", n_hit, n_miss, errs);
        if (errs == 0) $display("PASS"); else $display("FAIL");
        $finish;
    end
    initial begin #400000000; $display("FAIL timeout"); $finish; end
endmodule
