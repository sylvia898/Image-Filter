`timescale 1ns / 1ns

module tb();

reg CLOCK_50 = 0;
reg [9:0] SW = 0;
reg [3:0] KEY = 4'b1111;
wire [(8*6) - 1:0] HEX;
wire [9:0] LEDR;

reg key_action = 0;
reg [7:0] scan_code = 0;
wire [2:0] ps2_lock_control;

// 320x240 VGA coordinates & pixel outputs to DESim
wire [8:0] nr_x, label_x, VGA_X;
wire [7:0] nr_y, label_y, VGA_Y;
wire [23:0] nr_colour, label_colour, VGA_COLOR;
wire nr_plot, label_active, label_plot, plot;
wire [31:0] GPIO;

initial $sim_fpga(CLOCK_50, SW, KEY, LEDR, HEX, key_action, scan_code,
                  ps2_lock_control, VGA_X, VGA_Y, VGA_COLOR, plot, GPIO);

always #10 CLOCK_50 <= ~CLOCK_50;

wire resetn = KEY[0];

// Bridge DESim keyboard events (key_action, scan_code) -> serial PS2_CLK & PS2_DAT
reg PS2_CLK = 1'b1;
reg PS2_DAT = 1'b1;
reg [10:0] ps2_frame;
integer b;

always @(key_action) begin
    ps2_frame = {1'b1, 1'b1, scan_code, 1'b0}; // stop, parity, 8-bit scan_code, start
    for (b = 0; b < 11; b = b + 1) begin
        PS2_DAT = ps2_frame[b];
        #100;
        PS2_CLK = 1'b0;
        #100;
        PS2_CLK = 1'b1;
    end
end

// PS/2 Keyboard Decoder
wire key_valid;
wire [3:0] key_value;
ps2_keyboard_decoder KBD (CLOCK_50, resetn, PS2_CLK, PS2_DAT, key_valid, key_value);

// KEY[1] Start Pulse & Weight Entry
wire start_weight_entry;
key_pulse KP_START (CLOCK_50, resetn, KEY[1], start_weight_entry);

wire signed [7:0] custom_weight, signed_number;
wire [3:0] custom_shift, entry;
wire weights_changed;
wire [3:0] k;

weight_entry WE (
    CLOCK_50, resetn, start_weight_entry, key_valid, key_value, k,
    custom_weight, custom_shift, entry, signed_number, weights_changed
);

// HEX Displays
wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5;
signed_hex_display HEX_WEIGHT (signed_number, HEX0, HEX1, HEX2);
hex_decoder HEX_ENTRY (entry, HEX4);
assign HEX3 = 7'b1111111;
assign HEX5 = 7'b1111111;

assign HEX = {1'b1, HEX0, 1'b1, HEX1, 1'b1, HEX2, 1'b1, HEX3, 1'b1, HEX4, 1'b1, HEX5};

// Neighbourhood Reader & Split Image ROM (320x240 -> 17-bit address)
wire [16:0] rom_address;
wire [23:0] colour;
wire win_start, pix_valid, filter_valid, done;
wire [23:0] filter_pix, filter_result;

image_rom IR (CLOCK_50, rom_address, colour);

neighbourhood_reader NR (
    CLOCK_50, resetn, SW[2:0], filter_valid, colour, filter_result,
    nr_x, nr_y, rom_address, k, win_start, pix_valid, nr_plot, done, nr_colour, filter_pix
);

// RGB Filter Core
filter_core_rgb FC (
    CLOCK_50, resetn, win_start, filter_pix, pix_valid, k,
    SW[2:0], custom_weight, custom_shift, filter_result, filter_valid
);

// Filter Label Overlay
filter_label_overlay FLO (
    CLOCK_50, resetn, done, SW[2:0],
    label_active, label_plot, label_x, label_y, label_colour
);

// Mux between Neighbourhood Reader and Label Overlay
assign VGA_COLOR = label_active ? label_colour : nr_colour;
assign VGA_X     = label_active ? label_x      : nr_x;
assign VGA_Y     = label_active ? label_y      : nr_y;
assign plot      = label_active ? label_plot   : nr_plot;

assign LEDR[0] = done;
assign LEDR[1] = weights_changed;
assign LEDR[9:2] = 8'd0;

// Read output_test_image_2.mif (BIN radix) into split IR.mem_a / mem_b / mem_c for DESim
integer fd, c;
reg [16:0] addr;
reg [23:0] pixel_val;
reg [8*256-1:0] line;
integer i, colon_pos;
integer count;

initial begin
    count = 0;
    fd = $fopen("output_test_image_2.mif", "r");
    if (fd == 0) begin
        $display("ERROR: Could not open output_test_image_2.mif in sim/ folder.");
    end else begin
        while (!$feof(fd)) begin
            line = 0;
            c = $fgets(line, fd);
            colon_pos = -1;
            for (i = 0; i < 256; i = i + 1) begin
                if (line[i*8 +: 8] == ":")
                    colon_pos = i;
            end
            if (colon_pos > 0) begin
                addr = 17'd0;
                pixel_val = 24'd0;
                // characters before the colon (higher indices) = address
                for (i = 255; i > colon_pos; i = i - 1) begin
                    if (line[i*8 +: 8] == "0")
                        addr = {addr[15:0], 1'b0};
                    else if (line[i*8 +: 8] == "1")
                        addr = {addr[15:0], 1'b1};
                end
                // characters after the colon (lower indices) = 24-bit data
                for (i = colon_pos - 1; i >= 0; i = i - 1) begin
                    if (line[i*8 +: 8] == "0")
                        pixel_val = {pixel_val[22:0], 1'b0};
                    else if (line[i*8 +: 8] == "1")
                        pixel_val = {pixel_val[22:0], 1'b1};
                end
                IR.mem_a[addr] = pixel_val[23:14];
                IR.mem_b[addr] = pixel_val[13:4];
                IR.mem_c[addr] = pixel_val[3:0];
                count = count + 1;
            end
        end
        $fclose(fd);
        $display("Loaded %0d pixels from output_test_image_2.mif", count);
    end
end

endmodule