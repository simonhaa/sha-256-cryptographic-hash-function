`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/11/30 00:54:36
// Design Name: 
// Module Name: tx_tb
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module tx_tb;
    // Inputs
    reg clk;
    reg reset;
    reg tx_start;
    reg [7:0] tx_data;

    // Outputs
    wire tx;
    wire tx_busy;
    wire tx_done;

    // Simulation parameters
    parameter CLK_FREQ = 100_000_000;
    parameter BAUD_RATE = 115200;

    localparam CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    localparam BIT_PERIOD = CLKS_PER_BIT * 10;

    integer i;
    integer errors;

    // Instantiate the Design Under Test (DUT)
    uart_tx #(
        .CLK_FREQ(CLK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) dut (
        .clk(clk),
        .reset(reset),
        .tx_start(tx_start),
        .tx_data(tx_data),
        .tx(tx),
        .tx_busy(tx_busy),
        .tx_done(tx_done)
    );

    // Generate 100 MHz clock
    initial clk = 0;
    always #5 clk = ~clk;

    initial begin

        // Initialize inputs
        reset = 1;
        tx_start = 0;
        tx_data = 8'b00000000;
        errors = 0;

        // =====================================
        // Test 1: Reset
        // =====================================

        #20;

        if (tx === 1'b1 &&
            tx_busy === 1'b0 &&
            tx_done === 1'b0)
            $display("Test 1: Reset PASS");
        else begin
            $display("Test 1: Reset FAIL");
            errors = errors + 1;
        end

        // Release reset and start transmission
        @(negedge clk);
        reset = 0;
        tx_data = 8'h61; // ASCII 'a'
        tx_start = 1;

        @(posedge clk);
        #1;

        // =====================================
        // Test 2: Start bit
        // =====================================

        if (tx === 1'b0 &&
            tx_busy === 1'b1 &&
            tx_done === 1'b0)
            $display("Test 2: Start bit PASS");
        else begin
            $display("Test 2: Start bit FAIL");
            errors = errors + 1;
        end

        @(negedge clk);
        tx_start = 0;

        // =====================================
        // Test 3: Check all 8 data bits
        // Expected: 1 0 0 0 0 1 1 0
        // =====================================

        #(BIT_PERIOD);

        for (i = 0; i < 8; i = i + 1) begin

            if (tx === tx_data[i])
                $display("Test 3: Data bit %0d PASS", i);
            else begin
                $display("Test 3: Data bit %0d FAIL", i);
                errors = errors + 1;
            end

            // UART must remain busy during transmission
            if (tx_busy !== 1'b1 ||
                tx_done !== 1'b0) begin
                $display("Test 3: Status signal FAIL");
                errors = errors + 1;
            end

            #(BIT_PERIOD);

        end

        // =====================================
        // Test 4: Stop bit
        // =====================================

        if (tx === 1'b1 &&
            tx_busy === 1'b1 &&
            tx_done === 1'b0)
            $display("Test 4: Stop bit PASS");
        else begin
            $display("Test 4: Stop bit FAIL");
            errors = errors + 1;
        end

        // Wait until stop bit is completed
        #(BIT_PERIOD);

        // =====================================
        // Test 5: Transmission complete
        // =====================================

        if (tx === 1'b1 &&
            tx_busy === 1'b0 &&
            tx_done === 1'b1)
            $display("Test 5: Transmission complete PASS");
        else begin
            $display("Test 5: Transmission complete FAIL");
            errors = errors + 1;
        end

        // =====================================
        // Test 6: Done signal lasts one clock
        // =====================================

        #10;

        if (tx_done === 1'b0)
            $display("Test 6: Done pulse PASS");
        else begin
            $display("Test 6: Done pulse FAIL");
            errors = errors + 1;
        end

        // =====================================
        // Test 7: Send another byte
        // ASCII 'b' = 0x62
        // =====================================

        @(negedge clk);
        tx_data = 8'h62;
        tx_start = 1;

        @(posedge clk);
        #1;

        if (tx === 1'b0 && tx_busy === 1'b1)
            $display("Test 7: Second transmission started PASS");
        else begin
            $display("Test 7: Second transmission started FAIL");
            errors = errors + 1;
        end

        @(negedge clk);
        tx_start = 0;

        #(BIT_PERIOD);

        for (i = 0; i < 8; i = i + 1) begin

            if (tx === tx_data[i])
                $display("Test 7: Data bit %0d PASS", i);
            else begin
                $display("Test 7: Data bit %0d FAIL", i);
                errors = errors + 1;
            end

            #(BIT_PERIOD);

        end

        if (tx !== 1'b1 || tx_busy !== 1'b1) begin
            $display("Test 7: Stop bit FAIL");
            errors = errors + 1;
        end

        #(BIT_PERIOD);

        if (tx_done === 1'b1 && tx_busy === 1'b0)
            $display("Test 7: Second transmission complete PASS");
        else begin
            $display("Test 7: Second transmission complete FAIL");
            errors = errors + 1;
        end

        // =====================================
        // Test 8: Change input during transmission
        // =====================================

        @(negedge clk);
        tx_data = 8'hA5;
        tx_start = 1;

        @(posedge clk);
        #1;

        @(negedge clk);
        tx_start = 0;

        // Change external input after DUT captured it
        tx_data = 8'h00;

        #(BIT_PERIOD);

        // Original data: 10100101
        // LSB-first: 1 0 1 0 0 1 0 1

        for (i = 0; i < 8; i = i + 1) begin

            if (tx === ((8'hA5 >> i) & 8'h01))
                $display("Test 8: Data bit %0d PASS", i);
            else begin
                $display("Test 8: Data bit %0d FAIL", i);
                errors = errors + 1;
            end

            #(BIT_PERIOD);

        end

        #(BIT_PERIOD);

        if (tx_done === 1'b1 &&
            tx_busy === 1'b0 &&
            tx === 1'b1)
            $display("Test 8: Data register protection PASS");
        else begin
            $display("Test 8: Data register protection FAIL");
            errors = errors + 1;
        end

        // =====================================
        // Final test results
        // =====================================

        #20;

        $display("--------------------------------");

        if (errors == 0)
            $display("ALL UART TX TESTS PASSED");
        else
            $display("UART TX TEST FAILED: %0d errors", errors);

        $display("--------------------------------");

        $finish;

    end
    
endmodule
