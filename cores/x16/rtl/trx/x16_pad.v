// x16_pad: SNES controller model for the X16 joystick port (VIA1 port A).
// Pins (x16-rom kernal/drivers/x16/joystick.s:14-19): PA2 = LATCH, PA3 = CLK (both outputs, shared), PA4..PA7 = DATA of
// pads 4,3,2,1 (inputs). Feed latch_in/clk_in with the PA2/PA3 pin levels (= output when DDR=out), and OR/replace
// the data into the PA read: pa_data[7:4] (PA7 = pad1, PA6 = pad2, PA5 = pad3 = 1, PA4 = pad4 = 1, i.e. not present).
// padN word bit layout (1 = pressed; matches descriptor pad_names order):
//  0 Up 1 Down 2 Left 3 Right 4 B 5 Y 6 Select 7 Start 8 A 9 X 10 L 11 R  (12..15 unused)
// Serial order (active-low data): B,Y,Select,Start,Up,Down,Left,Right,A,X,L,R, then the 4 ID bits LOW (0000 = standard SNES
// pad, as a real one), then 1s. The KERNAL's joystick_scan treats ID 1111 as 'no controller' (joystick_get returns Y=$FF);
// programs that check presence (e.g. mandelbr8) then ignore the pad. Pads 1 and 2 therefore always report present.
// Behaviour as a real SNES pad: while LATCH is high the word is captured and bit 0 shows; each CLK rising edge with
// LATCH low advances one bit. The KERNAL reads while CLK is low, then raises CLK.
module x16_pad (
    input  wire clk, input wire rst,
    input  wire [15:0] pad1, input wire [15:0] pad2,
    input  wire latch_in, input wire clk_in,
    output wire [7:4] pa_data
);
    reg [3:0] ls, cs; // sync
    reg [15:0] s1, s2; reg [4:0] idx; reg cp;
    // serial position -> pad word bit
    function [3:0] bitof(input [3:0] i);
        case (i) 0:bitof=4; 1:bitof=5; 2:bitof=6; 3:bitof=7; 4:bitof=0; 5:bitof=1; 6:bitof=2; 7:bitof=3;
                 8:bitof=8; 9:bitof=9; 10:bitof=10; default:bitof=11; endcase
    endfunction
    wire lat = ls[1], ck = cs[1];
    always @(posedge clk) begin
        ls <= {ls[0], latch_in}; cs <= {cs[0], clk_in}; cp <= ck;
        if (rst) begin idx <= 0; s1 <= 0; s2 <= 0; end
        else if (lat) begin s1 <= pad1; s2 <= pad2; idx <= 0; end
        else if (ck & ~cp & idx != 5'd31) idx <= idx + 1'b1;
    end
    wire [3:0] bi = bitof(idx[3:0]);
    wire in12 = (idx < 12);
    wire id16 = (idx < 16);   // ID bits 12..15: driven low
    assign pa_data[7] = in12 ? ~s1[bi] : !id16;
    assign pa_data[6] = in12 ? ~s2[bi] : !id16;
    assign pa_data[5] = 1'b1;
    assign pa_data[4] = 1'b1;
endmodule
