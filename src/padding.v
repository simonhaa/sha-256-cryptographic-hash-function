`timescale 1ns/1ps

module padding (
    input wire [439:0]  message,
    input wire [5:0]    message_length,
    output reg [511:0]  padded_block
);

    integer i;

    always @(*) begin
        padded_block = 512'b0;

        if (message_length <= 6'd55) begin

            // Copy the original message
            for (i = 0; i < 55; i = i + 1) begin
                if (i < message_length)
                    padded_block[511-i*8 -: 8] =
                        message[439-i*8 -: 8];
            end

            // Append a single 1 bit
            padded_block[511-message_length*8] = 1'b1;

            // Append original message length in bits
            padded_block[63:0] = message_length * 64'd8;

        end
    end

endmodule