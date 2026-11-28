// Derived from src/vera/audio/audio.v: dacif/I2S removed. Outputs the PSG+PCM sum as
// signed 16 bit (saturated from the 24-bit sum) with a strobe every 512 clk (48.828 kHz
// at 25 MHz, the same rate the upstream dacif used). The scaling of the saturation
// (no shift) is a guess: check against the real X16 loudness on first run.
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

    wire signed [22:0] psg_left, psg_right, pcm_left, pcm_right;
    psg psg(.rst(rst), .clk(clk), .attr_addr(attr_addr), .attr_wrdata(attr_wrdata),
        .attr_write(attr_write), .next_sample(next_sample),
        .left_audio(psg_left), .right_audio(psg_right));
    pcm pcm(.rst(rst), .clk(clk), .next_sample(next_sample), .sample_rate(sample_rate),
        .mode_stereo(mode_stereo), .mode_16bit(mode_16bit), .volume(volume),
        .fifo_reset(fifo_reset), .fifo_wrdata(fifo_wrdata), .fifo_write(fifo_write),
        .fifo_full(fifo_full), .fifo_almost_empty(fifo_almost_empty), .fifo_empty(fifo_empty),
        .left_audio(pcm_left), .right_audio(pcm_right));

    wire signed [23:0] ls = psg_left + pcm_left;
    wire signed [23:0] rs = psg_right + pcm_right;
    function signed [15:0] sat(input signed [23:0] v);
        sat = (v > 24'sd32767) ? 16'sh7FFF : (v < -24'sd32768) ? 16'sh8000 : v[15:0];
    endfunction
    // latch the previous sample's outputs at next_sample (psg/pcm recompute afterwards)
    always @(posedge clk) begin
        strobe <= next_sample;
        if (next_sample) begin left <= sat(ls); right <= sat(rs); end
    end
endmodule
