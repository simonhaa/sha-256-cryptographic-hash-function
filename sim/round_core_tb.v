`timescale 1ns/1ps

module round_core_tb;

localparam NTRACES = 3;     // must match MESSAGES in gen_trace.py

reg             clk = 0; 
reg             load = 0, en = 0;
reg [255:0]     h_in;
reg [31:0]      w, k;
wire [255:0]    out; 

round_core dut (
    .clk(clk),
    .load(load),
    .en(en),
    .h_in(h_in),
    .w(w),
    .k(k),
    .out(out)
);

always #5 clk = ~clk;           // 10 ns period = 100 MHz

// Each entry is 320 bits wide, 64 entries for one round
reg [319:0]     trace [0:63];   // {W, K, a, b, c, d, e, f, g, h}
reg [8*32-1:0]  fname;
integer m, i, errors, total_errors;

initial begin
    total_errors = 0;
    h_in = {32'h6a09e667, 32'hbb67ae85, 32'h3c6ef372, 32'ha54ff53a,
            32'h510e527f, 32'h9b05688c, 32'h1f83d9ab, 32'h5be0cd19};

    for (m = 0; m < NTRACES; m = m + 1) begin
        errors = 0;
        $sformat(fname, "sim/trace_%0d.hex", m);
        $readmemh(fname, trace);        // puts first hex digit at most significant end

        // Load initial hash value
        load = 1; en = 0;
        @(posedge clk); #1;     // waits for the next rising edge of the clk and waits 1 more ns
        load = 0;
        if (out !== h_in) begin
            errors = errors + 1;
            $display("FAIL trace %0d: load, out=%h", m, out);
        end

        // 64 rounds, checking after every clock edge
        for (i = 0; i < 64; i = i + 1) begin
            // Selects top 32 bits of the 320-bit trace entry and assigns to whole 32-bit w
            w = trace[i][319:288];
            k = trace[i][287:256];
            en = 1;
            @(posedge clk); #1;
            if (out !== trace[i][255:0]) begin
                errors = errors + 1;
                if (errors <= 3)
                    $display("FAIL trace %0d round %0d:\n   got %h\n    exp %h",
                    m, i, out, trace[i][255:0]);
            end
        end
        en = 0;

        if (errors == 0) $display("PASS trace %0d", m);
        total_errors = total_errors + errors;
    end

    if (total_errors == 0) $display("PASS: all %0d traces match", NTRACES);
    else                   $display("FAIL: %0d total mismatches", total_errors);
    $finish;
end

endmodule