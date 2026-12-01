`timescale 1ns/1ps

module sigma1 (
    input [31:0] in,
    output [31:0] out
);

    wire [31:0] r_out17, r_out19, shiftr10;

    assign shiftr10 = in >> 10;

    rotr #(.N(17)) r17 (.in(in), .out(r_out17));
    rotr #(.N(19)) r19 (.in(in), .out(r_out19));

    assign out = r_out17 ^ r_out19 ^ shiftr10;

endmodule