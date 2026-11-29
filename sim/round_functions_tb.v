`timescale 1ns/1ps

module round_functions_tb;

reg [31:0] in, x, y, z;
wire [31:0] rotr_out, ch_out, maj_out, sigma0_out, sigma1_out, big_sigma0_out, big_sigma1_out;

// One rotr per amount, 1..31 (slot 0 unused), to catch slice mistakes
wire [32*32-1:0] rot_bus;       // 1024 bits: 32 words each holding 32 bits
genvar gi;
generate
    for (gi = 1; gi < 32; gi = gi + 1) begin : g_rotr
        rotr #(.N(gi)) u_rotr (.in(in), .out(rot_bus[gi*32 +: 32]));    // writes the rotation to its own non-overlapping 32-bit slice
    end
endgenerate

ch              u_ch (.x(x), .y(y), .z(z), .out(ch_out));
maj             u_maj (.x(x), .y(y), .z(z), .out(maj_out));
sigma0          u_sigma0 (.in(in), .out(sigma0_out));
sigma1          u_sigma1 (.in(in), .out(sigma1_out));
big_sigma0      u_big_sigma0 (.in(in), .out(big_sigma0_out));
big_sigma1      u_big_sigma1 (.in(in), .out(big_sigma1_out));

// Helper functions
function [31:0] rotr_f(input [31:0] v, input integer n);
rotr_f = (v >> n) | (v << (32 - n));
endfunction

function [31:0] ch_f(input [31:0] a, b, c);
ch_f = (a & b) ^ (~a & c);
endfunction

function [31:0] maj_f(input [31:0] a, b, c);
maj_f = (a & b) ^ (a & c) ^ (b & c);
endfunction

function [31:0] sigma0_f(input [31:0] v);
sigma0_f = rotr_f(v, 7) ^ rotr_f(v, 18) ^ (v >> 3);
endfunction

function [31:0] sigma1_f(input [31:0] v);
sigma1_f = rotr_f(v, 17) ^ rotr_f(v, 19) ^ (v >> 10);
endfunction

function [31:0] bsigma0_f(input [31:0] v);
bsigma0_f = rotr_f(v, 2) ^ rotr_f(v, 13) ^ rotr_f(v, 22);
endfunction

function [31:0] bsigma1_f(input [31:0] v);
bsigma1_f = rotr_f(v, 6) ^ rotr_f(v, 11) ^ rotr_f(v, 25);
endfunction

// Checking
integer errors, tests, k, i;

task check(input [8*12-1:0] name, input [31:0] got, input [31:0] exp);
begin
    tests = tests + 1;
    if (got !== exp) begin
        errors = errors + 1;
        $display("FAIL %0s: in=%h y=%h z=%h got=%h exp=%h",
                 name, in, y, z, got, exp);
    end
end
endtask

// Drives inputs, waits, checks output
task apply(input [31:0] a, b, c);
        begin
            in = a; x = a; y = b; z = c;
            #1;
            check("ch",         ch_out,         ch_f(x, y, z));
            check("maj",        maj_out,        maj_f(x, y, z));
            check("sigma_0",    sigma0_out,     sigma0_f(in));
            check("sigma_1",    sigma1_out,     sigma1_f(in));
            check("big_sigma0", big_sigma0_out, bsigma0_f(in));
            check("big_sigma1", big_sigma1_out, bsigma1_f(in));
            for (k = 1; k < 32; k = k + 1)
                check("rotr", rot_bus[k*32 +: 32], rotr_f(in, k));
        end
endtask

initial begin
    errors = 0;
    tests = 0;

    // Edge cases
    apply(32'h00000000, 32'h00000000, 32'h00000000);
    apply(32'hFFFFFFFF, 32'hFFFFFFFF, 32'hFFFFFFFF);
    apply(32'h80000000, 32'h00000000, 32'hFFFFFFFF);

    // Hand-computed values, independent of the reference functions above
    apply(32'h00000001, 32'h00000000, 32'h00000000);
    check("S0 hand",  sigma0_out,     32'h02004000);
    check("S1 hand",  sigma1_out,     32'h0000A000);
    check("BS0 hand", big_sigma0_out, 32'h40080400);
    check("BS1 hand", big_sigma1_out, 32'h04200080);
    check("rotr2",    rot_bus[2*32 +: 32], 32'h40000000);

    apply(32'hFFFFFFFF, 32'hAAAAAAAA, 32'h55555555);
    check("Ch hand",  ch_out,  32'hAAAAAAAA);
    check("Maj hand", maj_out, 32'hFFFFFFFF);

     // Walking single bit (shows exactly where each bit lands)
    for (i = 0; i < 32; i = i + 1)
    apply(32'h1 << i, 32'h1 << ((i + 7) % 32), 32'h1 << ((i + 13) % 32));

    // Random
    for (i = 0; i < 1000; i = i + 1)
        apply($random, $random, $random);

    if (errors == 0) $display("PASS: all %0d checks passed", tests);
    else             $display("FAIL: %0d of %0d checks failed", errors, tests);

    $finish;
end

endmodule