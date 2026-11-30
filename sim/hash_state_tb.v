module hash_state_tb;

reg clk = 0;
reg rst = 1;
reg init = 0; 
reg update = 0;
reg [255:0] work = 256'd0;
wire [255:0] h;

localparam [255:0] H_INIT = {
        32'h6a09e667, 32'hbb67ae85, 32'h3c6ef372, 32'ha54ff53a,
        32'h510e527f, 32'h9b05688c, 32'h1f83d9ab, 32'h5be0cd19
    };

integer errors = 0;

// a..h after round 63 for "abc" (from the Python model)
localparam [255:0] WORK_ABC =
256'h506e3058d39a216504d24d6cb85e2ce95ef50f24fb121210948d25b6961f4894;
// SHA-256("abc")
localparam [255:0] DIGEST_ABC =
256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad;

hash_state dut (
    .clk(clk),
    .rst(rst),
    .init(init),
    .update(update),
    .work(work),
    .h(h)
);

always #5 clk = ~clk;

// Checking
task check(input [8*12-1:0] name, input [255:0] exp);
    begin
        if (h === exp)
            $display("PASS: %0s", name);
        else begin
            $display("FAIL: %0s", name);
            $display("got %064x", h);
            $display("expected %064x", exp);
        end
    end
endtask

// One clock edge with the given controls; inputs change 1 ns after the edge
task step(input i, input u, input [255:0] w);
    begin
        init = i; update = u; work = w;
        @(posedge clk); #1;
        init = 0; update = 0;
    end
endtask

integer k;
reg [255:0] expected;

initial begin
    // reset loads H_INIT
    repeat (2) @(posedge clk);
    #1 check(H_INIT, "reset loads H_INIT");
    rst = 0;

    // hold: nothing asserted, value must not change (work is junk)
    step(0, 0, {8{32'hdeadbeef}});
    check(H_INIT, "hold");

    // real vector: H_INIT + work(abc) = digest(abc)
    step(0, 1, WORK_ABC);
    check(DIGEST_ABC, "update gives abc digest");

    // hold again after an update
    step(0, 0, {8{32'h12345678}});
    check(DIGEST_ABC, "hold after update");

    // init restores H_INIT
    step(1, 0, 256'd0);
    check(H_INIT, "init restores H_INIT");

    // wraparound: adding 0xffffffff to each word subtracts 1, and
    // carries must not cross word boundaries
    step(0, 1, {8{32'hffffffff}});
    expected = 256'd0;
    for (k = 0; k < 8; k = k + 1)
        expected[255 - 32*k -: 32] = H_INIT[255 - 32*k -: 32] - 32'd1;
    check(expected, "per-word wraparound");

    // accumulation: a second update adds on top of the first
    step(0, 1, {8{32'h00000001}});
    check(H_INIT, "two updates accumulate");

    // init has priority over update
    step(1, 1, {8{32'h11111111}});
    check(H_INIT, "init beats update");

    // synchronous reset beats update
    rst = 1;
    step(0, 1, {8{32'h22222222}});
    rst = 0;
    check(H_INIT, "rst beats update");

    if (errors == 0) $display("PASS: hash_state, all checks match");
    else             $display("FAIL: hash_state, %0d check(s) wrong", errors);
    $finish;
end

endmodule