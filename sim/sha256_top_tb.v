`timescale 1ns/1ps
// sha_uart_top_tb.v — end-to-end testbench for sha_uart_top (uart_wrapper version)
//
// Treats the design as a black box, like the PC does: drives the rx pin with
// [4-byte length][message], decodes the 32-byte reply on the tx pin with an
// independent monitor, and compares it with known SHA-256 digests (hashlib).
//
// Faster runs while debugging (100 clocks per bit, skip the 100 ms timeout test):
//   iverilog ... -P sha_uart_top_tb.BAUD_RATE=1000000 -P sha_uart_top_tb.RUN_TIMEOUT_TEST=0 ...
// Waveforms (large file at full baud): add -DDUMP to the iverilog command.
//
// Test messages are "abcdefghijklmnopqrstuvwxyzabc..." cut to length N, so
// N = 3 is the standard "abc" test vector.
//
// Tests
//   1. Idle after reset: tx high, nothing sent
//   2. Lengths 0, 3, 55, 56, 63, 64, 119, 200 (every padding path in the core)
//   3. Two messages back to back without waiting for the first reply
//   4. PC stops mid-message: no reply, design recovers after the timeout
module sha256_top_tb;
    parameter CLK_FREQ         = 100_000_000;
    parameter BAUD_RATE        = 115200;
    parameter RUN_TIMEOUT_TEST = 1;

    localparam real    CLK_PERIOD   = 1.0e9 / CLK_FREQ;              // ns
    localparam integer CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;          // matches uart_rx/uart_tx
    localparam real    BIT_NS       = CLKS_PER_BIT * CLK_PERIOD;
    localparam integer TIMEOUT_CLKS = CLK_FREQ / 10;                 // DUT's 100 ms timeout
    localparam integer REPLY_WAIT   = 400 * CLKS_PER_BIT;            // 32 bytes = 320 bit times, + margin

    reg  clk   = 1'b0;
    reg  rst = 1'b1;
    reg  rx    = 1'b1;     // idle high
    wire tx;

    always #(CLK_PERIOD / 2) clk = ~clk;

    sha256_top #(.CLK_FREQ(CLK_FREQ), .BAUD_RATE(BAUD_RATE)) dut (
        .clk(clk), .rst(rst), .rx(rx), .tx(tx));

    integer errors = 0;

    // ---------------- Monitor: decode every byte on tx ----------------
    integer   mon_count = 0;
    reg [7:0] mon_log [0:1023];
    reg [7:0] mon_byte;
    integer   k;

    initial begin
        forever begin
            @(negedge tx);
            #(BIT_NS / 2);
            if (tx !== 1'b0) begin
                $display("ERROR %0t: tx start bit not low at its middle", $time);
                errors = errors + 1;
            end
            for (k = 0; k < 8; k = k + 1) begin
                #(BIT_NS);
                mon_byte[k] = tx;
            end
            #(BIT_NS);
            if (tx !== 1'b1) begin
                $display("ERROR %0t: tx stop bit not high", $time);
                errors = errors + 1;
            end
            mon_log[mon_count] = mon_byte;
            mon_count = mon_count + 1;
        end
    end

    // ---------------- Message content ----------------
    // Byte i of every test message: 'a' + (i mod 26)
    function [7:0] msg_byte;
        input integer i;
        msg_byte = 8'h61 + (i % 26);
    endfunction

    // ---------------- Helper tasks ----------------
    // One 8N1 frame on rx
    task send_byte;
        input [7:0] b;
        integer i;
        begin
            rx = 1'b0; #(BIT_NS);
            for (i = 0; i < 8; i = i + 1) begin
                rx = b[i]; #(BIT_NS);
            end
            rx = 1'b1; #(BIT_NS);
        end
    endtask

    // 4-byte big-endian length, then the message bytes
    task send_message;
        input integer len;
        integer i;
        reg [31:0] L;
        begin
            L = len;
            send_byte(L[31:24]);
            send_byte(L[23:16]);
            send_byte(L[15:8]);
            send_byte(L[7:0]);
            for (i = 0; i < len; i = i + 1)
                send_byte(msg_byte(i));
        end
    endtask

    // Wait until the monitor has seen `target` bytes in total (or give up)
    task wait_bytes;
        input integer target;
        integer waited;
        begin
            waited = 0;
            while (mon_count < target && waited < REPLY_WAIT) begin
                @(posedge clk);
                waited = waited + 1;
            end
        end
    endtask

    // Check the 32 bytes starting at mon_log[first] against the expected digest
    task check_reply;
        input integer       first;
        input [255:0]       expected;
        input integer       len;
        integer   i;
        reg [255:0] got;
        begin
            wait_bytes(first + 32);
            if (mon_count < first + 32) begin
                $display("ERROR %0t: len %0d: reply timed out, got %0d of 32 bytes",
                         $time, len, mon_count - first);
                errors = errors + 1;
            end else begin
                got = 256'd0;
                for (i = 0; i < 32; i = i + 1)
                    got = {got[247:0], mon_log[first + i]};    // first byte = MSB
                if (got !== expected) begin
                    $display("ERROR len %0d:\n  expected %h\n  got      %h", len, expected, got);
                    errors = errors + 1;
                end else
                    $display("  len %3d  OK  %h", len, got);
            end
        end
    endtask

    // Send one message, check its digest, and check nothing extra follows
    task hash_and_check;
        input integer len;
        input [255:0] expected;
        integer first;
        begin
            first = mon_count;
            send_message(len);
            check_reply(first, expected, len);
            #(BIT_NS * 20);
            if (mon_count != first + 32) begin
                $display("ERROR len %0d: expected 32 reply bytes, got %0d", len, mon_count - first);
                errors = errors + 1;
            end
        end
    endtask

    // ---------------- Test sequence ----------------
    integer first;

    initial begin
`ifdef DUMP
        $dumpfile("sha_uart_top_tb.vcd");
        $dumpvars(0, sha_uart_top_tb);
