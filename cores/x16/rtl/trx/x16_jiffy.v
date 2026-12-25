// x16_jiffy: one byte of the JiffyDOS serial protocol in hardware (issue #6), clk_m. The KERNAL's serial code (patched by the app in the user's own ROM image, app/jiffy/x16_jiffy.s)
// starts a byte and polls; the bit cells, which have to be right to a few microseconds, do not depend on the CPU's kind, speed or cache misses.
//   $9F5C W  send this byte            R  the byte received
//   $9F5D W  send this byte with EOI
//   $9F5E W  $00 forget the device (a new TALK / LISTEN), $80 the addressed device speaks the protocol, $01 receive a byte
//         R  b7 busy, b6 the device speaks the protocol, b1 no answer (receive), b0 EOI (receive)
// Between bytes the VIA holds the lines as the KERNAL left them, and that is where the engine begins and ends: talker = CLK low, DATA released; listener = CLK released, DATA low.
// Bits (a 1 is a pulled line when the host sends, a released line when the device sends), times after the starting edge:
//   send     the device releases DATA (ready); CLK released = 0 us; 11.2: CLK b4 DATA b5; 24.4: b6 b7; 35.5: b3 b1; 46.5: b2 b0; 59.2: CLK low = more, CLK high = EOI (low at 82)
//            (the device samples at 17, 30, 41, 54 and 67 us: sd2iec lpc17xx/fastloader-ll.c)
//   receive  the device releases CLK (ready); DATA released = 0 us; sampled at 15, 25.5, 36.5, 47.5: CLK b0 DATA b1, b2 b3, b4 b5, b6 b7; 58.5: CLK low = more, CLK high and
//            DATA low = EOI, both high = no answer; 62.5: DATA low (the device changes at 10, 20, 31, 41 and 52 us)
module x16_jiffy (
    input  wire       clk, rst,
    input  wire       wr,                       // strobe: the CPU writes register a
    input  wire [1:0] a,
    input  wire [7:0] wdata,
    output wire [7:0] rdata,
    output wire       own,                      // 1: the lines are the engine's
    output reg        clk_o, data_o,            // 1 = released
    input  wire       clk_i, data_i             // the bus, 1 = high
);
    localparam [1:0] IDLE = 2'd0, TX = 2'd1, RX = 2'd2;
    reg [1:0]  st = IDLE;
    reg        run = 1'b0;                      // the bit cells have begun
    reg [12:0] t = 13'd0;                       // 40 ns
    reg [2:0]  rdy = 3'd0;                      // the ready line high for some clocks (a glitch is no start)
    reg [7:0]  b = 8'd0;
    reg        eoi_tx = 1'b0, eoi = 1'b0, err = 1'b0, act = 1'b0, acked = 1'b0;
    assign own = (st != IDLE);
    assign rdata = (a == 2'd2) ? {own, act, 4'd0, err, eoi} : (a == 2'd3) ? 8'h9F : b;
    wire ready = (st == TX) ? data_i : clk_i;

    always @(posedge clk) begin
        if (rst) begin
            st <= IDLE; act <= 1'b0; run <= 1'b0; clk_o <= 1'b1; data_o <= 1'b1; eoi <= 1'b0; err <= 1'b0;
        end else begin
            if (st != IDLE) begin
                rdy <= ready ? (rdy == 3'd7 ? rdy : rdy + 3'd1) : 3'd0;
                if (!run) begin
                    if (rdy == 3'd7) begin
                        run <= 1'b1; t <= 13'd0; acked <= 1'b0;
                        clk_o <= 1'b1; data_o <= 1'b1;
                    end
                end else t <= t + 13'd1;
            end
            if (st == TX && run) begin
                case (t)
                    13'd280:  begin clk_o <= !b[4]; data_o <= !b[5]; end
                    13'd610:  begin clk_o <= !b[6]; data_o <= !b[7]; end
                    13'd888:  begin clk_o <= !b[3]; data_o <= !b[1]; end
                    13'd1163: begin clk_o <= !b[2]; data_o <= !b[0]; end
                    13'd1480: begin clk_o <= eoi_tx; data_o <= 1'b1; end
                    13'd2050: clk_o <= 1'b0;
                    default: ;
                endcase
                // over when the device has taken DATA low (busy with the byte): only then is DATA high again "ready for the next". A device that never does so ends it by time.
                if (t > 13'd1600 && !data_i) acked <= 1'b1;
                if (t > 13'd2100 && (acked || t > 13'd6000)) begin st <= IDLE; run <= 1'b0; end
            end
            if (st == RX && run) begin
                case (t)
                    13'd375:  b[1:0] <= {data_i, clk_i};
                    13'd638:  b[3:2] <= {data_i, clk_i};
                    13'd912:  b[5:4] <= {data_i, clk_i};
                    13'd1188: b[7:6] <= {data_i, clk_i};
                    13'd1462: begin eoi <= clk_i & !data_i; err <= clk_i & data_i; end
                    13'd1562: data_o <= 1'b0;
                    13'd1850: begin st <= IDLE; run <= 1'b0; end
                    default: ;
                endcase
            end
            if (wr) begin
                if (a[1] == 1'b0) begin                       // send
                    b <= wdata; eoi_tx <= a[0]; st <= TX; run <= 1'b0; rdy <= 3'd0; clk_o <= 1'b0; data_o <= 1'b1;
                end else if (a == 2'd2) begin
                    if (wdata[0]) begin                       // receive
                        st <= RX; run <= 1'b0; rdy <= 3'd0; clk_o <= 1'b1; data_o <= 1'b0; eoi <= 1'b0; err <= 1'b0;
                    end else begin
                        act <= wdata[7]; st <= IDLE; run <= 1'b0;
                    end
                end
            end
        end
    end
endmodule
