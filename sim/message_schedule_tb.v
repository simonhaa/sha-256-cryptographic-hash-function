`timescale 1ns/1ps

module message_schedule_tb;

    localparam NTRACES = 3;     // must match MESSAGES in gen_trace.py

    reg          clk = 0;
    reg          load = 0, shift = 0;
    reg  [511:0] block;
    wire [31:0]  w_t;

    message_schedule dut (
        .clk(clk),
        .load(load),
        .shift(shift),
        .block(block),
        .w_t(w_t)
    );

    always #5 clk = ~clk;

    reg [319:0]      trace [0:63]; // {W, K, a, b, c, d, e, f, g, h}
    reg [8*32-1:0]   fname;
    integer m, i, errors, total_errors;

    initial begin
        total_errors = 0;

        for (m = 0; m < NTRACES; m = m + 1) begin
            errors = 0;

            $sformat(fname, "sim/trace_%0d.hex", m);
            $readmemh(fname, trace);

            // Build the 512-bit block from the first 16 W values
            // W_0 goes in the top 32 bits (big-endian word order)
            for (i = 0; i < 16; i = i + 1)
                block[511 - 32*i -: 32] = trace[i][319:288];

            // Load the block into the window
            load = 1; shift = 0;
            @(posedge clk); #1;
            load = 0;

            // For each round: check w_t, then shift to the next one
            for (i = 0; i < 64; i = i + 1) begin
                if (w_t !== trace[i][319:288]) begin
                    errors = errors + 1;
                    if (errors <= 3)
                        $display("FAIL, trace %0d W_%0d: got %h exp %h",
                                 m, i, w_t, trace[i][319:288]);
                end
                shift = 1;
                @(posedge clk); #1;
            end
            shift = 0;

            if (errors == 0) $display("PASS trace %0d", m);
            total_errors = total_errors + errors;
        end

        if (total_errors == 0)  $display("PASS, all %0d traces match", NTRACES);
        else                    $display("FAIL, %0d total mismatches", total_errors);
        $finish;
    end
endmodule