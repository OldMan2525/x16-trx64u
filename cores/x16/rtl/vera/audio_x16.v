// Derived from src/vera/audio/audio.v (community 47/48): dacif/I2S removed. Outputs the PSG+PCM sum as
// signed 16 bit with a strobe every 512 clk (48.828 kHz at 25 MHz, the same rate the upstream dacif used).
// Upstream feeds dacif {mix17, 7'b0} (24 bit, MSB aligned); the 16 bit sample is its top 16 bits = mix17[16:1].
module audio_x16(
    input  wire        rst, clk,
    input  wire  [5:0] attr_addr,
    input  wire  [7:0] attr_wrdata,
    input  wire        attr_write,
    input  wire  [7:0] sample_rate,
    input  wire        mode_stereo, mode_16bit,
    input  wire  [3:0] volume,
    input  wire        fifo_reset,
    input  wire  [7:0] fifo_wrdata,
    input  wire        fifo_write,
    output wire        fifo_full, fifo_almost_empty, fifo_empty,
    output reg signed [15:0] left, right,
    output reg         strobe);

    reg [8:0] div_r;
    always @(posedge clk or posedge rst) if (rst) div_r <= 0; else div_r <= div_r + 9'd1;
    wire next_sample = (div_r == 9'd0);

    wire [15:0] psg_left, psg_right, pcm_left, pcm_right;
    psg psg(.rst(rst), .clk(clk), .attr_addr(attr_addr), .attr_wrdata(attr_wrdata),
        .attr_write(attr_write), .next_sample(next_sample),
        .left_audio(psg_left), .right_audio(psg_right));
    pcm pcm(.rst(rst), .clk(clk), .next_sample(next_sample), .sample_rate(sample_rate),
        .mode_stereo(mode_stereo), .mode_16bit(mode_16bit), .volume(volume),
        .fifo_reset(fifo_reset), .fifo_wrdata(fifo_wrdata), .fifo_write(fifo_write),
        .fifo_full(fifo_full), .fifo_almost_empty(fifo_almost_empty), .fifo_empty(fifo_empty),
        .left_audio(pcm_left), .right_audio(pcm_right));

    wire [16:0] mix_l = {psg_left[15],  psg_left}  + {pcm_left[15],  pcm_left};
    wire [16:0] mix_r = {psg_right[15], psg_right} + {pcm_right[15], pcm_right};
    // latch the previous sample's outputs at next_sample (psg/pcm recompute afterwards)
    always @(posedge clk) begin
        strobe <= next_sample;
        if (next_sample) begin left <= mix_l[16:1]; right <= mix_r[16:1]; end
    end
endmodule