`endif
        $display("CLKS_PER_BIT = %0d", CLKS_PER_BIT);

        // 1. Reset, then idle
        repeat (10) @(posedge clk);
        @(negedge clk) rst = 1'b0;
        #(BIT_NS * 3);
        if (tx !== 1'b1)    begin $display("ERROR: tx not idle high after reset"); errors = errors + 1; end
        if (mon_count != 0) begin $display("ERROR: bytes sent while idle");       errors = errors + 1; end
        $display("test 1 done: idle after reset");

        // 2. Known digests (computed with Python hashlib)
        $display("test 2: single messages");
        hash_and_check(  0, 256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855); // empty
        hash_and_check(  3, 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad); // "abc"
        hash_and_check( 55, 256'h595615dbe4f0f407ae397d08b4c2cb870cb9b0e11937416f950c5160acf9c005); // longest 1-block
        hash_and_check( 56, 256'h784f623b787495078e93ff28a25b581df0584055a7e71d8cd90c454716b92f51); // length spills (EXTRA)
        hash_and_check( 63, 256'h5ca3e1ef5207490eac01a795e5cc94d59582a5118bf9534665c8668d87aa647c); // EXTRA, fullest tail
        hash_and_check( 64, 256'h2fcd5a0d60e4c941381fcc4e00a4bf8be422c3ddfafb93c809e8d1e2bfffae8e); // exactly one full block
        hash_and_check(119, 256'hfaef67da856d6fd9c8d12f9ed0a4fefd3cf0ce085ab43e2907418d457e3c354b); // full block + 55
        hash_and_check(200, 256'h8013a82140d916576e2cf550b27449a368abec66cc154a7d9f599019d33aa3d2); // 3 full blocks + 8
        $display("test 2 done");

        // 3. Back to back: second message sent while the first reply is still going out
        first = mon_count;
        send_message(64);
        send_message(3);
        check_reply(first,      256'h2fcd5a0d60e4c941381fcc4e00a4bf8be422c3ddfafb93c809e8d1e2bfffae8e, 64);
        check_reply(first + 32, 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad, 3);
        $display("test 3 done: back-to-back messages");

        // 4. PC stops after 4 of 10 bytes: no reply, then a full message works
        if (RUN_TIMEOUT_TEST) begin
            first = mon_count;
            send_byte(8'h00); send_byte(8'h00); send_byte(8'h00); send_byte(8'd10);
            send_byte(msg_byte(0)); send_byte(msg_byte(1));
            send_byte(msg_byte(2)); send_byte(msg_byte(3));
            repeat (TIMEOUT_CLKS + 1000) @(posedge clk);       // longer than the DUT timeout
            if (mon_count != first) begin
                $display("ERROR: reply sent for an incomplete message");
                errors = errors + 1;
            end
            hash_and_check(3, 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad);
            $display("test 4 done: recovered after timeout");
        end else
            $display("test 4 skipped (RUN_TIMEOUT_TEST = 0)");

        // Summary
        if (errors == 0) $display("\n*** sha_uart_top_tb PASS ***");
        else             $display("\n*** sha_uart_top_tb FAIL: %0d error(s) ***", errors);
        $finish;
    end

    // Watchdog: well beyond the longest expected run
    initial begin
        #(BIT_NS * 20000 + 3.0 * TIMEOUT_CLKS * CLK_PERIOD);
        $display("ERROR: watchdog timeout (mon_count = %0d)", mon_count);
        $finish;
    end
endmodule