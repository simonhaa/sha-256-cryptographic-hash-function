`timescale 1ns/1ps

module rotr #(parameter N = 2) (      // N = 2 is a default value
    input [31:0] in,
    output [31:0] out
);

    assign out = {in[N-1:0], in[31:N]};
    
endmodule