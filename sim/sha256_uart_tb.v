`timescale 1ns/1ps
module sha256_uart_tb;
    localparam CPB = 8;
    reg clk = 0, rst = 1, rx_line = 1;
    wire tx_line;
    always #5 clk = ~clk;
    sha256_uart #(.CLKS_PER_BIT(CPB)) dut (
        .clk(clk), .rst(rst), .rx_line(rx_line), .tx_line(tx_line)
    );

    // Host-side 8N1 decoder runs continuously. The FPGA can start its
    // reply before the host has finished transmitting its last stop bit.
    reg [7:0] replies [0:511];
    integer received = 0, consumed = 0, bit_pos;
    reg [7:0] captured;
    always begin
        @(negedge tx_line);
        repeat (CPB/2) @(negedge clk);
        if (tx_line !== 0) begin $display("FAIL UART start bit"); $finish; end
        for (bit_pos=0; bit_pos<8; bit_pos=bit_pos+1) begin
            repeat (CPB) @(negedge clk);
            captured[bit_pos] = tx_line;
        end
        repeat (CPB) @(negedge clk);
        if (tx_line !== 1) begin $display("FAIL UART stop bit"); $finish; end
        replies[received] = captured;
        received = received + 1;
    end

    task send_byte;
        input [7:0] value;
        integer i;
        begin
            rx_line = 0;
            repeat (CPB) @(negedge clk);
            for (i=0; i<8; i=i+1) begin
                rx_line = value[i];
                repeat (CPB) @(negedge clk);
            end
            rx_line = 1;
            repeat (CPB) @(negedge clk);
        end
    endtask

    task expect_byte;
        input [7:0] expected;
        begin
            while (received == consumed) @(negedge clk);
            if (replies[consumed] !== expected) begin
                $display("FAIL UART byte %0d: got %h expected %h",
                         consumed, replies[consumed], expected);
                $finish;
            end
            consumed = consumed + 1;
        end
    endtask

    task header;
        input [7:0] opcode;
        input [15:0] key_len, msg_len;
        begin
            send_byte(opcode);
            send_byte(key_len[15:8]); send_byte(key_len[7:0]);
            send_byte(msg_len[15:8]); send_byte(msg_len[7:0]);
        end
    endtask

    task expect_digest;
        input [255:0] expected;
        integer i;
        begin
            expect_byte(8'h00);
            for (i=0; i<32; i=i+1) expect_byte(expected[255-8*i -: 8]);
        end
    endtask

    localparam [54*8-1:0] RFC_MESSAGE =
        "Test Using Larger Than Block-Size Key - Hash Key First";
    integer i;
    initial begin
        repeat (4) @(negedge clk);
        rst = 0;
        header(8'hff, 0, 0); expect_byte(8'h15);
        header(1, 1, 0); expect_byte(8'h15);
        header(3, 1, 1); expect_byte(8'h15);

        // Raw binary request. 257 tests the high length byte, full chunks,
        // a final short chunk, and repeated SHA block boundaries.
        header(1, 0, 257);
        for (i=0; i<257; i=i+1) begin
            if (i%16 == 0) expect_byte(8'h06);
            send_byte(37*i+11);
        end
        expect_digest(256'h08570fb3dfab53bcb3e8f4ca60b7331d9c603460a45d978226e18dd019468d07);

        // RFC 4231, test case 6. The key itself requires SHA-256.
        header(2, 131, 54);
        for (i=0; i<131; i=i+1) begin
            if (i%16 == 0) expect_byte(8'h06);
            send_byte(8'haa);
        end
        for (i=0; i<54; i=i+1) begin
            if (i%16 == 0) expect_byte(8'h06);
            send_byte(RFC_MESSAGE[(54-i)*8-1 -: 8]);
        end
        expect_digest(256'h60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54);

        // Abort after the first complete Merkle leaf and one byte of the
        // next UART credit. A new frame must start with a clean tree.
        header(3, 0, 513);
        for (i=0; i<257; i=i+1) begin
            if (i%16 == 0) expect_byte(8'h06);
            send_byte(i);
        end
        rst = 1;
        repeat (4) @(negedge clk);
        rst = 0;
        header(3, 0, 513);
        for (i=0; i<513; i=i+1) begin
            if (i%16 == 0) expect_byte(8'h06);
            send_byte(37*i+11+(i>>8));
        end
        // Three leaves (256, 256, 1); the final leaf is promoted once.
        expect_digest(256'he1a22bfb8dc8683bf824d325141bc1b724f2f6cf70a3b60b95ab998576098e24);
        header(3, 0, 0);
        expect_digest(256'h6e340b9cffb37a989ca544e6bb780a2c78901d3fb33738768511a30617afa01d);

        header(2, 0, 0);
        expect_digest(256'hb613679a0814d9ec772f95d778c35fc5ff1697c493715653c6c712144292c5ad);
        $display("PASS sha256_uart_tb: 5 complete digest replies, 3 invalid headers, 1 reset abort");
        $finish;
    end
    initial begin #3000000; $display("FAIL UART timeout"); $finish; end
endmodule
