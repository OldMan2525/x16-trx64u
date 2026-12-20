// X16 cache (step 5): ONE 8 KiB direct-mapped write-through cache (512 lines x 16 B, one RAMB36: 140 bit words) in front of the core's DDR2 region.
// Structure after cores/c64scpu/scpu_cache.v (toggle handshakes to the DDR2 side, byte write-through, no write allocate); simpler: no prefetch, no
// CPU-coupled lookup. The CPU side and the window side both run on `clk` (clk_m, 25 MHz); the DDR2 side (x16_ddrx.v) on ui_clk (75 MHz), crossed by
// toggle + 3-FF synchronisers exactly as c64scpu does (the `fill` word is stable >= 8 ui clocks after its done toggle, copied in the clk event).
// Address a[23:0] = byte offset in the X16 DDR2 region. index = a[12:4], tag = a[23:13], byte = a[3:0].
// Two clients, same protocol (req level, held until ack; ack is ONE clock, read data valid with ack; req must drop by the clock after ack, or at
// the latest the cache ignores it until it has been seen low): `mem_*` (x16_bus, CPU) and `w_*` (x16_win, the app). Window has priority.
// Read hit: ack comes 1 clock after the clock the request is accepted (accepted = first IDLE clock with req) => 2 clocks req->ack.
// Write: posted. Taken when the one-entry write buffer is free: hit updates the line, byte goes to DDR2 (toggle sw_*); ack at once.
// Read miss: waits for the write buffer to drain (ordering), fetches the 16 B line (toggle s_*), fills the line, acks with the byte.
// Coherence: window writes (the ROM load) go through this same path, so a cached ROM line is updated, never stale. `flush` (pulse) invalidates all
// lines (512 clocks, requests wait) for a bulk change that bypasses the cache; the system need not use it.
`timescale 1ns / 1ps
module x16_cache (
    input  wire         clk,
    input  wire         rst,
    input  wire         flush,
    // CPU side
    input  wire         mem_req,
    input  wire         mem_we,
    input  wire [23:0]  mem_addr,
    input  wire  [7:0]  mem_wdata,
    output wire  [7:0]  mem_rdata,
    output wire         mem_ack,
    output wire [127:0] mem_line,                // the whole line of the read being acknowledged (valid with mem_ack; for the bus's L0 line buffers)
    output wire         inval,                   // pulse: a window (app) write was acknowledged: L0 copies in the bus may be stale
    // app window side
    input  wire         w_req,
    input  wire         w_we,
    input  wire [23:0]  w_addr,
    input  wire  [7:0]  w_wdata,
    output wire  [7:0]  w_rdata,
    output wire         w_ack,
    // DDR2 side (toggles; to x16_ddrx.v)
    output reg          s_req_tgl = 1'b0,
    output reg  [19:0]  s_req_line = 20'd0,     // a >> 4
    input  wire         s_done_tgl,
    input  wire [127:0] fill,
    output reg          sw_req_tgl = 1'b0,
    output reg  [23:0]  sw_req_addr = 24'd0,
    output reg   [7:0]  sw_req_data = 8'd0,
    input  wire         sw_done_tgl,
    output reg  [31:0]  n_hit = 32'd0,
    output reg  [31:0]  n_miss = 32'd0
);
    (* ram_style = "block" *) reg [139:0] cm [0:511];       // {valid, tag[10:0], line[127:0]}
    integer qi;
    initial for (qi = 0; qi < 512; qi = qi + 1) cm[qi] = 140'd0;
    reg [139:0] cq = 140'd0;
    (* ASYNC_REG = "TRUE" *) reg [2:0] sd_s = 3'b000, wd_s = 3'b000;
    always @(posedge clk) begin sd_s <= {sd_s[1:0], s_done_tgl}; wd_s <= {wd_s[1:0], sw_done_tgl}; end
    wire s_ev = sd_s[2] != sd_s[1];
    wire w_ev = wd_s[2] != wd_s[1];

    localparam IDLE = 3'd0, LOOK = 3'd1, FETCH = 3'd2, FDONE = 3'd3, FLSH = 3'd4;
    reg [2:0]   st = IDLE;
    reg         who = 1'b0;                 // 1 = window
    reg         we = 1'b0;
    reg [23:0]  a = 24'd0;
    reg  [7:0]  wd = 8'd0;
    reg         wb = 1'b0;                  // write buffer busy
    reg         blk_m = 1'b0, blk_w = 1'b0; // acked, wait for req to be seen low
    reg         fl_pend = 1'b0;
    reg  [8:0]  fcnt = 9'd0;
    reg [127:0] fill_r = 128'd0;
    reg  [7:0]  rd_r = 8'd0;

    wire        hit = cq[139] && cq[138:128] == a[23:13];
    wire [7:0]  lbyte = cq[8 * a[3:0] +: 8];
    wire [7:0]  fbyte = fill_r[8 * a[3:0] +: 8];
    wire        l_ack = st == LOOK && ((!we && hit) || (we && !wb));
    wire        f_ack = st == FDONE;
    wire        ack = l_ack || f_ack;
    wire  [7:0] rdat = f_ack ? fbyte : lbyte;
    assign mem_ack = ack && !who;
    assign w_ack = ack && who;
    assign mem_rdata = rdat;
    assign mem_line = f_ack ? fill_r : cq[127:0];
    assign inval = ack && who && we;
    assign w_rdata = rdat;

    wire        w_ok = w_req && !blk_w;
    wire        m_ok = mem_req && !blk_m;
    wire        take = st == IDLE && !fl_pend && (w_ok || m_ok);
    wire        t_who = w_ok;
    wire [23:0] t_a = t_who ? w_addr : mem_addr;

    // line RAM: one write port
    reg  [8:0]   wa;
    reg  [139:0] ww;
    reg          wen;
    reg  [127:0] merged;
    always @(*) begin
        merged = cq[127:0];
        merged[8 * a[3:0] +: 8] = wd;
        wa = a[12:4]; ww = {1'b1, a[23:13], merged}; wen = 1'b0;
        if (st == FLSH) begin wa = fcnt; ww = 140'd0; wen = 1'b1; end
        else if (st == LOOK && we && !wb && hit) wen = 1'b1;
        else if (st == FETCH && s_ev) begin ww = {1'b1, a[23:13], fill}; wen = 1'b1; end
    end
    always @(posedge clk) begin
        if (wen) cm[wa] <= ww;
        cq <= cm[take ? t_a[12:4] : a[12:4]];
    end

    always @(posedge clk) begin
        if (!mem_req) blk_m <= 1'b0;
        if (!w_req) blk_w <= 1'b0;
        if (flush) fl_pend <= 1'b1;
        if (wb && w_ev) wb <= 1'b0;
        if (rst) begin
            st <= IDLE; wb <= 1'b0; blk_m <= mem_req; blk_w <= w_req;
        end else case (st)
            IDLE: if (fl_pend) begin st <= FLSH; fcnt <= 9'd0; fl_pend <= 1'b0; end
                  else if (take) begin who <= t_who; we <= t_who ? w_we : mem_we; a <= t_a; wd <= t_who ? w_wdata : mem_wdata; st <= LOOK; end
            LOOK: begin
                if (l_ack) begin
                    if (who) blk_w <= 1'b1; else blk_m <= 1'b1;
                    st <= IDLE;
                    if (we) begin
                        sw_req_addr <= a; sw_req_data <= wd; sw_req_tgl <= ~sw_req_tgl; wb <= 1'b1;
                    end else n_hit <= n_hit + 32'd1;
                end else if (!we && !wb) begin
                    s_req_line <= a[23:4]; s_req_tgl <= ~s_req_tgl; n_miss <= n_miss + 32'd1; st <= FETCH;
                end
            end
            FETCH: if (s_ev) begin fill_r <= fill; st <= FDONE; end
            FDONE: begin
                if (who) blk_w <= 1'b1; else blk_m <= 1'b1;
                st <= IDLE;
            end
            default: begin                      // FLSH
                fcnt <= fcnt + 9'd1;
                if (fcnt == 9'd511) st <= IDLE;
            end
        endcase
    end
endmodule
