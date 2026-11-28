// x16_keys: C64U key matrix -> PS/2 set-2 make/break bytes in a 16-deep FIFO (read by x16_smc reg 0x07).
// keys[col*8+row] = 1 when pressed (host/c64u_keyboard.v). Scans one matrix index per clk_m; on a change pushes
// [E0] [F0 on release] code (up to 3 bytes) only if the FIFO has room, else retries on the next sweep.
// Mapping (positional, C64 key -> X16/PC key; X16 KERNAL treats Alt as the Commodore key, Esc as STOP):
//  col0: DEL=Backspace RETURN=Enter CRSR-RT=E0 Right F7=F7 F1=F1 F3=F3 F5=F5 CRSR-DN=E0 Down
//  col1: 3 W A 4 Z S E LSHIFT      col2: 5 R D 6 C F T X      col3: 7 Y G 8 B H U V      col4: 9 I J 0 M K O N
//  col5: + =KP+  P L - . : =;  @=[  , ; col6: GBP=\  *=KP*  ;='  HOME=E0 Home  RSHIFT  '='=  ^=E0 PgUp  /
//  col7: 1  <-=`  CTRL  2  SPACE  C==Alt  Q  RUN/STOP=Esc
// Shift+cursor is NOT translated (X16 sees Shift+Down); no RESTORE/NMI here (use x16_smc nmi path elsewhere).
module x16_keys (
    input  wire clk, input wire rst, input wire [63:0] keys,
    output wire [7:0] kb_data, output wire kb_valid, input wire kb_pop
);
    reg [8:0] tab [0:63]; // {ext, code}
    integer i;
    initial begin
        for (i = 0; i < 64; i = i + 1) tab[i] = 9'h000;
        tab[0]=9'h066; tab[1]=9'h05A; tab[2]=9'h174; tab[3]=9'h083; tab[4]=9'h005; tab[5]=9'h004; tab[6]=9'h003; tab[7]=9'h172;
        tab[8]=9'h026; tab[9]=9'h01D; tab[10]=9'h01C; tab[11]=9'h025; tab[12]=9'h01A; tab[13]=9'h01B; tab[14]=9'h024; tab[15]=9'h012;
        tab[16]=9'h02E; tab[17]=9'h02D; tab[18]=9'h023; tab[19]=9'h036; tab[20]=9'h021; tab[21]=9'h02B; tab[22]=9'h02C; tab[23]=9'h022;
        tab[24]=9'h03D; tab[25]=9'h035; tab[26]=9'h034; tab[27]=9'h03E; tab[28]=9'h032; tab[29]=9'h033; tab[30]=9'h03C; tab[31]=9'h02A;
        tab[32]=9'h046; tab[33]=9'h043; tab[34]=9'h03B; tab[35]=9'h045; tab[36]=9'h03A; tab[37]=9'h042; tab[38]=9'h044; tab[39]=9'h031;
        tab[40]=9'h079; tab[41]=9'h04D; tab[42]=9'h04B; tab[43]=9'h04E; tab[44]=9'h049; tab[45]=9'h04C; tab[46]=9'h054; tab[47]=9'h041;
        tab[48]=9'h05D; tab[49]=9'h07C; tab[50]=9'h052; tab[51]=9'h16C; tab[52]=9'h059; tab[53]=9'h055; tab[54]=9'h17D; tab[55]=9'h04A;
        tab[56]=9'h016; tab[57]=9'h00E; tab[58]=9'h014; tab[59]=9'h01E; tab[60]=9'h029; tab[61]=9'h011; tab[62]=9'h015; tab[63]=9'h076;
    end
    reg [7:0] mem [0:15]; reg [4:0] wp, rp; reg [5:0] idx; reg [63:0] prev;
    wire [4:0] used = wp - rp;
    assign kb_valid = (wp != rp); assign kb_data = mem[rp[3:0]];
    wire cur = keys[idx]; wire chg = cur != prev[idx]; wire [8:0] t = tab[idx];
    wire [2:0] need = (t[8] ? 3'd1 : 3'd0) + (cur ? 3'd1 : 3'd2) ;
    wire skip = (t[7:0] == 8'h00);
    always @(posedge clk) begin
        if (rst) begin wp <= 0; rp <= 0; idx <= 0; prev <= 64'd0; end
        else begin
            if (kb_pop && kb_valid) rp <= rp + 1'b1;
            idx <= idx + 1'b1;
            if (chg) begin
                if (skip) prev[idx] <= cur;
                else if (used + need <= 16) begin
                    prev[idx] <= cur;
                    // up to 3 bytes written in one clock via three ports
                    case ({t[8], cur})
                        2'b01: begin mem[wp[3:0]] <= t[7:0]; wp <= wp + 1'b1; end                  // make
                        2'b00: begin mem[wp[3:0]] <= 8'hF0; mem[wp[3:0]+1'b1] <= t[7:0]; wp <= wp + 2'd2; end
                        2'b11: begin mem[wp[3:0]] <= 8'hE0; mem[wp[3:0]+1'b1] <= t[7:0]; wp <= wp + 2'd2; end
                        2'b10: begin mem[wp[3:0]] <= 8'hE0; mem[wp[3:0]+1'b1] <= 8'hF0; mem[wp[3:0]+2'd2] <= t[7:0]; wp <= wp + 2'd3; end
                    endcase
                end
            end
        end
    end
endmodule
