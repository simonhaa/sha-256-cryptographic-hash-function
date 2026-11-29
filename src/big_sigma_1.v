module big_sigma_1 (
    input clk,
    input [31:0] in,
    output [31:0] out
);

    reg [31:0] r_out6, r_out11, r_out25;

    rotr #(.N(6)) r6 (.in(in), .out(r_out6));
    rotr #(.N(11)) r11 (.in(in), .out(r_out11));
    rotr #(.N(25)) r25 (.in(in), .out(r_out25));

    assign out = r_out6 ^ r_out11 ^ r_out25;

endmodule