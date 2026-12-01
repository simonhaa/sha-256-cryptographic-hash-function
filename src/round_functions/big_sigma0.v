`timescale 1ns/1ps

module big_sigma0 (
    input [31:0] in,
    output [31:0] out
);

    wire [31:0] r_out2, r_out13, r_out22;

    rotr #(.N(2)) r2 (.in(in), .out(r_out2));
    rotr #(.N(13)) r13 (.in(in), .out(r_out13));
    rotr #(.N(22)) r22 (.in(in), .out(r_out22));

    assign out = r_out2 ^ r_out13 ^ r_out22;

endmodule