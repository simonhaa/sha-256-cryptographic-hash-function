`timescale 1ns/1ps

module ch (
    input [31:0] x, y, z,
    output [31:0] out
);

assign out = (x & y) ^ (~x & z);

endmodule