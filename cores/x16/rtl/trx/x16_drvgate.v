// x16_drvgate (issue #10): keeps the virtual 1541's pulls off the IEC bus until the drive's own firmware runs.
// From its power-on or reset until its ROM has set up VIA 1 (about a second: RAM and ROM test) a 1541 pulls CLK and DATA low (its port bits are inputs, which read 1). The X16's KERNAL
// looks for AUTOBOOT.X16 0.27 s after the release, on the bus when no SD card is mounted (device 8): it takes the low DATA line for a drive's answer to ATN and then waits, without a time
// limit and with interrupts off, for DATA to go high. The drive missed that ATN and never lets go: no READY.
// So: after a power-on or reset of the drive its lines read released (1) until the drive has let go of both for SETTLE clocks in a row; from then on they pass unchanged until its next
// reset. While ATN is low the drive's own ATN logic holds DATA, so the gate never opens in the middle of a command. clk = cpu_clk, everything in here is in that domain.
`timescale 1ns / 1ps
module x16_drvgate #(
    parameter integer SETTLE = 1000             // 10 us at 100 MHz
) (
    input  wire clk,
    input  wire rst,
    input  wire power,                          // the drive's power bit
    input  wire drv_reset,                      // the drive is in reset
    input  wire clk_o, data_o,                  // from the drive, 0 = pulls the line low
    output wire bus_clk_o, bus_data_o           // to the bus
);
    reg on = 1'b0;
    reg [15:0] cnt = 16'd0;
    always @(posedge clk) begin
        if (rst || !power || drv_reset) begin on <= 1'b0; cnt <= 16'd0; end
        else if (!on) begin
            if (!(clk_o && data_o)) cnt <= 16'd0;
            else if (cnt == SETTLE - 1) on <= 1'b1;
            else cnt <= cnt + 16'd1;
        end
    end
    assign bus_clk_o  = clk_o  | ~on;
    assign bus_data_o = data_o | ~on;
endmodule
