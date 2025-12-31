`timescale 1ns / 1ns

`include "../RTL/ballgame.v"

module DevelopmentBoard(
    input wire clk, // 50MHz
    input wire reset, B2, B3, B4, B5,
	 // reset is "a"
	 // B2 is "s"
	 // B3 is "d"
	 // B4 is "f"
	 // B5 is "g"
    output wire h_sync, v_sync,
    output wire [15:0] rgb,
	output wire led1,
	output wire led2,
	output wire led3,
	output wire led4,
	output wire led5
);

	// Keep simulation top consistent with Quartus top: `ballgame`
	// Button mapping (from Sim/simulator.cpp):
	// - reset: 'a'
	// - B2:    's' (unused by spec)
	// - B3:    'd' (start / launch / restart)
	// - B4:    'f' (move left)
	// - B5:    'g' (move right)
	ballgame u_top(
		.clk(clk),
		.reset(reset),
		.B2(B2),
		.B3(B3),
		.B4(B4),
		.B5(B5),
		.h_sync(h_sync),
		.v_sync(v_sync),
		.rgb(rgb),
		.led1(led1),
		.led2(led2),
		.led3(led3),
		.led4(led4),
		.led5(led5)
	);

endmodule
