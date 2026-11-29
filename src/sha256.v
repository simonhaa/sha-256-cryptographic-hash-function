module sha256 (
    input clk,
    input rst,                          // Active-high synchronous reset
    input [63:0] msg,                   // Message length: 0 <= l < 2^64
    output reg [255:0] digest           // Message digest: 256 bits
);

    reg [31:0] H [0:7];
    reg [31:0] a, b, c, d, e, f, g, h;

endmodule