`timescale 1ns/1ps

// Holds the 256-bit chaining value {H0, ..., H7}.
// Changes once per block (update is only driven at the end)
module hash_state (
    input  wire         clk,
    input  wire         rst,        // active-high synchronous reset: H <= H_INIT
    input  wire         init,       // H <= H_INIT (start of a new message)
    input  wire         update,     // H <= H + work (end of a block)
    input  wire [255:0] work,       // working variables: {a, b, c, d, e, f, g, h} after round 63
    output wire [255:0] h           // digest
);

// Hardcoded initial hash value
// Kept as localparam instead of wire because it shouldn't change
localparam [255:0] H_INIT = {
    32'h6a09e667, 32'hbb67ae85, 32'h3c6ef372, 32'ha54ff53a,
    32'h510e527f, 32'h9b05688c, 32'h1f83d9ab, 32'h5be0cd19
};

// Message digest
reg [255:0] H;
integer i;

always @(posedge clk) begin
    if (rst || init)
        H <= H_INIT;
    else if (update)
        // Unrolls 8 adders
        for (i = 0; i < 8; i = i + 1)
            // Big-endian packing and word numbering matches the loop index
            H[255 - 32*i -: 32] <= H[255 - 32*i -: 32] + work[255 - 32*i -: 32];
end

assign h = H;

endmodule