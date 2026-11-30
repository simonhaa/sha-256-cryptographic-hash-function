`timescale 1ns/1ps

module message_schedule (
    input wire          clk,
    input wire          load,   // load the 16 message words from block
    input wire          shift,  // advance one round (same signal as round_core's en)
    input wire [511:0]  block,  // {M0, M1, ..., M15}, M0 is the top 32 bits
    output wire [31:0]  w_t     // W_t for this round
);

    // 16 words: win[0] = w_t, win[1] = w_(t+1), ..., win[15] = w_(t+15)
    // Each computed word depends only on words up to 16 positions back
    reg [31:0] win [0:15];                  // win[j] = w_(t+j)

    integer i;

    // Lowercase sigma functions keep win[1] and win[14] constant because
    // only the elements in the window are changing (shifting)
    wire [31:0] s0, s1;                     // outputs of the lowercase sigma functions
    sigma0 u_s0 (.in(win[1]),  .out(s0));   // s0 = sigma0(w_(t+1)), the "t-15" term for the new word
    sigma1 u_s1 (.in(win[14]), .out(s1));   // s1 = sigma1(w_(t+14)), the "t-2" term for the new word

    wire [31:0] w_new = s1 + win[9] + s0 + win[0]; // W_(t+16) = s1 + W_(t+9) + s0 + W_t; 32-bit width gives mod 2^32

    always @(posedge clk) begin
        if (load) begin
            // Each win[i] is loaded with its matching 32-bit slice of the input block
            // Copies the 512-bit block into 16 registers, 32 at a time
            for (i = 0; i < 16; i = i + 1)
                win[i] <= block[511 - 32*i -: 32];
        end else if (shift) begin
            // Each word moves down one slot; the old win[0] falls off
            for (i = 0; i < 15; i = i + 1)
                win[i] <= win[i + 1];
            win[15] <= w_new;
        end
    end

    assign w_t = win[0];

endmodule