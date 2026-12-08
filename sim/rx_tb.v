`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/11/30 21:56:25
// Design Name: 
// Module Name: rx_tb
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


module rx_tb;
    //inputs
    reg clk;
    reg reset;
    reg rx;
    //outputs
    wire [7:0] rx_data;
    wire rx_valid;
    wire rx_busy;
    wire framing_error;

    parameter CLK_FREQ = 100_000_000;
    parameter BAUD_RATE = 115200;
    localparam CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;

    integer i;
    integer errors;

    //test data
    reg [7:0] test_data;

    //used to store received results
    reg [7:0] last_data;
    integer valid_count;
    integer framing_count;

    //instantiate DUT
    uart_rx #(
        .CLK_FREQ(CLK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) dut (
        .clk(clk),
        .reset(reset),
        .rx(rx),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_busy(rx_busy),
        .framing_error(framing_error)
    );

    //generate 100 MHz clock
    initial clk = 0;
    always #5 clk = ~clk;

    //monitor received data and framing errors
    always @(posedge clk) begin
        #1;

        if (reset) begin
            last_data = 0;
            valid_count = 0;
            framing_count = 0;
        end
        else begin
            if (rx_valid) begin
                last_data = rx_data;
                valid_count = valid_count + 1;
            end
            if (framing_error) begin
                framing_count = framing_count + 1;
            end
        end
    end

    initial begin

        //initialize the inputs
        reset = 1;
        rx = 1;
        errors = 0;
        test_data = 0;

        // test 1:reset
        #20;
        if (rx_data === 8'h00 &&
            rx_valid === 1'b0 &&
            rx_busy === 1'b0 &&
            framing_error === 1'b0)
            $display("Test 1: Reset PASS");
        else begin
            $display("Test 1: Reset FAIL");
            errors = errors + 1;
        end
        @(negedge clk);
        reset = 0;
        repeat (CLKS_PER_BIT) @(negedge clk);

        //test 2: false start bit
        // Short low pulse
        rx = 0;
        @(negedge clk);
        rx = 1;

        repeat (2 * CLKS_PER_BIT) @(negedge clk);
        #1;
        if (valid_count == 0 &&
            framing_count == 0 &&
            rx_busy === 1'b0)
            $display("Test 2: False start bit PASS");
        else begin
            $display("Test 2: False start bit FAIL");
            errors = errors + 1;
        end
        // test 3: receive character 'a'
        // for example take ASCII 'a' = 0x61
        @(negedge clk);

        test_data = 8'h61;
        //start bit
        rx = 0;
        repeat (CLKS_PER_BIT) @(negedge clk);

        //send 8 data bits, LSB first
        for (i = 0; i < 8; i = i + 1) begin
            rx = test_data[i];
            repeat (CLKS_PER_BIT) @(negedge clk);
        end

        //stop bit
        rx = 1;
        repeat (CLKS_PER_BIT) @(negedge clk);

        #1;

        //check received result
        if (last_data === 8'h61 &&
            valid_count == 1 &&
            framing_count == 0 &&
            rx_busy === 1'b0)
            $display("Test 3: Receive 'a' PASS");
        else begin
            $display("Test 3: Receive 'a' FAIL");
            errors = errors + 1;
        end
        $display("Received data: %h", last_data);

        //test 4:character 'b'
        // another one take ASCII 'b' = 0x62

        @(negedge clk);

        test_data = 8'h62;
        //start bit
        rx = 0;
        repeat (CLKS_PER_BIT) @(negedge clk);
        // send 8 data bits
        for (i = 0; i < 8; i = i + 1) begin
            rx = test_data[i];
            repeat (CLKS_PER_BIT) @(negedge clk);
        end

        // stop bit
        rx = 1;
        repeat (CLKS_PER_BIT) @(negedge clk);
        #1;

        if (last_data === 8'h62 &&
            valid_count == 2 &&
            framing_count == 0)
            $display("Test 4: Receive 'b' PASS");
        else begin
            $display("Test 4: Receive 'b' FAIL");
            errors = errors + 1;
        end

        $display("Received data: %h", last_data);

        //test 5:receive all 0
        @(negedge clk);

        test_data = 8'h00;

        //start bit
        rx = 0;
        repeat (CLKS_PER_BIT) @(negedge clk);

        //send 8 zero bits
        for (i = 0; i < 8; i = i + 1) begin
            rx = test_data[i];
            repeat (CLKS_PER_BIT) @(negedge clk);
        end

        //stop bit
        rx = 1;
        repeat (CLKS_PER_BIT) @(negedge clk);

        #1;
        if (last_data === 8'h00 &&
            valid_count == 3 &&
            framing_count == 0)
            $display("Test 5: Receive all 0 PASS");
        else begin
            $display("Test 5: Receive all 0 FAIL");
            errors = errors + 1;
        end

        //test 6:receive all 1
        @(negedge clk);
        test_data = 8'hFF;

        //start bit
        rx = 0;
        repeat (CLKS_PER_BIT) @(negedge clk);

        //send 8 one bits
        for (i = 0; i < 8; i = i + 1) begin
            rx = test_data[i];
            repeat (CLKS_PER_BIT) @(negedge clk);
        end

        //stop bit
        rx = 1;
        repeat (CLKS_PER_BIT) @(negedge clk);
        #1;

        if (last_data === 8'hFF &&
            valid_count == 4 &&
            framing_count == 0)
            $display("Test 6: Receive all 1 PASS");
        else begin
            $display("Test 6: Receive all 1 FAIL");
            errors = errors + 1;
        end

        //test 7: invalid stop bit
        @(negedge clk);
        test_data = 8'hA5;

        //start bit
        rx = 0;
        repeat (CLKS_PER_BIT) @(negedge clk);

        //send 8 data bits
        for (i = 0; i < 8; i = i + 1) begin
            rx = test_data[i];
            repeat (CLKS_PER_BIT) @(negedge clk);
        end

        //invalid stop bit
        rx = 0;
        repeat (CLKS_PER_BIT) @(negedge clk);

        #1;
        if (framing_count == 1 &&
            valid_count == 4 &&
            rx_data === 8'hFF)
            $display("Test 7: Framing error PASS");
        else begin
            $display("Test 7: Framing error FAIL");
            errors = errors + 1;
        end

        // return RX to idle
        @(negedge clk);
        rx = 1;

        repeat (2 * CLKS_PER_BIT) @(negedge clk);

        // test 8:recovery after framing error
        test_data = 8'h63; // ASCII 'c'

        //start bit
        rx = 0;
        repeat (CLKS_PER_BIT) @(negedge clk);

        //send 8 data bits
        for (i = 0; i < 8; i = i + 1) begin
            rx = test_data[i];
            repeat (CLKS_PER_BIT) @(negedge clk);
        end

        //stop bit
        rx = 1;
        repeat (CLKS_PER_BIT) @(negedge clk);

        #1;
        if (last_data === 8'h63 &&
            valid_count == 5 &&
            framing_count == 1 &&
            rx_busy === 1'b0)
            $display("Test 8: Error recovery PASS");
        else begin
            $display("Test 8: Error recovery FAIL");
            errors = errors + 1;
        end

        $display("Received data: %h", last_data);

        //final test results
        #20;

        $display("--");

        if (errors == 0)
            $display("ALL UART RX TESTS PASSED");
        else
            $display("UART RX TEST FAILED: %0d errors", errors);

        $display("--");
        $finish;

    end
endmodule
