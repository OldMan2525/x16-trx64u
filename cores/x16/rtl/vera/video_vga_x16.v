// Derived from src/vera/video/video_vga.v: adds de / line_start / frame_start strobes
// aligned with the vga_r/g/b output register (same pipeline delay as the pixel).
module video_vga_x16(
    input  wire        rst,
    input  wire        clk,
    input  wire [11:0] palette_rgb_data,
    output wire        next_frame,
    output wire        next_line,
    output wire        next_pixel,
    output wire        vblank_pulse,
    output reg   [3:0] vga_r,
    output reg   [3:0] vga_g,
    output reg   [3:0] vga_b,
    output reg         vga_hsync,
    output reg         vga_vsync,
    output reg         de,           // 1 while vga_r/g/b carry an active pixel
    output reg         line_start,   // 1 clk, with first pixel of each active line
    output reg         frame_start); // 1 clk, with first pixel of line 0

    assign next_pixel = 1'b1;
    parameter H_ACTIVE = 640, H_FRONT_PORCH = 16, H_SYNC = 96, H_BACK_PORCH = 48;
    parameter H_TOTAL = H_ACTIVE + H_FRONT_PORCH + H_SYNC + H_BACK_PORCH;
    parameter V_ACTIVE = 480, V_FRONT_PORCH = 10, V_SYNC = 2, V_BACK_PORCH = 33;
    parameter V_TOTAL = V_ACTIVE + V_FRONT_PORCH + V_SYNC + V_BACK_PORCH;

    reg [9:0] x_counter = 0;
    reg [9:0] y_counter = 0;
    wire h_last  = (x_counter == H_TOTAL - 1);
    wire v_last  = (y_counter == V_TOTAL - 1);
    wire v_last2 = (y_counter == V_TOTAL - 2);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
`ifdef __ICARUS__
            x_counter <= 10'd750;
            y_counter <= 10'd523;
`else
            x_counter <= 10'd0;
            y_counter <= 10'd0;
`endif
        end else begin
            x_counter <= h_last ? 10'd0 : (x_counter + 10'd1);
            if (h_last) y_counter <= v_last ? 10'd0 : (y_counter + 10'd1);
        end
    end

    wire hsync    = (x_counter >= H_ACTIVE + H_FRONT_PORCH && x_counter < H_ACTIVE + H_FRONT_PORCH + H_SYNC);
    wire vsync    = (y_counter >= V_ACTIVE + V_FRONT_PORCH && y_counter < V_ACTIVE + V_FRONT_PORCH + V_SYNC);
    wire active   = (x_counter < H_ACTIVE) && (y_counter < V_ACTIVE);
    wire line_pre = active && (x_counter == 0);
    wire frm_pre  = line_pre && (y_counter == 0);

    assign vblank_pulse = h_last && (y_counter == V_ACTIVE - 1);
    assign next_frame   = h_last && v_last2;
    assign next_line    = h_last;

    reg [1:0] hsync_r, vsync_r, active_r, line_r, frm_r;
    always @(posedge clk) begin
        hsync_r  <= {hsync_r[0], hsync};
        vsync_r  <= {vsync_r[0], vsync};
        active_r <= {active_r[0], active};
        line_r   <= {line_r[0], line_pre};
        frm_r    <= {frm_r[0], frm_pre};
    end

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            vga_r <= 0; vga_g <= 0; vga_b <= 0;
            vga_hsync <= 1; vga_vsync <= 1;
            de <= 0; line_start <= 0; frame_start <= 0;
        end else begin
            if (active_r[1]) begin
                vga_r <= palette_rgb_data[11:8];
                vga_g <= palette_rgb_data[7:4];
                vga_b <= palette_rgb_data[3:0];
            end else begin
                vga_r <= 0; vga_g <= 0; vga_b <= 0;
            end
            vga_hsync   <= ~hsync_r[1];
            vga_vsync   <= ~vsync_r[1];
            de          <= active_r[1];
            line_start  <= line_r[1];
            frame_start <= frm_r[1];
        end
    end
endmodule
