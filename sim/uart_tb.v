`timescale 1ns/1ps

// A behavioural receiver ("monitor") decodes the tx line independently of the
// DUT, so the test checks what actually appears on the wire.
//
// Tests
//   1. After reset: tx idle high, tx_busy low, nothing sent
//   2. Fixed patterns + 16 random bytes; each frame decoded correctly and
//      tx_busy high for exactly 10 bit times
//   3. Back-to-back bytes (next tx_start as soon as tx_busy drops)
//   4. tx_start pulsed and tx_data changed while tx_busy: ignored, frame not corrupted

module uart_tb;

    parameter CLK_PERIOD = 10;                              // 10 ns = 100 MHz
    parameter CLKS_PER_BIT = 868;                           // 100 MHz / 115200 Baud
    localparam real BIT_NS = CLK_PERIOD * CLKS_PER_BIT;
    localparam integer FRAME_CLKS = 10 * CLKS_PER_BIT;      // tx_start + 8 data + stop

    reg        clk          = 1'b0;
    reg        rst          = 1'b1;
    reg        tx_start     = 1'b0;
    reg  [7:0] tx_data      = 8'h00;
    wire       tx_line;
    wire       tx_busy;

    always #(CLK_PERIOD/2) clk = ~clk;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) dut (
        .clk(clk), .rst(rst), .tx_start(tx_start), .tx_data(tx_data), .tx_line(tx_line), .tx_busy(tx_busy));

    integer errors = 0;

    // ---------------- Monitor: an independent receiver on tx_line ----------------
    integer   mon_count = 0;        // how many frames the monitor has decoded so far
    reg [7:0] mon_log [0:255];      // an array of 256 bytes
    reg [7:0] mon_byte;             // collects bits while one frame is being decoded
    integer   k;

    initial begin
        forever begin
            // Step 1: wait for a start bit
            // @(...) means "pause this process until this event happens"
            @(negedge tx_line);             // tx_start bit begins (first falling edge, 1 to 0, is the tx_start of the tx_start bit)
            // Time delay: BIT_NS = 868 clocks * 10 ns = 8,680 ns
            // 8,680 ns / 2 = 4,340 ns, half a bit time
            #(BIT_NS / 2);                  // middle of tx_start bit 

            // Step 2: move to middle of the start bit
            // Confirms start bit is low halfway through
            if (tx_line !== 1'b0) begin
                $display("ERROR: %0t: tx_start bit is not low at its middle", $time);
                errors = errors + 1;
            end

            // Step 3: sample the 8 data bits
            // Checks that each data bit is equal to the data bit sent through tx_line
            // Writes the first bit into mon_byte[0] --> puts LSB first
            for (k = 0; k < 8; k = k + 1) begin
                #(BIT_NS);
                // blocking assignment because we want the value immediately
                mon_byte[k] = tx_line;                       // LSB first
            end

            // Step 4: check the stop bit
            #(BIT_NS);                                  // middle of stop bit: must be 1
            if (tx_line !== 1'b1) begin
                $display("ERROR %0t: stop bit not high", $time);
                errors = errors + 1;
            end

            // Step 5: save the byte
            mon_log[mon_count] = mon_byte;      // decoded byte goes into the next free entry of the log
            mon_count = mon_count + 1;
        end
    end

    // ---------------- Measure how long tx_busy stays high ----------------
    integer busy_cnt      = 0;
    integer last_busy_len = 0;
    reg     busy_d        = 1'b0;

    // tx_busy should be high for 10 cycles
    always @(posedge clk) begin
        busy_d <= tx_busy;
        if (tx_busy)
            busy_cnt <= busy_cnt + 1;
        else if (busy_d) begin                          // tx_busy just fell
            last_busy_len <= busy_cnt;
            busy_cnt      <= 0;
        end
    end

    // ---------------- Helper tasks ----------------
    // Wait until the TX is idle, then pulse tx_start for one clock with tx_data = b.
    // Inputs change on the falling clock edge so there are no races with the DUT.
    task send;
        input [7:0] b;
        begin
            @(negedge clk);
            while (tx_busy) @(negedge clk);
            tx_data   = b;
            tx_start = 1'b1;
            @(negedge clk);
            tx_start = 1'b0;
        end
    endtask

    // Wait for the current frame to finish (tx_busy low, a few spare clocks).
    task wait_idle;
        begin
            @(negedge clk);
            while (tx_busy) @(negedge clk);
            repeat (3) @(negedge clk);
        end
    endtask

    // Send one byte, then check the decoded byte and the tx_busy length.
    task check_byte;
        input [7:0] b;
        integer before;
        begin
            before = mon_count;         // remembers how many frames we had
            send(b);                    // tells uart_tx to send byte b
            wait_idle;                  // wait for the frame to finish
            if (mon_count != before + 1) begin
                $display("ERROR %0t: sent 0x%02h, monitor saw %0d frame(s)",
                         $time, b, mon_count - before);
                errors = errors + 1;
            end else if (mon_log[before] !== b) begin
                $display("ERROR %0t: sent 0x%02h, line carried 0x%02h",
                         $time, b, mon_log[before]);
                errors = errors + 1;
            end
            if (last_busy_len < FRAME_CLKS - 1 || last_busy_len > FRAME_CLKS + 1) begin
                $display("ERROR %0t: tx_busy high for %0d clocks, expected ~%0d",
                         $time, last_busy_len, FRAME_CLKS);
                errors = errors + 1;
            end
        end
    endtask

    // Test sequence
    integer i, before, seed;
    // before: snapshot of the count before a test step
        // remembers how many frames had been seen before a step
    // seed: state for the random number generator
    // $random(seed) returns a pseudo-random 32-bit integer and updates seed next time
    reg [7:0] b2b [0:3];

    initial begin
        
        // 1. Reset and idle
        repeat (10) @(posedge clk);
        @(negedge clk); rst = 1'b0;
        #(BIT_NS * 2);

        if (tx_line !== 1'b1) begin $display("ERROR: tx not idle high after reset");     errors = errors + 1; end
        if (tx_busy !== 1'b0) begin $display("ERROR: busy not low after reset");       errors = errors + 1; end
        if (mon_count != 0) begin $display("ERROR: frame seen high while idle");    errors = errors + 1; end
        $display("test 1 done: idle after reset");

        // 2. Fixed patterns, then random bytes
        check_byte(8'h00);
        check_byte(8'hFF);
        check_byte(8'h55);
        check_byte(8'hAA);
        check_byte(8'h01);
        check_byte(8'h80);
        check_byte(8'h61);
        for (i = 0; i < 16; i = i + 1)
            check_byte($random(seed));
        $display("test 2 done: patterns and random bytes (busy = %0d clocks)", last_busy_len);

        // 3. Back-to-back bytes: each send() starts as soon as busy drops
            
        $finish;
    end

endmodule