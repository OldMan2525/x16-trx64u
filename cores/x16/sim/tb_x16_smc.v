`timescale 1ns/1ps
// Bench: KERNAL i2c_read_byte sequence (start, 0x84, reg, stop, start, 0x85, read, NACK, stop), ~10 us/bit, keys -> SMC.
module tb_x16_smc;
    reg clk = 0; always #20 clk = ~clk;  // 25 MHz
    reg rst = 1; reg [63:0] keys = 0;
    reg m_sda = 0, m_scl = 0; // 1 = master pulls low
    wire sda_oe; wire [7:0] kd; wire kv, kp; wire rq, nq;
    wire sda = ~m_sda & ~sda_oe, scl = ~m_scl;
    reg ms_stb = 0; reg [7:0] ms_dx = 0, ms_dy = 0; reg [2:0] ms_btn = 0; reg [7:0] g0, g1, g2;
    x16_keys K(.clk(clk), .rst(rst), .keys(keys), .kb_data(kd), .kb_valid(kv), .kb_pop(kp));
    x16_smc S(.clk(clk), .rst(rst), .sda_in(sda), .scl_in(scl), .sda_oe(sda_oe), .kb_data(kd), .kb_valid(kv), .kb_pop(kp), .ms_stb(ms_stb), .ms_dx(ms_dx), .ms_dy(ms_dy), .ms_btn(ms_btn), .reset_req(rq), .nmi_req(nq));
    integer errs = 0; reg [7:0] got; reg ack; integer nrq = 0;
    always @(posedge clk) if (rq) nrq = nrq + 1;
    // monitor: PC Alt (3C) and Shift (2C/39) reported down together only for the real C=+SHIFT
    reg pa = 0, ps1 = 0, ps2 = 0;
    always @(posedge clk) if (kp && kv) begin
        if (kd[6:0] == 7'h3C) pa = ~kd[7];
        if (kd[6:0] == 7'h2C) ps1 = ~kd[7];
        if (kd[6:0] == 7'h39) ps2 = ~kd[7];
        if (pa && (ps1 || ps2) && !(keys[61] && (keys[15] || keys[52]))) begin errs = errs + 1; $display("FAIL Alt+Shift pair at %0t", $time); end
    end
    task d; begin #5000; end endtask
    task scl_hi; begin m_scl = 0; d; end endtask
    task scl_lo; begin m_scl = 1; d; end endtask
    task start; begin m_sda = 0; scl_hi; m_sda = 1; d; scl_lo; end endtask  // SDA low, SCL low
    task stop;  begin m_sda = 1; scl_hi; m_sda = 0; d; end endtask
    task wbyte(input [7:0] b); integer i; begin
        for (i = 7; i >= 0; i = i - 1) begin m_sda = ~b[i]; d; scl_hi; scl_lo; end
        m_sda = 0; d; scl_hi; ack = ~sda; scl_lo;
    end endtask
    task rbyte(input nack); integer i; begin
        m_sda = 0; got = 0;
        for (i = 7; i >= 0; i = i - 1) begin d; scl_hi; got[i] = sda; scl_lo; end
        m_sda = ~nack; d; scl_hi; scl_lo; m_sda = 0;
    end endtask
    task rd(input [7:0] r); begin  // i2c_read_byte
        start; wbyte(8'h84); if (!ack) begin errs = errs + 1; $display("no ack addr w"); end
        wbyte(r); if (!ack) errs = errs + 1;
        stop; start; wbyte(8'h85); if (!ack) begin errs = errs + 1; $display("no ack addr r"); end
        rbyte(1); stop;
    end endtask
    task exp(input [7:0] e); begin rd(8'h07); if (got !== e) begin errs = errs + 1; $display("FAIL got %h exp %h", got, e); end end endtask
    task wr(input [7:0] r, input [7:0] v); begin start; wbyte(8'h84); wbyte(r); wbyte(v); stop; end endtask
    task pulse(input integer dx, input integer dy); begin @(posedge clk); ms_dx <= dx[7:0]; ms_dy <= dy[7:0]; ms_stb <= 1; @(posedge clk); ms_stb <= 0; repeat (4) @(posedge clk); end endtask
    task rd3; begin  // old style mouse fetch: reg 0x21, first byte, next, next (ACK, ACK, NACK), one transaction
        start; wbyte(8'h84); wbyte(8'h21); stop; start; wbyte(8'h85); if (!ack) errs = errs + 1;
        rbyte(0); g0 = got; rbyte(0); g1 = got; rbyte(1); g2 = got; stop;
    end endtask
    task mexp(input [7:0] e0, input [7:0] e1, input [7:0] e2); begin rd3;
        if (g0 !== e0 || g1 !== e1 || g2 !== e2) begin errs = errs + 1; $display("FAIL mouse got %h %h %h exp %h %h %h", g0, g1, g2, e0, e1, e2); end
    end endtask
    initial begin
        #200 rst = 0;
        mexp(0,0,0);
        pulse(5, 3); mexp(8'h28, 8'h05, 8'hFD); mexp(0,0,0);             // right 5, down 3 -> PS/2 y = -3
        pulse(-10, -4); mexp(8'h18, 8'hF6, 8'h04); mexp(0,0,0);          // left 10, up 4
        pulse(127, 0); pulse(127, 0); pulse(127, 0);                      // 381: 255, then 126
        mexp(8'h08, 8'hFF, 8'h00); mexp(8'h08, 8'h7E, 8'h00); mexp(0,0,0);
        pulse(-128, 0); pulse(-128, 0); pulse(-128, 0);                   // -384: -256, then -128
        mexp(8'h18, 8'h00, 8'h00); mexp(8'h18, 8'h80, 8'h00); mexp(0,0,0);
        pulse(0, 127); pulse(0, 127); pulse(0, 127);                      // down 381: PS/2 y -256 (ys, 00), then -125
        mexp(8'h28, 8'h00, 8'h00); mexp(8'h28, 8'h00, 8'h83); mexp(0,0,0);
        ms_btn = 3'b001; #20000; mexp(8'h09, 0, 0); mexp(0,0,0);          // left down: one packet, then nothing
        ms_btn = 3'b111; #20000; mexp(8'h0F, 0, 0); mexp(0,0,0);
        ms_btn = 3'b100; #20000; mexp(8'h0C, 0, 0); mexp(0,0,0);
        ms_btn = 3'b010; pulse(1, -1); mexp(8'h0A, 8'h01, 8'h01); mexp(0,0,0);   // buttons with motion
        ms_btn = 3'b000; #20000; mexp(8'h08, 0, 0); mexp(0,0,0);
        pulse(50, 50); rd(8'h22); if (got !== 0) errs = errs + 1; mexp(0,0,0);   // mouse_config: device ID 0, backlog dropped
        pulse(2, 0); rd(8'h21); if (got !== 8'h08) begin errs = errs + 1; $display("single byte read %h", got); end   // one byte read takes the packet too
        mexp(0,0,0);
        keys[1*8+2] = 1; pulse(7, 0); #20000; exp(8'h1F); mexp(8'h08, 8'h07, 8'h00); keys[1*8+2] = 0; #20000; exp(8'h9F); exp(0);   // keys and mouse side by side

        rd(8'h30); if (got !== 0) begin errs = errs + 1; $display("ver"); end
        rd(8'h18); if (got !== 0) errs = errs + 1;
        rd(8'h21); if (got !== 0) errs = errs + 1;
        exp(0);
        keys[1*8+2] = 1; #20000; exp(8'h1F); exp(0);            // A down (key 1F)
        keys[1*8+2] = 0; #20000; exp(8'h9F); exp(0);            // A up
        keys[0*8+1] = 1; #20000; exp(8'h2B); keys[0*8+1] = 0; #20000; exp(8'hAB); exp(0);   // RETURN
        keys[0*8+2] = 1; #20000; exp(8'h59); keys[0*8+2] = 0; #20000; exp(8'hD9); exp(0);   // CRSR RIGHT
        keys[1*8+7] = 1; #20000; exp(8'h2C); exp(0);            // LSHIFT down (plain)
        keys[0*8+2] = 1; #20000; exp(8'hAC); exp(8'h4F); exp(0);// SHIFT+CRSR RT: shift hidden, Left
        keys[0*8+2] = 0; #20000; exp(8'hCF); exp(8'h2C); exp(0);// Left up, shift back
        keys[0*8+4] = 1; #20000; exp(8'hAC); exp(8'h71); exp(0);// SHIFT+F1 = F2
        keys[0*8+4] = 0; #20000; exp(8'hF1); exp(8'h2C); exp(0);
        keys[1*8+7] = 0; #20000; exp(8'hAC); exp(0);
        keys[0*8+4] = 1; #20000; exp(8'h70); keys[0*8+4] = 0; #20000; exp(8'hF0); exp(0);   // F1
        keys[7*8+7] = 1; #20000; exp(8'h7E); keys[7*8+7] = 0; #20000; exp(8'hFE); exp(0);   // STOP=Pause/Break (KERNAL ps2kbd.s: key 126 -> $03; Esc would not stop BASIC)
        keys[15] = 1; #20000; exp(8'h2C); keys[7*8+7] = 1; #20000; exp(8'h7E); keys[7*8+7] = 0; #20000; exp(8'hFE); keys[15] = 0; #20000; exp(8'hAC); exp(0);   // SHIFT+STOP: shift down, Pause -> KERNAL $83 (RUN)
        // --- per-key translation (C64 legend) ---
        // idx = col*8+row: '@' 46, up-arrow 54, ':' 45, '2' 59, '7' 24, '0' 35, '+' 40, '*' 49, LSHIFT 15
        keys[46] = 1; #20000; exp(8'h2C); exp(8'h03); exp(0); keys[46] = 0; #20000; exp(8'h83); exp(8'hAC); exp(0);   // '@' = PC Shift+2
        keys[54] = 1; #20000; exp(8'h2C); exp(8'h07); exp(0); keys[54] = 0; #20000; exp(8'h87); exp(8'hAC); exp(0);   // up arrow = PC Shift+6
        keys[45] = 1; #20000; exp(8'h2C); exp(8'h28); exp(0); keys[45] = 0; #20000; exp(8'hA8); exp(8'hAC); exp(0);   // ':' = PC Shift+;
        keys[15] = 1; #20000; exp(8'h2C); exp(0);
        keys[59] = 1; #20000; exp(8'h29); exp(0); keys[59] = 0; #20000; exp(8'hA9); exp(0);                          // Shift+2 = PC Shift+' (")
        keys[24] = 1; #20000; exp(8'hAC); exp(8'h29); exp(0); keys[24] = 0; #20000; exp(8'hA9); exp(8'h2C); exp(0);  // Shift+7 = PC ' (shift hidden)
        keys[35] = 1; #20000; exp(0); keys[35] = 0; #20000; exp(0);                                                  // Shift+0 = nothing
        keys[45] = 1; #20000; exp(8'hAC); exp(8'h1B); exp(0); keys[45] = 0; #20000; exp(8'h9B); exp(8'h2C); exp(0);  // Shift+: = '['
        keys[40] = 1; #20000; exp(8'hAC); exp(8'h3C); exp(8'h01); exp(0); keys[40] = 0; #20000; exp(8'h81); exp(8'hBC); exp(8'h2C); exp(0); // Shift++ = Alt+`
        keys[49] = 1; #20000; exp(8'h1C); exp(0); keys[49] = 0; #20000; exp(8'h9C); exp(0);                          // Shift+* = PC Shift+]
        keys[15] = 0; #20000; exp(8'hAC); exp(0);
        // release order: shift released before the key leaves no stuck shift
        keys[15] = 1; #20000; exp(8'h2C); keys[59] = 1; #20000; exp(8'h29); keys[15] = 0; #20000; exp(0);
        keys[59] = 0; #20000; exp(8'hA9); exp(8'hAC); exp(0);                                                        // Shift+2: shift up first
        keys[15] = 1; #20000; exp(8'h2C); keys[24] = 1; #20000; exp(8'hAC); exp(8'h29); keys[15] = 0; #20000; exp(0);
        keys[24] = 0; #20000; exp(8'hA9); exp(0);                                                                    // Shift+7: shift up first
        keys[15] = 1; #20000; exp(8'h2C); keys[59] = 1; #20000; exp(8'h29); keys[59] = 0; #20000; exp(8'hA9); keys[15] = 0; #20000; exp(8'hAC); exp(0);
        // --- C= / shift graphics: no case toggle (no Alt+Shift pair) except the real C=+SHIFT ---
        keys[15] = 1; #20000; exp(8'h2C); keys[57] = 1; #20000; exp(0); keys[57] = 0; #20000; exp(0); keys[15] = 0; #20000; exp(8'hAC); exp(0);  // Shift+<- nothing
        keys[61] = 1; #20000; exp(8'h3C); keys[57] = 1; #20000; exp(0); keys[57] = 0; #20000; exp(0); keys[61] = 0; #20000; exp(8'hBC); exp(0); // C=+<- nothing
        keys[15] = 1; #20000; exp(8'h2C); keys[40] = 1; #20000; exp(8'hAC); exp(8'h3C); exp(8'h01); exp(0);                    // Shift++ = Alt+`, shift hidden
        keys[15] = 0; #20000; exp(0); keys[40] = 0; #20000; exp(8'h81); exp(8'hBC); exp(0);                                    // shift released first
        keys[15] = 1; #20000; exp(8'h2C); keys[40] = 1; #20000; exp(8'hAC); exp(8'h3C); exp(8'h01); exp(0);
        keys[40] = 0; #20000; exp(8'h81); exp(8'hBC); exp(8'h2C); exp(0); keys[15] = 0; #20000; exp(8'hAC); exp(0);             // key first: Alt up before Shift down
        keys[61] = 1; #20000; exp(8'h3C); keys[40] = 1; #20000; exp(8'h0D); exp(0); keys[40] = 0; #20000; exp(8'h8D); exp(0); keys[61] = 0; #20000; exp(8'hBC); exp(0); // C=++ = Alt+= ($A6)
        keys[61] = 1; #20000; exp(8'h3C); keys[46] = 1; #20000; exp(8'h1B); exp(0); keys[61] = 0; #20000; exp(8'hBC); exp(0);                       // C=+@ = Alt+[ ($A4), C= released first
        keys[46] = 0; #20000; exp(8'h9B); exp(0);
        keys[61] = 1; #20000; exp(8'h3C); keys[49] = 1; #20000; exp(8'h1C); exp(0); keys[49] = 0; #20000; exp(8'h9C); exp(0); keys[61] = 0; #20000; exp(8'hBC); exp(0); // C=+* = Alt+] ($DF)
        keys[61] = 1; #20000; exp(8'h3C);
        keys[54] = 1; #20000; exp(0); keys[54] = 0; #20000; exp(0);                                                           // C=+up arrow nothing
        keys[45] = 1; #20000; exp(0); keys[45] = 0; #20000; exp(0);                                                           // C=+: nothing
        keys[53] = 1; #20000; exp(0); keys[53] = 0; #20000; exp(0);                                                           // C=+= nothing
        keys[61] = 0; #20000; exp(8'hBC); exp(0);
        keys[61] = 1; #20000; exp(8'h3C); keys[15] = 1; #20000; exp(8'h2C); exp(0);                                           // real C=+SHIFT: toggle pair allowed
        keys[40] = 1; #20000; exp(8'h0D); exp(0); keys[40] = 0; #20000; exp(8'h8D); keys[15] = 0; #20000; exp(8'hAC); keys[61] = 0; #20000; exp(8'hBC); exp(0);
        keys[46] = 1; #20000; exp(8'h2C); exp(8'h03); exp(0); keys[61] = 1; #20000; exp(0);                                   // '@' held, then C=: no Alt while forced Shift
        keys[46] = 0; #20000; exp(8'h83); exp(8'hAC); exp(8'h3C); exp(0); keys[61] = 0; #20000; exp(8'hBC); exp(0);
        wr(8'h1a, 8'hf3); wr(8'h02, 8'h00); #1000;
        if (nrq !== 1) begin errs = errs + 1; $display("reset_req count %0d", nrq); end
        exp(0);
        if (errs == 0) $display("PASS tb_x16_smc"); else $display("FAIL tb_x16_smc errs=%0d", errs);
        $finish;
    end
    initial begin #400000000 $display("FAIL timeout"); $finish; end
endmodule
