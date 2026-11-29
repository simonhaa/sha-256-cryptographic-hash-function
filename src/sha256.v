`timescale 1ns/1ps

module sha256 (
    input wire          clk,
    input wire          rst,                          
    input wire          start,
    input wire [7:0]    byte_in,
    input wire          byte_valid,
    input wire          last,
    output wire         ready,
    output wire         done,
    output wire [255:0] digest
);

endmodule