`timescale 1ns/1ps

module big_sigma1 (
    input [31:0] in,
    output [31:0] out
);

    wire [31:0] r_out6, r_out11, r_out25;

    rotr #(.N(6)) r6 (.in(in), .out(r_out6));
    rotr #(.N(11)) r11 (.in(in), .out(r_out11));
    rotr #(.N(25)) r25 (.in(in), .out(r_out25));

    assign out = r_out6 ^ r_out11 ^ r_out25;

endmodule