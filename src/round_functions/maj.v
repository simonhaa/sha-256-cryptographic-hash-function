`timescale 1ns/1ps

module maj (
    input [31:0] x, y, z,
    output [31:0] out
);

assign out = (x & y) ^ (x & z) ^ (y & z);

endmodule