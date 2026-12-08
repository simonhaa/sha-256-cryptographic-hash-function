`timescale 1ns/1ps

// Tests
//   1. Idle after reset: no bytes received
//   2. Fixed patterns + 16 random bytes, one at a time
//   3. Back-to-back bytes with no idle time between frames
//   4. Short glitch on the line is rejected (no byte)
//   5. Framing error (stop bit = 0) drops the byte, then a good byte still works
//   6. Sender 2% fast and 2% slow: bytes still received
// Throughout: valid must never be high two cycles in a row.

module uart_rx_tb;

parameter CLK_PERIOD = 10;                              // 10 ns = 100 MHz
parameter CLKS_PER_BIT = 868;                           // 100 MHz / 115200 Baud
localparam real BIT_NS = CLK_PERIOD * CLKS_PER_BIT;

reg         clk         = 1'b0;
reg         rst         = 1'b1;
reg         rx_line     = 1'b1;                         // idle high
wire [7:0]  rx_data;
wire        rx_valid;

// Clock generation
always #(CLK_PERIOD / 2) clk = ~clk;

//uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) dut (
  //  .clk(clk), .rst(rst), .rx_line(rx_line), .rx_data(rx_data), .rx_valid(rx_valid));
uart_rx #(
    .CLK_FREQ(100_000_000),
    .BAUD_RATE(115200)
) dut (
    .clk(clk),
    .reset(rst),
    .rx(rx_line),
    .rx_data(rx_data),
    .rx_valid(rx_valid),
    .rx_busy(),
    .framing_error()
);

// Scoreboard: log every byte the DUT outputs
integer     errors      = 0;
integer     got_count   = 0;        // how many bytes uart_rx has outputted (same as mon_count)
reg [7:0]   got_log [0:255];
reg         valid_d     = 1'b0;

always @(posedge clk) begin
    valid_d <= rx_valid;
    if (rx_valid) begin
        got_log[got_count]  <= rx_data;
        got_count           <= got_count + 1;
    end
    if (valid_d && rx_valid) begin
        $display("ERROR %0t: valid high for more than one cycle", $time);
        errors = errors + 1;
    end
end 

// ---------------- Helper tasks ----------------

// Drive one 8N1 frame on rx_line. bit_ns lets a test speed the sender up or down.clk
task send;
    input [7:0] b;
    input real bit_ns;
    integer i;
    begin
        // Start bit
        rx_line = 1'b0;
        #(bit_ns);

        // Data bits, LSB first
        for (i = 0; i < 8; i = i + 1) begin
            rx_line = b[i];
            #(bit_ns);
        end
        
        // Stop bit
        rx_line = 1'b1;
        #(bit_ns);
    end
endtask

// Send one byte and check if that same byte came out
task check_byte;
    input [7:0] b;
    input real bit_ns;
    integer start_count;
    begin
        start_count = got_count;
        send(b, bit_ns);
        repeat (2) @(posedge clk);
        if (got_count != start_count + 1) begin
            $display("ERROR %0t: sent 0x%02h, expected 1 byte out, got %0d", $time, b, got_count - start_count);
            errors = errors + 1;
        end else if (got_log[start_count] !== b) begin
            $display("ERROR %0t: sent 0x%02h, received 0x%02h", $time, b, got_log[start_count]);
            errors = errors + 1;
        end
    end
endtask

// Check no new bytes arrived since 'start_count'
task expect_nothing;
    input integer start_count;
    begin
        if (got_count != start_count) begin
            $display("ERROR %0t: expected no byte, got %0d (last 0x%02h)", $time, 
            got_count - start_count, got_log[got_count-1]);
            errors = errors + 1;
        end
    end
endtask

// ---------------- Test Sequence ----------------
integer i, start_count, seed;
reg [7:0] b2b [0:3];

initial begin
    
    // 1. Reset, then idle line: nothing should be received
    repeat (10) @(posedge clk);
    rst = 1'b0;
    #(BIT_NS * 3);
    expect_nothing(0);
    $display("test 1 done: idle after resetting");

    // 2. Fixed patterns, then random bytes
    check_byte(8'h00, BIT_NS);
    check_byte(8'hFF, BIT_NS);
    check_byte(8'h55, BIT_NS);
    check_byte(8'hAA, BIT_NS);
    check_byte(8'h01, BIT_NS);
    check_byte(8'h80, BIT_NS);
    check_byte(8'h61, BIT_NS);
    for (i = 0; i < 16; i = i + 1)
        check_byte($random(seed), BIT_NS);
    $display("test 2 done: fixed patterns and random bytes");

    // 3. Back-to-back: next start bit right after the stop bit
    b2b[0] = 8'h12; b2b[1] = 8'h34; b2b[2] = 8'hAB; b2b[3] = 8'hCD;
    start_count = got_count;
    for (i = 0; i < 4; i = i + 1) send(b2b[i], BIT_NS);
    repeat (2) @(posedge clk);
    if (got_count != start_count + 4) begin
        $display("ERROR: back-to-back expected 4 bytes, got %0d", got_count - start_count);
        errors = errors + 1;
    end else
        for (i = 0; i < 4; i = i + 1)
            if (got_log[start_count+i] !== b2b[i]) begin
                $display("ERROR: back-to-back byte %0d: sent 0x%02h got 0x%02h",
                         i, b2b[i], got_log[start_count+i]);
                errors = errors + 1;
            end
    $display("test 3 done: back-to-back bytes");

    // 4. Glitch: line low for a quarter bit, then high again
    #(BIT_NS);
    start_count = got_count;
    rx_line = 1'b0;
    repeat (CLKS_PER_BIT/4) @(posedge clk);
    rx_line = 1'b1;
    #(BIT_NS * 3);
    expect_nothing(start_count);
    $display("test 4 done: glitch rejected");

    // 5. Framing error: stop bit low (for 0.6 bit, so the mid-stop sample
    //    sees 0 but the receiver doesn't mistake it for a new start bit)
    start_count = got_count;
    rx_line = 1'b0; #(BIT_NS);
    for (i = 0; i < 8; i = i + 1) begin rx_line = (8'h5A >> i) & 1'b1; #(BIT_NS); end
    rx_line = 1'b0; #(BIT_NS * 0.6);
    rx_line = 1'b1; #(BIT_NS * 2);
    expect_nothing(start_count);
    check_byte(8'hC3, BIT_NS);   // receiver must recover
    $display("test 5 done: framing error dropped, recovered");

    // 6. Baud mismatch: sender 2% slow, then 2% fast
    check_byte(8'h3C, BIT_NS * 1.02);
    check_byte(8'hE7, BIT_NS * 1.02);
    check_byte(8'h3C, BIT_NS * 0.98);
    check_byte(8'hE7, BIT_NS * 0.98);
    $display("test 6 done: +/-2%% baud mismatch");

    // Summary
    if (errors == 0)    $display("\n*** uart_rx PASS (%0d bytes received) ***", got_count);
    else                $display("\n*** uart_rx FAIL: %0d error(s) ***", errors);

    $finish;
end

endmodule
