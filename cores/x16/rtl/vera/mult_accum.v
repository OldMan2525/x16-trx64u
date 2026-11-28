// Replaces src/vera/mult_accum.v (iCE40 SB_MAC16 via pmi_dsp). Same module name/ports; bit-exact
// behavioural model of the SB_MAC16 configuration upstream uses (yosys techlibs/ice40/cells_sim.v):
// signed 16x16 multiply, unregistered inputs, accumulator registers Q (top/bot 16 bit) with async reset,
// hold and load (C/D = input_b/input_a), output = adder output {iP,iR} (non registered).
//   O = {OLOAD ? b : f(top), OLOAD ? a : f(bot)};  f = (M +/- Q) with the upstream add/sub inversion trick
module mult_accum (
    input  wire        clk,
    input  wire [15:0] input_a_16,
    input  wire [15:0] input_b_16,
    input  wire        mult_enabled,
    input  wire        reset_accum,
    input  wire        accumulate,
    input  wire        add_or_sub,
    output wire [31:0] output_32);

    wire signed [31:0] prod = $signed(input_a_16) * $signed(input_b_16);
    reg [15:0] q_top, q_bot;               // iQ, iS

    wire sub = add_or_sub;
    // bottom half: iZ + (iY ^ sub) + 0
    wire [16:0] yz = {1'b0, prod[15:0]} + {1'b0, q_bot ^ {16{sub}}};
    wire        lco = yz[16];
    // top half: iX + (iW ^ sub) + LCO
    wire [16:0] xw = {1'b0, prod[31:16]} + {1'b0, q_top ^ {16{sub}}} + {16'd0, lco};

    wire load = !mult_enabled;
    wire [15:0] ip = load ? input_b_16 : (xw[15:0] ^ {16{sub}});
    wire [15:0] ir = load ? input_a_16 : (yz[15:0] ^ {16{sub}});

    always @(posedge clk or posedge reset_accum)
        if (reset_accum) begin q_top <= 16'd0; q_bot <= 16'd0; end
        else if (accumulate) begin q_top <= ip; q_bot <= ir; end

    assign output_32 = {ip, ir};
endmodule
