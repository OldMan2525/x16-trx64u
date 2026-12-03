// x16_smc: I2C slave model of the X16 System Management Controller (address 0x42), on clk_m.
// Open-drain model: sda_in/scl_in are the BUS levels (wired-AND of VIA PA0/PA1 pin level with sda_oe pulling SDA low;
// the top must AND sda_oe in: sda_in = via_sda & ~sda_oe). The slave never stretches SCL.
// Source: x16-rom kernal/drivers/x16/i2c.s (stop + start between reg write and read, NOT repeated start; master NACKs last byte),
// ps2data.s (reg 0x30 version: we return 0 -> "old style": keycode via reg 0x07, mouse via 0x21),
// ps2kbd.s (reg 0x18 kbd cmd status: 0 = not pending; writes to 0x1a ignored).
// Registers read: 0x07 next IBM key-number event byte (bit7=up; x16_keys; as the real SMC, ps2kbd.s fetch_key_code) from FIFO (0 = none; popped when the byte is loaded), all others 0.
// Mouse (ps2data.s old style: reg 0x21 read in ONE transaction, 3 bytes; reg 0x22 = device ID, 0 = standard 3 byte mouse; a first byte of 0 = no packet,
// ps2mouse.s mouse_scan: byte0 = {yovf,xovf,ys,xs,1,mid,right,left}, byte1 = dx[7:0], byte2 = dy[7:0], PS/2 convention: y UP positive).
// The app's pairs (ms_*: dx right +, dy DOWN +, buttons b0 left b1 right b2 middle) accumulate (saturated +-4095, y negated); each reg 0x21 read takes
// one packet of at most -256..255 per axis and keeps the rest; byte0 is 0 when there is no motion and no button change. Reading reg 0x22 (mouse_config) drops the backlog.
// Registers written (first data byte): 0x02 value 0 -> reset_req pulse, 0x03 -> nmi_req pulse. Everything else ignored (ACKed).
module x16_smc (
    input  wire       clk, input wire rst,
    input  wire       sda_in, input wire scl_in,
    output reg        sda_oe,
    input  wire [7:0] kb_data, input wire kb_valid, output reg kb_pop,
    input  wire       ms_stb, input wire [7:0] ms_dx, input wire [7:0] ms_dy, input wire [2:0] ms_btn,
    output reg        reset_req, output reg nmi_req
);
    // 2-FF sync + glitch filter (value must be stable 4 clk_m = 160 ns)
    reg [1:0] sa, sc; reg [2:0] ca, cc; reg sda_f, scl_f, sda_p, scl_p;
    always @(posedge clk) begin
        sa <= {sa[0], sda_in}; sc <= {sc[0], scl_in};
        if (sa[1] == sda_f) ca <= 0; else if (ca == 3) begin sda_f <= sa[1]; ca <= 0; end else ca <= ca + 1'b1;
        if (sc[1] == scl_f) cc <= 0; else if (cc == 3) begin scl_f <= sc[1]; cc <= 0; end else cc <= cc + 1'b1;
        sda_p <= sda_f; scl_p <= scl_f;
    end
    wire rise = scl_f & ~scl_p, fall = ~scl_f & scl_p;
    wire start = scl_f & scl_p & sda_p & ~sda_f, stop = scl_f & scl_p & ~sda_p & sda_f;

    localparam IDLE=0, ADDR=1, ACKA=2, ACKB=3, RX=4, TX=5, TXACK=6, TXLD=7, IGN=8;
    reg [3:0] st; reg [3:0] cnt; reg [7:0] sh, tx, reg_ptr; reg rw, first;
    wire [7:0] rxb = {sh[6:0], sda_f};
    // mouse accumulators and the packet the next 0x21 read would deliver
    reg signed [12:0] ax, ay; reg [2:0] bsent; reg [1:0] mbi; reg [7:0] pk1, pk2;
    wire pend = (ax != 0) || (ay != 0) || (ms_btn != bsent);
    wire signed [12:0] cxs = (ax > 13'sd255) ? 13'sd255 : (ax < -13'sd256) ? -13'sd256 : ax;
    wire signed [12:0] cys = (ay > 13'sd255) ? 13'sd255 : (ay < -13'sd256) ? -13'sd256 : ay;
    wire [7:0] c0 = pend ? {2'b00, cys[8], cxs[8], 1'b1, ms_btn[2], ms_btn[1], ms_btn[0]} : 8'h00;
    reg tk;
    reg signed [12:0] nax, nay;
    wire [7:0] ld  = (reg_ptr == 8'h07 && kb_valid) ? kb_data : (reg_ptr == 8'h21) ? (mbi == 2'd0 ? c0 : mbi == 2'd1 ? pk1 : mbi == 2'd2 ? pk2 : 8'h00) : 8'h00;
    always @(posedge clk) begin
        kb_pop <= 0; reset_req <= 0; nmi_req <= 0; tk = 0;
        if (rst) begin st <= IDLE; sda_oe <= 0; end
        else if (stop) begin st <= IDLE; sda_oe <= 0; end
        else if (start) begin st <= ADDR; cnt <= 0; sda_oe <= 0; mbi <= 0; end
        else case (st)
            ADDR: if (rise) begin
                sh <= rxb; cnt <= cnt + 1'b1;
                if (cnt == 7) begin
                    if (rxb[7:1] == 7'h42) begin rw <= rxb[0]; first <= 1; st <= ACKA; end else st <= IGN;
                end
            end
            ACKA: if (fall) begin sda_oe <= 1; st <= ACKB; end
            ACKB: if (fall) begin
                cnt <= 0;
                if (rw) begin // address read: reg_ptr keeps value of the preceding write transaction
                    tx <= {ld[6:0], 1'b1}; sda_oe <= ~ld[7]; cnt <= 1; if (reg_ptr == 8'h07 && kb_valid) kb_pop <= 1;
                    if (reg_ptr == 8'h21) begin pk1 <= cxs[7:0]; pk2 <= cys[7:0]; mbi <= 2'd1; if (pend) tk = 1; end
                    st <= TX;
                end else begin sda_oe <= 0; st <= RX; end
            end
            RX: if (rise) begin
                sh <= rxb; cnt <= cnt + 1'b1;
                if (cnt == 7) begin
                    if (first) begin reg_ptr <= rxb; first <= 0; end
                    else begin
                        if (reg_ptr == 8'h02 && rxb == 8'h00) reset_req <= 1;
                        if (reg_ptr == 8'h03) nmi_req <= 1;
                    end
                    st <= ACKA;
                end
            end
            TX: if (fall) begin
                if (cnt == 8) begin sda_oe <= 0; st <= TXACK; end
                else begin sda_oe <= ~tx[7]; tx <= {tx[6:0], 1'b1}; cnt <= cnt + 1'b1; end
            end
            TXACK: if (rise) st <= sda_f ? IGN : TXLD;
            TXLD: if (fall) begin
                tx <= {ld[6:0], 1'b1}; sda_oe <= ~ld[7]; cnt <= 1; if (reg_ptr == 8'h07 && kb_valid) kb_pop <= 1;
                if (reg_ptr == 8'h21 && mbi != 2'd3) mbi <= mbi + 1'b1;
                st <= TX;
            end
            default: ;
        endcase
        if (st == IGN) sda_oe <= 0;
        // accumulators: new pair in, the packet just taken out (rest kept), saturate
        nax = ax; nay = ay;
        if (ms_stb) begin nax = nax + {{5{ms_dx[7]}}, ms_dx}; nay = nay - {{5{ms_dy[7]}}, ms_dy}; end
        if (tk) begin nax = nax - cxs; nay = nay - cys; bsent <= ms_btn; end
        if (nax > 13'sd4095) nax = 13'sd4095; if (nax < -13'sd4095) nax = -13'sd4095;
        if (nay > 13'sd4095) nay = 13'sd4095; if (nay < -13'sd4095) nay = -13'sd4095;
        ax <= nax; ay <= nay;
        // reg 0x22 read (mouse_config): start clean
        if (st == ACKB && fall && rw && reg_ptr == 8'h22) begin ax <= 0; ay <= 0; bsent <= ms_btn; end
        if (rst) begin ax <= 0; ay <= 0; bsent <= 0; end
    end
    initial begin reg_ptr = 0; sda_oe = 0; st = IDLE; sa = 3; sc = 3; ca = 0; cc = 0; sda_f = 1; scl_f = 1; sda_p = 1; scl_p = 1; kb_pop = 0; ax = 0; ay = 0; bsent = 0; mbi = 0; pk1 = 0; pk2 = 0; tk = 0; nax = 0; nay = 0; reset_req = 0; nmi_req = 0; rw = 0; first = 0; cnt = 0; end
endmodule
