// x16_keys: C64U key matrix -> IBM "key number" events (what the real X16 SMC firmware hands the KERNAL).
// Protocol (x16-rom kernal/drivers/x16/ps2kbd.s fetch_key_code, keymap/keycode_table.txt): KERNAL reads ONE byte per event
// from SMC reg 0x07: bit7 = 0 key down / 1 key up, bits6:0 = IBM key number 1..126; 0 = no event. This module emits that
// byte into a 16-deep FIFO (read by x16_smc). keys[col*8+row] = 1 when pressed (host/c64u_keyboard.v).
// Mapping (C64 key -> X16 key number; unshifted X16 legend where possible, else same position; Alt = Commodore key, Pause/Break = STOP):
//  col0: DEL=Backspace 0F  RETURN=Enter 2B  CRSR RT/LT=Right 59 (Left 4F with shift)  F7=76 (F8 77)  F1=70 (F2 71)
//        F3=72 (F4 73)  F5=74 (F6 75)  CRSR DN/UP=Down 54 (Up 53 with shift)
//  col1: 3 W A 4 Z S E LSHIFT(2C)   col2: 5 R D 6 C F T X   col3: 7 Y G 8 B H U V   col4: 9 I J 0 M K O N
//  col5: +=KP+ 6A  P  L  -=0C  .=36  :=' 29  @=[ 1B  ,=35
//  col6: GBP=\ 1D  *=KP* 64  ;=28  HOME=50  RSHIFT(39)  '='=0D  ^=] 1C  /=37
//  col7: 1  <-=` 01  CTRL=3A  2  SPACE=3D  C==Alt 3C  Q  RUN/STOP=Pause 7E (KERNAL: kbdbuf $03 stop, $83 with Shift = run; Esc is only a PETSCII $1B)
// Per-key translation (C64 legend wins over the PC legend; X16 default layout ABC/X16 or US, PETSCII mode, keymap/klc/*.klc(patch)):
// each key has two entries (C64 shift up/down) = {send, ovr, pc_shift, pc_alt, keynum}. ovr=1: the emulated PC modifiers are forced
// (Shift = pc_shift, Alt = pc_alt) while the key is held; ovr=0: key sent as is, PC shift follows the real C64 shift keys.
// Press: force set, modifier make/break events are sent first, then the key make (keynum remembered per key). Release: key break,
// then the modifiers are restored to the real SHIFT / C= state. Shift lock = left shift (same matrix line). Entries (C64 -> sent):
//   Shift+CRSR/F1/F3/F5/F7 -> Left/Up/F2/F4/F6/F8, shift hidden;  ':' -> PC Shift+; , Shift+: -> '[' ;  ';' ok, Shift+; -> ']'
//   '@' -> PC Shift+2, Shift+@ -> PC Shift+[ ($BA);  up arrow -> PC Shift+6 ($5E), Shift+up arrow -> PC Shift+` (pi $DE)
//   Shift+2 -> PC Shift+' (dquote);  Shift+6 -> PC Shift+7 (&);  Shift+7 -> PC ' ;  Shift+8 -> PC Shift+9 ;  Shift+9 -> PC Shift+0
//   Shift+0, Shift+=, Shift+<- -> nothing;  Shift++ -> PC Alt+` ($DB cross, real shift hidden);  Shift+* -> PC Shift+] ($C0).
//   C= held (own table, no Shift added): ++ -> Alt+= ($A6)  @ -> Alt+[ ($A4)  * -> Alt+] ($DF)  <- ^ : = -> nothing; others Alt+key.
//   A force ends when the next key goes down: a 2 that stays down after a quote (fast typing, a slow key) would make the next letters graphics and RETURN a Shift+RETURN.
//   Guard: Alt+Shift is only ever reported down together for the real C=+SHIFT (case toggle); breaks are sent before makes.  RESTORE is not in the matrix.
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
        tab[63]=7'h7E;
        alt[2]=7'h4F;
        alt[3]=7'h77;
        alt[4]=7'h71;
        alt[5]=7'h73;
        alt[6]=7'h75;
        alt[7]=7'h53;
    end
    reg [7:0] mem [0:15]; reg [4:0] wp, rp; reg [5:0] idx;
    reg [63:0] sent, act, ov, ign; reg [6:0] sk [0:63];
    reg repL, repR, repA, fv, fa;
    wire [4:0] used = wp - rp;
    assign kb_valid = (wp != rp); assign kb_data = mem[rp[3:0]];
    wire s = keys[15] | keys[52];
    wire fo = |ov;
    wire c = keys[61], sh = s & ~c;   // sh: shift translations apply only without C= (C= has its own table below)
    wire realCS = c & s;             // the only combination allowed to put Alt+Shift on the X16 (case toggle)
    wire tL = fo ? fv : keys[15], tR = fo ? 1'b0 : keys[52], tA0 = c | (fo & fa);
    wire tA = tA0 & ~((tL | tR) & ~realCS);
    wire isM = (idx == 6'd15) | (idx == 6'd52) | (idx == 6'd61);
    // entry: {send, ovr, pc_shift, pc_alt, keynum}
    reg [10:0] e;
    always @* begin
        e = {1'b1, 1'b0, 2'b00, tab[idx]};
        case (idx)
            6'd2, 6'd3, 6'd4, 6'd5, 6'd6, 6'd7: if (sh) e = {1'b1, 1'b1, 2'b00, alt[idx[2:0]]};
            6'd35: if (sh) e[10] = 1'b0;                                   // Shift+0: nothing
            6'd32: if (sh) e = {4'b1110, 7'h0B};                           // Shift+9 -> PC Shift+0
            6'd27: if (sh) e = {4'b1110, 7'h0A};                           // Shift+8 -> PC Shift+9
            6'd24: if (sh) e = {4'b1100, 7'h29};                           // Shift+7 -> '
            6'd19: if (sh) e = {4'b1110, 7'h08};                           // Shift+6 -> PC Shift+7
            6'd59: if (sh) e = {4'b1110, 7'h29};                           // Shift+2 -> PC Shift+'
            6'd45: e = sh ? {4'b1100, 7'h1B} : {4'b1110, 7'h28};           // ':' = PC Shift+; ; Shift+: = '['
            6'd50: if (sh) e = {4'b1100, 7'h1C};                           // Shift+; -> ']'
            6'd46: e = sh ? {4'b1110, 7'h1B} : {4'b1110, 7'h03};           // '@' = PC Shift+2 ; Shift+@ = PC Shift+[ ($BA)
            6'd54: e = sh ? {4'b1110, 7'h01} : {4'b1110, 7'h07};           // up arrow = PC Shift+6 ; Shift+ = PC Shift+` (pi)
            6'd53: if (sh) e[10] = 1'b0;                                   // Shift+=: nothing
            6'd40: if (sh) e = {4'b1101, 7'h01};                           // Shift++ -> PC Alt+` ($DB)
            6'd49: if (sh) e = {4'b1110, 7'h1C};                           // Shift+* -> PC Shift+] ($C0)
            6'd57: if (s) e[10] = 1'b0;                                   // Shift+<-: nothing
            default: ;
        endcase
        if (c) begin // C= held: explicit C= table; no entry = plain key (Alt follows the real C=)
            e = {1'b1, 1'b0, 2'b00, tab[idx]};
            case (idx)
                6'd57, 6'd54, 6'd45, 6'd53: e[10] = 1'b0;                 // C=+<-, C=+up arrow, C=+':', C=+'=': nothing
                6'd40: e[6:0] = 7'h0D;                                    // C=++ -> Alt+= ($A6)
                6'd46: e[6:0] = 7'h1B;                                    // C=+@ -> Alt+[ ($A4)
                6'd49: e[6:0] = 7'h1C;                                    // C=+* -> Alt+] ($DF)
                default: ;
            endcase
        end
    end
    wire mmL = tL != repL, mmR = tR != repR, mmA = tA != repA, mm = mmL | mmR | mmA;
    // breaks before makes, so Alt and Shift are never down together on the X16 except for the real C=+SHIFT
    wire bL = mmL & ~tL, bR = mmR & ~tR, bA = mmA & ~tA, anyB = bL | bR | bA;
    wire selL = anyB ? bL : mmL, selR = anyB ? (~bL & bR) : (~mmL & mmR), selA = anyB ? (~bL & ~bR & bA) : (~mmL & ~mmR & mmA);
    always @(posedge clk) begin
        if (rst) begin wp <= 0; rp <= 0; idx <= 0; sent <= 0; act <= 0; ov <= 0; ign <= 0; repL <= 0; repR <= 0; repA <= 0; fv <= 0; fa <= 0; end
        else begin
            if (kb_pop && kb_valid) rp <= rp + 1'b1;
            idx <= idx + 1'b1;
            if (mm) begin // modifier sync has priority (one event per clock)
                if (used < 16) begin
                    mem[wp[3:0]] <= selL ? {~tL, 7'h2C} : selR ? {~tR, 7'h39} : {~tA, 7'h3C}; wp <= wp + 1'b1;
                    if (selL) repL <= tL; else if (selR) repR <= tR; else repA <= tA;
                end
            end else if (!isM && tab[idx] != 7'h00) begin
                if (!keys[idx]) begin
                    ign[idx] <= 1'b0;
                    if (sent[idx]) begin
                        if (used < 16) begin sent[idx] <= 1'b0; act[idx] <= 1'b0; ov[idx] <= 1'b0; mem[wp[3:0]] <= {1'b1, sk[idx]}; wp <= wp + 1'b1; end
                    end else begin act[idx] <= 1'b0; ov[idx] <= 1'b0; end // released before it was sent
                end else if (act[idx]) begin
                    if (!sent[idx] && used < 16) begin sent[idx] <= 1'b1; mem[wp[3:0]] <= {1'b0, sk[idx]}; wp <= wp + 1'b1; end
                end else if (!ign[idx]) begin // fresh press: pick entry, arm (force modifiers); key make follows next round
                    if (!e[10]) ign[idx] <= 1'b1;
                    else begin
                        act[idx] <= 1'b1; sk[idx] <= e[6:0];
                        ov <= e[9] ? (64'd1 << idx) : 64'd0;       // the newest key alone decides: a key still down (2 of a quote) forces nothing on it
                        if (e[9]) begin fv <= e[8]; fa <= e[7]; end
                    end
                end
            end
        end
    end
endmodule
