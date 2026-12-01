`timescale 1ns / 1ps

module padding_tb;

    reg [439:0] message;
    reg [5:0] message_length;
    wire [511:0] padded_block;

    padding uut (
        .message(message),
        .message_length(message_length),
        .padded_block(padded_block)
    );

    initial begin

        // Test 1: abc
        message = {24'h616263, 416'b0};
        message_length = 6'd3;
        #10;

        if (padded_block === {32'h61626380, 416'b0, 64'd24})
            $display("Test 1 (abc): PASS");
        else
            $display("Test 1 (abc): FAIL");

        // Test 2: Empty message
        message = 440'b0;
        message_length = 6'd0;
        #10;

        if (padded_block === {8'h80, 440'b0, 64'd0})
            $display("Test 2 (Empty): PASS");
        else
            $display("Test 2 (Empty): FAIL");

        // Test 3: a
        message = {8'h61, 432'b0};
        message_length = 6'd1;
        #10;

        if (padded_block === {16'h6180, 432'b0, 64'd8})
            $display("Test 3 (a): PASS");
        else
            $display("Test 3 (a): FAIL");

        // Test 4: hello
        message = {40'h68656c6c6f, 400'b0};
        message_length = 6'd5;
        #10;

        if (padded_block === {48'h68656c6c6f80, 400'b0, 64'd40})
            $display("Test 4 (hello): PASS");
        else
            $display("Test 4 (hello): FAIL");

        // Test 5: Maximum length (55 bytes)
        message = {55{8'h61}};
        message_length = 6'd55;
        #10;

        if (padded_block === {{55{8'h61}}, 8'h80, 64'd440})
            $display("Test 5 (Maximum length): PASS");
        else
            $display("Test 5 (Maximum length): FAIL");

        // Test 6: Unsupported length
        message = 440'b0;
        message_length = 6'd56;
        #10;

        if (padded_block === 512'b0)
            $display("Test 6 (Invalid length): PASS");
        else
            $display("Test 6 (Invalid length): FAIL");

        $finish;

    end

endmodule