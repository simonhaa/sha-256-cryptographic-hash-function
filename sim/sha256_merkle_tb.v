`timescale 1ns/1ps

module sha256_merkle_tb;
    reg clk = 0, rst = 1, start = 0;
    reg [7:0] byte_in = 0;
    reg byte_valid = 0, last = 0;
    wire ready, done, hash_start, hash_valid, hash_last, hash_ready, hash_done;
    wire [7:0] hash_byte;
    wire [255:0] hash_digest;

    always #5 clk = ~clk;
    sha256_merkle tree (
        .clk(clk), .rst(rst), .start(start), .byte_in(byte_in),
        .byte_valid(byte_valid), .last(last), .ready(ready), .done(done),
        .hash_start(hash_start), .hash_byte(hash_byte), .hash_valid(hash_valid),
        .hash_last(hash_last), .hash_ready(hash_ready), .hash_done(hash_done),
        .hash_digest(hash_digest)
    );
    sha256_engine hash (
        .clk(clk), .rst(rst), .start(hash_start), .hmac_mode(1'b0),
        .byte_in(hash_byte), .byte_valid(hash_valid), .last(hash_last),
        .key_ready(), .msg_ready(hash_ready), .busy(), .done(hash_done),
        .digest(hash_digest)
    );

    integer completions = 0, passed = 0, stalls = 0, i;
    reg previous_done = 0;
    always @(posedge clk) begin
        if (!rst && done) begin
            if (previous_done) begin
                $display("FAIL sha256_merkle_tb: done longer than one cycle");
                $finish;
            end
            completions = completions + 1;
        end
        previous_done = !rst && done;
    end

    task begin_tree;
        begin
            start = 1;
            @(negedge clk);
            start = 0;
        end
    endtask

    task offer;
        input [7:0] data;
        input valid, ending;
        begin
            byte_in = data;
            byte_valid = valid;
            last = ending;
            @(posedge clk);
            while (ready !== 1'b1) begin
                stalls = stalls + 1;
                @(posedge clk);
            end
            @(negedge clk);
            byte_valid = 0;
            last = 0;
        end
    endtask

    // The offset changes every 256 bytes so exchanging adjacent leaves
    // changes the root. The final partial leaf exercises byte ordering too.
    function [7:0] data_at;
        input integer index;
        begin data_at = 37*index + 11 + (index >> 8); end
    endfunction

    task check_tree;
        input integer length;
        input [255:0] expected;
        integer pos;
        begin
            begin_tree;
            if (length == 0) offer(8'hff, 0, 1);
            for (pos=0; pos<length; pos=pos+1) begin
                if (pos%43 == 16) repeat (3) @(negedge clk);
                offer(data_at(pos), 1, pos == length-1);
            end
            while (done !== 1'b1) @(negedge clk);
            if (hash_digest !== expected) begin
                $display("FAIL Merkle %0d bytes: got %h expected %h", length, hash_digest, expected);
                $finish;
            end
            passed = passed + 1;
            @(negedge clk);
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        // Abort after accumulating two complete leaves. The next root may
        // only depend on the bytes supplied after this reset.
        begin_tree;
        for (i=0; i<520; i=i+1)
            offer(data_at(i), 1, 0);
        rst = 1;
        @(negedge clk);
        rst = 0;

        // Independent Python hashlib vectors: prefix 00 per 256-byte leaf,
        // prefix 01 per pair, promote any unpaired node at each level.
        check_tree(0,     256'h6e340b9cffb37a989ca544e6bb780a2c78901d3fb33738768511a30617afa01d);
        check_tree(1,     256'hf09a7a12954169ae595d12d870e69a4c0092003157d72523d626d2a3990241e2);
        check_tree(255,   256'h14e1a543be5533e1f4ca83586926a21f67cf5491375621ba4f2dbee60dbfbef8);
        check_tree(256,   256'h6561ade35b92b3ddc73c6f6b4a5ac0a3a2b10e10af4348999f2186c126440405);
        check_tree(257,   256'he521727a1f111c8478e8199616890e31037c8f5eb226dbc72b70880b20c4693c);
        check_tree(513,   256'he1a22bfb8dc8683bf824d325141bc1b724f2f6cf70a3b60b95ab998576098e24);
        check_tree(768,   256'h3fd3e06ac860a91ddbe41d977dfca90779be26ebcd30929174850bb3da03c3c8);
        check_tree(1025,  256'h35121af726ec06022dfed17ab32555202202c62f7dede8e54bdc79fd3dc1ad01);
        check_tree(1537,  256'h791ea2ecdb95fd6c1ba7d30aa55134dada54f652c684050568fa072d7a7b8d5e);
        check_tree(65535, 256'hff16bcd2843ac3df3436e55ebc8f95ad23465829038c61b87374701a948062a7);
        if (passed != completions || stalls == 0) begin
            $display("FAIL Merkle jobs=%0d done pulses=%0d stalls=%0d", passed, completions, stalls);
            $finish;
        end
        $display("PASS sha256_merkle_tb: %0d roots, 1 reset abort, largest input 65535 bytes", passed);
        $finish;
    end
    initial begin
        #15000000;
        $display("FAIL sha256_merkle_tb timeout after %0d roots", passed);
        $finish;
    end
endmodule
