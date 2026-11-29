// x16_keys: C64U key matrix -> IBM "key number" events (what the real X16 SMC firmware hands the KERNAL).
// Protocol (x16-rom kernal/drivers/x16/ps2kbd.s fetch_key_code, keymap/keycode_table.txt): KERNAL reads ONE byte per event
// from SMC reg 0x07: bit7 = 0 key down / 1 key up, bits6:0 = IBM key number 1..126; 0 = no event. This module emits that
// byte into a 16-deep FIFO (read by x16_smc). keys[col*8+row] = 1 when pressed (host/c64u_keyboard.v).
// Mapping (C64 key -> X16 key number; unshifted X16 legend where possible, else same position; Alt = Commodore key, Esc = STOP):
//  col0: DEL=Backspace 0F  RETURN=Enter 2B  CRSR RT/LT=Right 59 (Left 4F with shift)  F7=76 (F8 77)  F1=70 (F2 71)
//        F3=72 (F4 73)  F5=74 (F6 75)  CRSR DN/UP=Down 54 (Up 53 with shift)
//  col1: 3 W A 4 Z S E LSHIFT(2C)   col2: 5 R D 6 C F T X   col3: 7 Y G 8 B H U V   col4: 9 I J 0 M K O N
//  col5: +=KP+ 6A  P  L  -=0C  .=36  :=' 29  @=[ 1B  ,=35
//  col6: GBP=\ 1D  *=KP* 64  ;=28  HOME=50  RSHIFT(39)  '='=0D  ^=] 1C  /=37
//  col7: 1  <-=` 01  CTRL=3A  2  SPACE=3D  C==Alt 3C  Q  RUN/STOP=Esc 6E
// Shift+{CRSR,F1,F3,F5,F7} sends the alternate key (Left/Up/F2/F4/F6/F8) with the shift HIDDEN from the X16 (a shift break is
// sent before the key and the shift make again after the key is released). RESTORE is not in the matrix: unmapped.
module x16_keys (
    input  wire clk, input wire rst, input wire [63:0] keys,
    output wire [7:0] kb_data, output wire kb_valid, input wire kb_pop
);
    reg [6:0] tab [0:63];
    reg [6:0] alt [0:7];
    integer i;
    initial begin
        for (i = 0; i < 64; i = i + 1) tab[i] = 7'h00;
        for (i = 0; i < 8; i = i + 1) alt[i] = 7'h00;
        tab[0]=7'h0F;
        tab[1]=7'h2B;
        tab[2]=7'h59;
        tab[3]=7'h76;
        tab[4]=7'h70;
        tab[5]=7'h72;
        tab[6]=7'h74;
        tab[7]=7'h54;
        tab[8]=7'h04;
        tab[9]=7'h12;
        tab[10]=7'h1F;
        tab[11]=7'h05;
        tab[12]=7'h2E;
        tab[13]=7'h20;
        tab[14]=7'h13;
        tab[15]=7'h2C;
        tab[16]=7'h06;
        tab[17]=7'h14;
        tab[18]=7'h21;
        tab[19]=7'h07;
        tab[20]=7'h30;
        tab[21]=7'h22;
        tab[22]=7'h15;
        tab[23]=7'h2F;
        tab[24]=7'h08;
        tab[25]=7'h16;
        tab[26]=7'h23;
        tab[27]=7'h09;
        tab[28]=7'h32;
        tab[29]=7'h24;
        tab[30]=7'h17;
        tab[31]=7'h31;
        tab[32]=7'h0A;
        tab[33]=7'h18;
        tab[34]=7'h25;
        tab[35]=7'h0B;
        tab[36]=7'h34;
        tab[37]=7'h26;
        tab[38]=7'h19;
        tab[39]=7'h33;
        tab[40]=7'h6A;
        tab[41]=7'h1A;
        tab[42]=7'h27;
        tab[43]=7'h0C;
        tab[44]=7'h36;
        tab[45]=7'h29;
        tab[46]=7'h1B;
        tab[47]=7'h35;
        tab[48]=7'h1D;
        tab[49]=7'h64;
        tab[50]=7'h28;
        tab[51]=7'h50;
        tab[52]=7'h39;
        tab[53]=7'h0D;
        tab[54]=7'h1C;
        tab[55]=7'h37;
        tab[56]=7'h02;
        tab[57]=7'h01;
        tab[58]=7'h3A;
        tab[59]=7'h03;
        tab[60]=7'h3D;
        tab[61]=7'h3C;
        tab[62]=7'h11;
        tab[63]=7'h6E;
        alt[2]=7'h4F;
        alt[3]=7'h77;
        alt[4]=7'h71;
        alt[5]=7'h73;
        alt[6]=7'h75;
        alt[7]=7'h53;
    end
    reg [7:0] mem [0:15]; reg [4:0] wp, rp; reg [5:0] idx; reg [63:0] prev; reg [7:0] altf; // altf[k]: key k (0..7) latched as shifted
    wire [4:0] used = wp - rp;
    assign kb_valid = (wp != rp); assign kb_data = mem[rp[3:0]];
    wire phys_sh = keys[15] | keys[52];
    wire supp = |altf;
    wire is_sh = (idx == 6'd15) | (idx == 6'd52);
    wire spec = (idx == 6'd2) | (idx == 6'd3) | (idx == 6'd4) | (idx == 6'd5) | (idx == 6'd6) | (idx == 6'd7);
    wire cur = is_sh ? (keys[idx] & ~supp) : keys[idx];
    wire chg = cur != prev[idx];
    wire setalt = spec & keys[idx] & ~prev[idx] & phys_sh;
    wire altn = spec & (altf[idx[2:0]] | setalt);
    wire useralt = altn;
    wire [6:0] code = useralt ? alt[idx[2:0]] : tab[idx];
    wire sh_sent = prev[15] | prev[52];
    always @(posedge clk) begin
        if (rst) begin wp <= 0; rp <= 0; idx <= 0; prev <= 64'd0; altf <= 8'd0; end
        else begin
            if (kb_pop && kb_valid) rp <= rp + 1'b1;
            idx <= idx + 1'b1;
            // latch "shifted" for a freshly pressed special key (before it is sent) so the shift gets hidden first
            if (setalt) altf[idx[2:0]] <= 1'b1;
            if (spec && !keys[idx] && !prev[idx]) altf[idx[2:0]] <= 1'b0; // released before it was sent
            if (chg && tab[idx] != 7'h00) begin
                if (cur) begin // make (a shifted special key waits until the shift break has been sent)
                    if (used < 16 && !(altn && sh_sent)) begin
                        prev[idx] <= 1'b1; mem[wp[3:0]] <= {1'b0, code}; wp <= wp + 1'b1;
                    end
                end else if (used < 16) begin // break (shift make returns only after altf is cleared here)
                    prev[idx] <= 1'b0; mem[wp[3:0]] <= {1'b1, code}; wp <= wp + 1'b1;
                    if (spec) altf[idx[2:0]] <= 1'b0;
                end
            end
        end
    end
endmodule
