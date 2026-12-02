`timescale 1ns/1ps

module round_core (
    input wire          clk,
    input wire          load,   // load working variables from h_in
    input wire          en,     // advance one round
    input wire [255:0]  h_in,   // {H0, H1, ..., H7}, H0 is the top bit (big-endian) (initialized from hash state)
    input wire [31:0]   w,      // W_t for this round (calculated from the message schedule)
    input wire [31:0]   k,      // k_t for this round (hardcoded constants)
    output [255:0]      out     // {a, b, c, d, e, f, g, h}
);

    reg [31:0] a, b, c, d, e, f, g, h;

    // Combinational functions for t1 and t2
    wire [31:0] S1, S0, ch_o, maj_o;
    big_sigma0  u_bs0   (.in(a), .out(S0));
    big_sigma1  u_bs1   (.in(e), .out(S1));
    ch          u_ch    (.x(e), .y(f), .z(g), .out(ch_o));
    maj         u_maj   (.x(a), .y(b), .z(c), .out(maj_o));
    
    // t1 = h + Σ1(e) + Ch(e,f,g) + K_t + W_t   (mod 2^32 by width)
    // t2 = Σ0(a) + Maj(a,b,c)
    wire [31:0] t1 = h + S1 + ch_o + k + w;
    wire [31:0] t2 = S0 + maj_o;

    always @(posedge clk) begin
        if (load)                               // copies in the hash state
            {a, b, c, d, e, f, g, h} <= h_in;
        else if (en) begin                      // driven externally 64 times by the FSM
            h <= g;
            g <= f;
            f <= e;
            e <= d + t1;
            d <= c;
            c <= b;
            b <= a;
            a <= t1 + t2;
        end
    end

    assign out = {a, b, c, d, e, f, g, h};      // output hash state

endmodule