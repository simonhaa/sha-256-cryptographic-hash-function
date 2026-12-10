`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/12/02 22:35:38
// Design Name: 
// Module Name: loopback_tb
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


module loopback_tb;
     //inputs
    reg clk;
    reg reset;
    reg rx;

    //outputs
    wire tx;
    wire overflow;

    parameter CLK_FREQ = 100_000_000;
    parameter BAUD_RATE = 115200;

    localparam CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;

    //signals for the receiver on the PC side
    wire [7:0] received_data;
    wire received_valid;
    wire received_busy;
    wire framing_error;

    integer i;
    integer errors;
    integer received_count;
    integer receive_errors;

    //test data
    reg [7:0] test_data;

    //used to store expected results
    reg [7:0] expected [0:3];

    //instantiate DUT
    uart_loopback #(
        .CLK_FREQ(CLK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) dut (
        .clk(clk),
        .reset(reset),
        .rx(rx),
        .tx(tx),
        .overflow(overflow)
    );

    //simulate the receiver on the PC side
    uart_rx #(
        .CLK_FREQ(CLK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) pc_receiver (
        .clk(clk),
        .reset(reset),
        .rx(tx),
        .rx_data(received_data),
        .rx_valid(received_valid),
        .rx_busy(received_busy),
        .framing_error(framing_error)
    );

    //generate 100 MHz clock
    initial clk = 0;
    always #5 clk = ~clk;

    //monitor the data received from TX
    always @(posedge clk) begin
        #1;

        if (reset) begin
            received_count = 0;
            receive_errors = 0;
        end
        else begin

            if (received_valid) begin

                //check if more than 4 bytes are received
                if (received_count >= 4) begin
                    $display("Unexpected extra byte FAIL");
                    receive_errors = receive_errors + 1;
                end

                //compare received data with expected data
                else if (received_data === expected[received_count]) begin
                    $display("Expected %h, Received %h PASS",
                        expected[received_count], received_data);
                end

                else begin
                    $display("Expected %h, Received %h FAIL",
                        expected[received_count], received_data);
                    receive_errors = receive_errors + 1;
                end

                received_count = received_count + 1;

            end

            //check framing errors
            if (framing_error) begin
                $display("Framing error FAIL");
                receive_errors = receive_errors + 1;
            end
        end
    end

    initial begin

        //initialize the inputs
        reset = 1;
        rx = 1;
        errors = 0;
        test_data = 0;

        //initialize the expected results
        expected[0] = 8'h61; //character 'a'
        expected[1] = 8'h62; //character 'b'
        expected[2] = 8'h00; //all 0
        expected[3] = 8'hFF; //all 1

        //test 1:reset
        #20;

        if (tx === 1'b1 &&
            overflow === 1'b0)
            $display("Test 1: Reset PASS");
        else begin
            $display("Test 1: Reset FAIL");
            errors = errors + 1;
        end

        @(negedge clk);
        reset = 0;

        repeat (CLKS_PER_BIT) @(negedge clk);

        //test 2:send character 'a'
        //for example take ASCII 'a' = 0x61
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

        //test 3:send character 'b'
        //another one take ASCII 'b' = 0x62
        test_data = 8'h62;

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

        //test 4:send all 0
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

        //test 5:send all 1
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

        //wait for all returned bytes
        repeat (30 * CLKS_PER_BIT) @(negedge clk);

        //test 6:check the number of received bytes
        if (received_count == 4)
            $display("Test 6: Received all bytes PASS");
        else begin
            $display("Test 6: Expected 4 bytes, Received %0d FAIL",
                received_count);
            errors = errors + 1;
        end
        //test 7:check buffer overflow
        if (overflow === 1'b0)
            $display("Test 7: No buffer overflow PASS");
        else begin
            $display("Test 7: Buffer overflow FAIL");
            errors = errors + 1;
        end

        //final test results
        #20;

        $display("--");

        if (errors == 0 && receive_errors == 0)
            $display("ALL UART LOOPBACK TESTS PASSED");
        else
            $display("UART LOOPBACK TEST FAILED: %0d errors",
                errors + receive_errors);

        $display("--");

        $finish;

    end
endmodule
