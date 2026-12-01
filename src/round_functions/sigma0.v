`timescale 1ns/1ps

module sigma0 (
    input [31:0] in,
    output [31:0] out
);

    wire [31:0] r_out7, r_out18, shiftr3;

    assign shiftr3 = in >> 3;

    rotr #(.N(7)) r7 (.in(in), .out(r_out7));
    rotr #(.N(18)) r18 (.in(in), .out(r_out18));

    assign out = r_out7 ^ r_out18 ^ shiftr3;

endmodule