module load_display(CLOCK_50, KEY, VGA_R, VGA_G, VGA_B, VGA_HS, VGA_VS, VGA_BLANK_N, VGA_SYNC_N, VGA_CLK, SW, PS2_CLK, PS2_DAT, HEX0, HEX1, HEX2, HEX3, HEX4, HEX5);
	
	input CLOCK_50;
	input [3:0] KEY;
	input [9:0] SW;
	input PS2_CLK, PS2_DAT;
	
	output [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5;
	output [7:0] VGA_R, VGA_G, VGA_B;
	output VGA_HS, VGA_VS, VGA_BLANK_N, VGA_SYNC_N, VGA_CLK;
	
	wire resetn = KEY[0];
	
	// Start pulse for custom weight entry (KEY[1])
   wire start_weight_entry;
	
   key_pulse KP_START (CLOCK_50, resetn, KEY[1], start_weight_entry);

   // PS/2 Keyboard Decoder (Partner A)
   wire key_valid;
   wire [3:0] key_value;
	
   ps2_keyboard_decoder KBD (CLOCK_50, resetn, PS2_CLK, PS2_DAT, key_valid, key_value);
	 
	
	wire [8:0] x;
	wire [7:0] y;
	wire [16:0] rom_address;
	wire [23:0] colour;
	wire [3:0] k;
	wire win_start, pix_valid, filter_valid, plot, done;
	wire [23:0] vga_colour, filter_pix, filter_result;
	
	image_rom IR(CLOCK_50, rom_address, colour);
	
	neighbourhood_reader NR (CLOCK_50, resetn, SW[2:0], weights_changed, filter_valid, colour, filter_result, x, y, rom_address, k, win_start, pix_valid, plot, done, vga_colour, filter_pix);
	
	wire signed [7:0] custom_weight, signed_number;
	wire [3:0] custom_shift, entry;
	wire weights_changed;
	
	weight_entry WE (CLOCK_50, resetn, start_weight_entry, key_valid, key_value, k, custom_weight, custom_shift, entry, signed_number, weights_changed);
	
	signed_hex_display HEX_WEIGHT (signed_number, HEX0, HEX1, HEX2);
	
	hex_decoder HEX_ENTRY (entry, HEX4);
	
	assign HEX3 = 7'b1111111;
	assign HEX5 = 7'b1111111;
	
	filter_core_rgb FC (CLOCK_50, resetn, win_start, filter_pix, pix_valid, k, SW[2:0], custom_weight, custom_shift, filter_result, filter_valid);

	wire label_active, label_plot;
	wire [8:0] label_x;
	wire [7:0] label_y;
	wire [23:0] label_colour;

	filter_label_overlay FLO (CLOCK_50, resetn, done, SW[2:0], weights_changed, label_active, label_plot, label_x, label_y, label_colour);

	wire [23:0] mux_colour = label_active ? label_colour : vga_colour;
	wire [8:0] mux_x = label_active ? label_x : x;
	wire [7:0] mux_y = label_active ? label_y : y;
	wire mux_plot = label_active ? label_plot : plot;
	 
	vga_adapter VGA (resetn, CLOCK_50, mux_colour, mux_x, mux_y, mux_plot, VGA_R, VGA_G, VGA_B, VGA_HS, VGA_VS, VGA_BLANK_N, VGA_SYNC_N, VGA_CLK);
	
	defparam VGA.RESOLUTION = "320x240";
	defparam VGA.COLOR_DEPTH = 24;
	defparam VGA.BACKGROUND_IMAGE = "black_2.mif";


endmodule

// ------------------------------------------------------------------------

module image_rom(clock, address, colour);

	input clock;
	input [16:0] address;
	output [23:0] colour;
	
	wire [9:0] qa; // colour[23:14]
	wire [9:0] qb; // colour[13:4]
	wire [3:0] qc; // colour[3:0]
	
`ifdef ALTERA_RESERVED_QIS
	// Quartus: explicit M10K ROMs; maximum_depth forces an efficient block shape
	altsyncram rom_a (.address_a (address), .clock0 (clock), .q_a (qa));
	defparam rom_a.operation_mode = "ROM", rom_a.width_a = 10, rom_a.widthad_a = 17, rom_a.numwords_a = 76800,
	         rom_a.init_file = "output_test_image_2_a.mif", rom_a.intended_device_family = "Cyclone V",
	         rom_a.ram_block_type = "M10K", rom_a.maximum_depth = 1024;

	altsyncram rom_b (.address_a (address), .clock0 (clock), .q_a (qb));
	defparam rom_b.operation_mode = "ROM", rom_b.width_a = 10, rom_b.widthad_a = 17, rom_b.numwords_a = 76800,
	         rom_b.init_file = "output_test_image_2_b.mif", rom_b.intended_device_family = "Cyclone V",
	         rom_b.ram_block_type = "M10K", rom_b.maximum_depth = 1024;

	altsyncram rom_c (.address_a (address), .clock0 (clock), .q_a (qc));
	defparam rom_c.operation_mode = "ROM", rom_c.width_a = 4, rom_c.widthad_a = 17, rom_c.numwords_a = 76800,
	         rom_c.init_file = "output_test_image_2_c.mif", rom_c.intended_device_family = "Cyclone V",
	         rom_c.ram_block_type = "M10K", rom_c.maximum_depth = 4096;
`else
	// Simulation (DESim): plain arrays, filled by the testbench
	reg [9:0] mem_a [0:76799];
	reg [9:0] mem_b [0:76799];
	reg [3:0] mem_c [0:76799];
	reg [9:0] qa_r;
	reg [9:0] qb_r;
	reg [3:0] qc_r;
	
	always@(posedge clock) begin
		qa_r <= mem_a[address];
		qb_r <= mem_b[address];
		qc_r <= mem_c[address];
	end
	
	assign qa = qa_r;
	assign qb = qb_r;
	assign qc = qc_r;
`endif
	
	assign colour = {qa, qb, qc};

endmodule

// ------------------------------------------------------------------------

module neighbourhood_reader (clock, resetn, filter_select, weights_changed, filter_valid, rom_data, filter_result, x, y, rom_address, k, win_start, pix_valid, plot, done, vga_colour, filter_pix);
	input clock, resetn, filter_valid, weights_changed;
	input [23:0] rom_data, filter_result;
	input [2:0] filter_select;
	output reg [8:0] x;
	output reg [7:0] y;
	output reg [16:0] rom_address;
	output reg [3:0] k; // 0-8 neighbour index
	output reg win_start, pix_valid, plot, done;
	output reg [23:0] vga_colour;
	output [23:0] filter_pix;
	
	parameter WIDTH  = 320;
	parameter HEIGHT = 240;
	
	assign filter_pix = rom_data;
	
	wire is_border = (x == 9'd0) || (x == WIDTH - 1) || (y == 8'd0) || (y == HEIGHT - 1);
	
	reg [8:0] neighbour_x;
	reg [7:0] neighbour_y;
	reg [2:0] prev_filter_select;
	wire filter_changed = (filter_select != prev_filter_select);
	
	always@(*) begin
		case (k)
			4'b0000: begin // top left
				neighbour_x = x - 1;
				neighbour_y = y - 1;
			end
			4'b0001: begin // top middle
				neighbour_x = x;
				neighbour_y = y - 1;
			end
			4'b0010: begin // top right
				neighbour_x = x + 1;
				neighbour_y = y - 1;
			end
			4'b0011: begin // middle left
				neighbour_x = x - 1;
				neighbour_y = y;
			end
			4'b0100: begin // middle middle -> the pixel we're on
				neighbour_x = x;
				neighbour_y = y;
			end
			4'b0101: begin // middle right
				neighbour_x = x + 1;
				neighbour_y = y;
			end
			4'b0110: begin // bottom left
				neighbour_x = x - 1;
				neighbour_y = y + 1;
			end
			4'b0111: begin // bottom middle
				neighbour_x = x;
				neighbour_y = y + 1;
			end
			4'b1000: begin // bottom right
				neighbour_x = x + 1;
				neighbour_y = y + 1;
			end
			default: begin
				neighbour_x = x;
				neighbour_y = y;
			end
		endcase
	end
	
	// FSM STATES ------------------
	parameter S_CHECK = 4'b0000;
	parameter S_BORD_ADDR = 4'b0001;
	parameter S_BORD_WAIT = 4'b0010;
	parameter S_BORD_PLOT = 4'b0011;
	parameter S_WIN_START = 4'b0100; 
	parameter S_NEIGH_ADDR = 4'b0101;
	parameter S_NEIGH_WAIT = 4'b0110;
	parameter S_NEIGH_FEED = 4'b0111;
	parameter S_FILT_WAIT = 4'b1000;
	parameter S_FILT_PLOT = 4'b1001; 
	parameter S_NEXT = 4'b1010;
	parameter S_DONE = 4'b1011; 
	
	reg [3:0] state, next_state;
	
	always@(*) begin
		next_state = state;
		win_start = 0;
		pix_valid = 0;
		plot = 0;
		done = 0;
		rom_address = (y*WIDTH + x);
		vga_colour = rom_data;
		
		if (filter_changed || weights_changed) begin
			next_state = S_CHECK;
		end
		else begin
			case (state)
				S_CHECK: begin
					if (is_border)
						next_state = S_BORD_ADDR;
					else
						next_state = S_WIN_START;
				end
				S_BORD_ADDR: begin
					rom_address = (y*WIDTH + x);
					next_state  = S_BORD_WAIT;
				end
				S_BORD_WAIT: begin
					rom_address = (y*WIDTH + x);
					next_state  = S_BORD_PLOT;
				end
				S_BORD_PLOT: begin
					vga_colour = rom_data;
					plot = 1;
					next_state = S_NEXT;
				end
				S_WIN_START: begin
					win_start  = 1'b1;
					next_state = S_NEIGH_ADDR;
				end
				S_NEIGH_ADDR: begin
					rom_address = (neighbour_y*WIDTH + neighbour_x);
					next_state  = S_NEIGH_WAIT;
				end
				S_NEIGH_WAIT: begin
					rom_address = (neighbour_y*WIDTH + neighbour_x);
					next_state  = S_NEIGH_FEED;
				end
				S_NEIGH_FEED: begin
					rom_address = (neighbour_y*WIDTH + neighbour_x);
					pix_valid = 1;
					if (k == 4'd8)
						next_state = S_FILT_WAIT;
					else
						next_state = S_NEIGH_ADDR;
				end
				S_FILT_WAIT: begin
					if (filter_valid)
						next_state = S_FILT_PLOT;
					else
						next_state = S_FILT_WAIT;
				end
				S_FILT_PLOT: begin
					vga_colour = filter_result;
					plot = 1;
					next_state = S_NEXT;
				end
				S_NEXT: begin
					if ((x == WIDTH - 1) && (y == HEIGHT - 1))
						next_state = S_DONE;
					else
						next_state = S_CHECK;
				end
				S_DONE: begin
					done = 1;
					plot = 0;
					next_state = S_DONE;
				end
				default: next_state = S_CHECK;
			endcase
		end
	end
	
	always@(posedge clock) begin
		if (!resetn || filter_changed || weights_changed) begin
			state <= S_CHECK;
			prev_filter_select <= filter_select;
			x <= 0;
			y <= 0;
			k <= 0;
		end
		else begin
			state <= next_state;
			
			if (state == S_WIN_START) begin
				k <= 0;
			end
			else if (state == S_NEIGH_FEED && k < 4'd8) begin
				k <= k + 1;
			end
			
			if (state == S_NEXT) begin
				if (x == WIDTH - 1) begin
					x <= 0;
					if (y == HEIGHT - 1)
						y <= 0;
					else 
						y <= y + 1;
				end
				else
					x <= x + 1;
			end
		end
	end

endmodule

// ------------------------------------------------------------------------

module filter_label_overlay (clock, resetn, done, filter_select, weights_changed, label_active, label_plot, label_x, label_y, label_colour);
	input clock, resetn, done, weights_changed;
	input [2:0] filter_select;
	output reg label_active, label_plot;
	output reg [8:0] label_x;
	output reg [7:0] label_y;
	output reg [23:0] label_colour;

	parameter BOX_X0 = 9'd2;
	parameter BOX_X1 = 9'd66;
	parameter BOX_Y0 = 8'd2;
	parameter BOX_Y1 = 8'd11;
	parameter TXT_X0 = 9'd4;
	parameter TXT_Y0 = 8'd4;

	parameter L_WAIT_IMG = 2'd0;
	parameter L_DRAW_TXT = 2'd2;
	parameter L_DONE = 2'd3;

	reg [1:0] state;
	reg [2:0] prev_filter;
	reg [8:0] cx;
	reg [7:0] cy;

	reg [79:0] label_str;
	always @(*) begin
		case (filter_select)
			3'b000: label_str = {"ORIG", "INAL", "  "};
			3'b001: label_str = {"GAUS", "S BL", "UR"};
			3'b010: label_str = {"SOBE", "L ED", "GE"};
			3'b011: label_str = {"SHAR", "PEN ", "  "};
			3'b100: label_str = {"EMBO", "SS  ", "  "};
			3'b101: label_str = {"MOTN", " BLU", "R "};
			3'b110: label_str = {"LAPL", "ACIA", "N "};
			3'b111: label_str = {"CUST", "OM  ", "  "};
			default: label_str = 80'h20202020202020202020;
		endcase
	end

	wire [8:0] dx = cx - TXT_X0;
	wire [7:0] dy = cy - TXT_Y0;
	wire in_txt_bounds = (cx >= TXT_X0) && (cx < TXT_X0 + 9'd60) &&
	                     (cy >= TXT_Y0) && (cy < TXT_Y0 + 8'd7);

	wire [3:0] char_idx = dx / 9'd6;
	wire [2:0] glyph_x = dx % 9'd6;
	wire [2:0] glyph_y = dy[2:0];

	reg [7:0] cur_char;
	always @(*) begin
		case (char_idx)
			4'd0: cur_char = label_str[79:72];
			4'd1: cur_char = label_str[71:64];
			4'd2: cur_char = label_str[63:56];
			4'd3: cur_char = label_str[55:48];
			4'd4: cur_char = label_str[47:40];
			4'd5: cur_char = label_str[39:32];
			4'd6: cur_char = label_str[31:24];
			4'd7: cur_char = label_str[23:16];
			4'd8: cur_char = label_str[15:8];
			4'd9: cur_char = label_str[7:0];
			default: cur_char = 8'h20;
		endcase
	end

	reg [4:0] font_row_bits;
	always @(*) begin
		font_row_bits = 5'b00000;
		case (cur_char)
			"A": case (glyph_y) 3'd0: font_row_bits=5'b01110; 3'd1: font_row_bits=5'b10001; 3'd2: font_row_bits=5'b10001; 3'd3: font_row_bits=5'b11111; 3'd4: font_row_bits=5'b10001; 3'd5: font_row_bits=5'b10001; 3'd6: font_row_bits=5'b10001; endcase
			"B": case (glyph_y) 3'd0: font_row_bits=5'b11110; 3'd1: font_row_bits=5'b10001; 3'd2: font_row_bits=5'b10001; 3'd3: font_row_bits=5'b11110; 3'd4: font_row_bits=5'b10001; 3'd5: font_row_bits=5'b10001; 3'd6: font_row_bits=5'b11110; endcase
			"C": case (glyph_y) 3'd0: font_row_bits=5'b01110; 3'd1: font_row_bits=5'b10001; 3'd2: font_row_bits=5'b10000; 3'd3: font_row_bits=5'b10000; 3'd4: font_row_bits=5'b10000; 3'd5: font_row_bits=5'b10001; 3'd6: font_row_bits=5'b01110; endcase
			"D": case (glyph_y) 3'd0: font_row_bits=5'b11100; 3'd1: font_row_bits=5'b10010; 3'd2: font_row_bits=5'b10001; 3'd3: font_row_bits=5'b10001; 3'd4: font_row_bits=5'b10001; 3'd5: font_row_bits=5'b10010; 3'd6: font_row_bits=5'b11100; endcase
			"E": case (glyph_y) 3'd0: font_row_bits=5'b11111; 3'd1: font_row_bits=5'b10000; 3'd2: font_row_bits=5'b10000; 3'd3: font_row_bits=5'b11110; 3'd4: font_row_bits=5'b10000; 3'd5: font_row_bits=5'b10000; 3'd6: font_row_bits=5'b11111; endcase
			"G": case (glyph_y) 3'd0: font_row_bits=5'b01110; 3'd1: font_row_bits=5'b10001; 3'd2: font_row_bits=5'b10000; 3'd3: font_row_bits=5'b10111; 3'd4: font_row_bits=5'b10001; 3'd5: font_row_bits=5'b10001; 3'd6: font_row_bits=5'b01111; endcase
			"H": case (glyph_y) 3'd0: font_row_bits=5'b10001; 3'd1: font_row_bits=5'b10001; 3'd2: font_row_bits=5'b10001; 3'd3: font_row_bits=5'b11111; 3'd4: font_row_bits=5'b10001; 3'd5: font_row_bits=5'b10001; 3'd6: font_row_bits=5'b10001; endcase
			"I": case (glyph_y) 3'd0: font_row_bits=5'b01110; 3'd1: font_row_bits=5'b00100; 3'd2: font_row_bits=5'b00100; 3'd3: font_row_bits=5'b00100; 3'd4: font_row_bits=5'b00100; 3'd5: font_row_bits=5'b00100; 3'd6: font_row_bits=5'b01110; endcase
			"L": case (glyph_y) 3'd0: font_row_bits=5'b10000; 3'd1: font_row_bits=5'b10000; 3'd2: font_row_bits=5'b10000; 3'd3: font_row_bits=5'b10000; 3'd4: font_row_bits=5'b10000; 3'd5: font_row_bits=5'b10000; 3'd6: font_row_bits=5'b11111; endcase
			"M": case (glyph_y) 3'd0: font_row_bits=5'b10001; 3'd1: font_row_bits=5'b11011; 3'd2: font_row_bits=5'b10101; 3'd3: font_row_bits=5'b10101; 3'd4: font_row_bits=5'b10001; 3'd5: font_row_bits=5'b10001; 3'd6: font_row_bits=5'b10001; endcase
			"N": case (glyph_y) 3'd0: font_row_bits=5'b10001; 3'd1: font_row_bits=5'b11001; 3'd2: font_row_bits=5'b10101; 3'd3: font_row_bits=5'b10011; 3'd4: font_row_bits=5'b10001; 3'd5: font_row_bits=5'b10001; 3'd6: font_row_bits=5'b10001; endcase
			"O": case (glyph_y) 3'd0: font_row_bits=5'b01110; 3'd1: font_row_bits=5'b10001; 3'd2: font_row_bits=5'b10001; 3'd3: font_row_bits=5'b10001; 3'd4: font_row_bits=5'b10001; 3'd5: font_row_bits=5'b10001; 3'd6: font_row_bits=5'b01110; endcase
			"P": case (glyph_y) 3'd0: font_row_bits=5'b11110; 3'd1: font_row_bits=5'b10001; 3'd2: font_row_bits=5'b10001; 3'd3: font_row_bits=5'b11110; 3'd4: font_row_bits=5'b10000; 3'd5: font_row_bits=5'b10000; 3'd6: font_row_bits=5'b10000; endcase
			"R": case (glyph_y) 3'd0: font_row_bits=5'b11110; 3'd1: font_row_bits=5'b10001; 3'd2: font_row_bits=5'b10001; 3'd3: font_row_bits=5'b11110; 3'd4: font_row_bits=5'b10100; 3'd5: font_row_bits=5'b10010; 3'd6: font_row_bits=5'b10001; endcase
			"S": case (glyph_y) 3'd0: font_row_bits=5'b01111; 3'd1: font_row_bits=5'b10000; 3'd2: font_row_bits=5'b10000; 3'd3: font_row_bits=5'b01110; 3'd4: font_row_bits=5'b00001; 3'd5: font_row_bits=5'b00001; 3'd6: font_row_bits=5'b11110; endcase
			"T": case (glyph_y) 3'd0: font_row_bits=5'b11111; 3'd1: font_row_bits=5'b00100; 3'd2: font_row_bits=5'b00100; 3'd3: font_row_bits=5'b00100; 3'd4: font_row_bits=5'b00100; 3'd5: font_row_bits=5'b00100; 3'd6: font_row_bits=5'b00100; endcase
			"U": case (glyph_y) 3'd0: font_row_bits=5'b10001; 3'd1: font_row_bits=5'b10001; 3'd2: font_row_bits=5'b10001; 3'd3: font_row_bits=5'b10001; 3'd4: font_row_bits=5'b10001; 3'd5: font_row_bits=5'b10001; 3'd6: font_row_bits=5'b01110; endcase
			default: font_row_bits = 5'b00000;
		endcase
	end

	wire text_pixel_on = in_txt_bounds && (glyph_x < 3'd5) && font_row_bits[4'd4 - glyph_x];

	always @(posedge clock) begin
		if (!resetn || (filter_select != prev_filter || weights_changed)) begin
			state <= L_WAIT_IMG;
			prev_filter <= filter_select;
			label_active <= 0;
			label_plot <= 0;
			cx <= BOX_X0;
			cy <= BOX_Y0;
			label_colour <= 24'h000000;
		end
		else begin
			label_plot <= 0;

			case (state)
				L_WAIT_IMG: begin
					label_active <= 0;
					if (done) begin
						label_active <= 1;
						cx <= BOX_X0;
						cy <= BOX_Y0;
						state <= L_DRAW_TXT;
					end
				end

				L_DRAW_TXT: begin
					label_active <= 1;
					label_x <= cx;
					label_y <= cy;
					label_colour <= text_pixel_on ? 24'hFFFFFF : 24'h000000;
					label_plot <= 1;

					if (cx == BOX_X1) begin
						cx <= BOX_X0;
						if (cy == BOX_Y1) begin
							cy <= BOX_Y0;
							state <= L_DONE;
						end
						else begin
							cy <= cy + 8'd1;
						end
					end
					else begin
						cx <= cx + 9'd1;
					end
				end

				L_DONE: begin
					label_active <= 0;
					label_plot <= 0;
				end
			endcase
		end
	end
endmodule

// ------------------------------------------------------------------------

module ps2_keyboard_decoder (clock, resetn, PS2_CLK, PS2_DAT, key_valid, key_value);

	input clock, resetn, PS2_CLK, PS2_DAT;
	output reg key_valid;
	output reg [3:0] key_value;
	
	reg [2:0] clck_sync;
	
	reg [3:0] bit_count;
	reg [10:0] shift_reg;
	reg byte_done;
	
	parameter KEY_MINUS = 4'd10;
	parameter KEY_ENTER = 4'd11;
	
	always@(posedge clock) begin
		if (!resetn)
			clck_sync <= 3'b111;
		else
			clck_sync <= {clck_sync[1:0], PS2_CLK};
	end
	
	wire clck_fall = (clck_sync[2:1] == 2'b10);
	
	always@(posedge clock) begin
		if (!resetn) begin
			bit_count <= 0;
			shift_reg <= 0;
			byte_done <= 0;
		end
		else begin
			byte_done <= 0;
			if (clck_fall) begin
				shift_reg <= {PS2_DAT, shift_reg[10:1]};
				if (bit_count == 4'd10) begin
					bit_count <= 0;
					byte_done <= 1;
				end
				else begin
					bit_count <= bit_count + 1;
				end
			end
		end
	end
	
	wire [7:0] scan_code = shift_reg[8:1];
	
	reg is_break;
	
	always@(posedge clock) begin
		if (!resetn) begin
			is_break <= 0;
			key_valid <= 0;
			key_value <= 0;
		end
		else begin
			key_valid <= 0;
			if (byte_done) begin
				if (scan_code == 8'd240) begin
					is_break <= 1;
				end
				else begin
					if (!is_break) begin
						case (scan_code)
							8'd69: begin // input key = 0
								key_value <= 0;
								key_valid <= 1;
							end
							8'd22: begin // input key = 1
								key_value <= 4'd1;
								key_valid <= 1;
							end
							8'd30: begin // input key = 2
								key_value <= 4'd2;
								key_valid <= 1;
							end
							8'd38: begin // input key = 3
								key_value <= 4'd3;
								key_valid <= 1;
							end
							8'd37: begin // input key = 4
								key_value <= 4'd4;
								key_valid <= 1;
							end
							8'd46: begin // input key = 5
								key_value <= 4'd5;
								key_valid <= 1;
							end
							8'd54: begin // input key = 6
								key_value <= 4'd6;
								key_valid <= 1;
							end
							8'd61: begin // input key = 7
								key_value <= 4'd7;
								key_valid <= 1;
							end
							8'd62: begin // input key = 8
								key_value <= 4'd8;
								key_valid <= 1;
							end
							8'd70: begin // input key = 9
								key_value <= 4'd9;
								key_valid <= 1;
							end
							8'd78: begin // input key = -
								key_value <= KEY_MINUS;
								key_valid <= 1;
							end
							8'd90: begin // input key = ENTER
								key_value <= KEY_ENTER;
								key_valid <= 1;
							end
							default : ;
						endcase
					end
					is_break <= 0;
				end
				
			end
		end
	end
	
	
endmodule

// ------------------------------------------------------------------------
