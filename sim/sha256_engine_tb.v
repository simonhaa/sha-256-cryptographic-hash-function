`timescale 1ns/1ps

module sha256_engine_tb;
    reg clk = 0, rst = 1, start = 0, hmac_mode = 0;
    reg [7:0] byte_in = 0;
    reg byte_valid = 0, last = 0;
    wire key_ready, msg_ready, busy, done;
    wire [255:0] digest;
    reg [7:0] key_bytes [0:255];
    reg [7:0] msg_bytes [0:255];
    integer passed = 0, done_pulses = 0, stall_cycles = 0;
    integer i;
    reg previous_done = 0;

    always #5 clk = ~clk;
    sha256_engine dut (
        .clk(clk), .rst(rst), .start(start), .hmac_mode(hmac_mode),
        .byte_in(byte_in), .byte_valid(byte_valid), .last(last),
        .key_ready(key_ready), .msg_ready(msg_ready), .busy(busy),
        .done(done), .digest(digest)
    );

    always @(posedge clk) begin
        if (!rst) begin
            if (key_ready && msg_ready) begin
                $display("FAIL key and message ready simultaneously");
                $finish;
            end
            if (done && previous_done) begin
                $display("FAIL done held longer than one clock");
                $finish;
            end
            if (done)
                done_pulses = done_pulses + 1;
        end
        previous_done = !rst && done;
    end

    task begin_job;
        input keyed;
        begin
            if (busy !== 1'b0) begin
                $display("FAIL engine still busy before job %0d", passed + 1);
                $finish;
            end
            hmac_mode = keyed;
            start = 1;
            @(negedge clk);
            start = 0;
        end
    endtask

    // Present data before ready and hold it across any internal compression
    // stall. Sample ready on the transfer edge, then drive on the falling edge.
    task transfer;
        input key_phase;
        input [7:0] data;
        input valid, ending;
        begin
            byte_in = data;
            byte_valid = valid;
            last = ending;
            @(posedge clk);
            while ((key_phase ? key_ready : msg_ready) !== 1'b1) begin
                stall_cycles = stall_cycles + 1;
                @(posedge clk);
            end
            @(negedge clk);
            byte_valid = 0;
            last = 0;
        end
    endtask

    task send_field;
        input key_phase;
        input integer length;
        input separate_last;
        integer idx;
        begin
            for (idx = 0; idx < length; idx = idx + 1) begin
                if (idx % 11 == 3)
                    repeat (2) @(negedge clk);
                transfer(key_phase, key_phase ? key_bytes[idx] : msg_bytes[idx],
                         1'b1, !separate_last && idx == length - 1);
            end
            if (length == 0 || separate_last)
                transfer(key_phase, 8'hff, 1'b0, 1'b1);
        end
    endtask

    task check_job;
        input keyed;
        input integer key_length, msg_length;
        input key_last_separate, msg_last_separate;
        input [255:0] expected;
        begin
            begin_job(keyed);
            if (keyed)
                send_field(1, key_length, key_last_separate);
            send_field(0, msg_length, msg_last_separate);
            while (done !== 1'b1) @(negedge clk);
            if (digest !== expected) begin
                $display("FAIL job %0d: HMAC=%b key=%0d message=%0d",
                         passed + 1, keyed, key_length, msg_length);
                $display("  got %h expected %h", digest, expected);
                $finish;
            end
            @(negedge clk);
            if (done !== 1'b0 || busy !== 1'b0) begin
                $display("FAIL job %0d: engine did not return to idle", passed + 1);
                $finish;
            end
            passed = passed + 1;
        end
    endtask

    task reset_job;
        begin
            rst = 1;
            @(negedge clk);
            rst = 0;
            if (done !== 1'b0 || busy !== 1'b0) begin
                $display("FAIL reset did not abort the current job");
                $finish;
            end
        end
    endtask

    task load_message;
        input integer length;
        input [8*152-1:0] chars;
        integer idx;
        begin
            for (idx = 0; idx < length; idx = idx + 1)
                msg_bytes[idx] = chars[8*(length-idx-1) +: 8];
        end
    endtask

    initial begin
        for (i = 0; i < 256; i = i + 1) begin
            key_bytes[i] = i;
            msg_bytes[i] = i;
        end
        repeat (3) @(negedge clk);
        rst = 0;

        // Abort after passing the long-key threshold and again after ending
        // a raw message. Neither discarded transaction may produce a digest.
        begin_job(1);
        for (i = 0; i < 80; i = i + 1)
            transfer(1, key_bytes[i], 1, 0);
        reset_job;
        begin_job(0);
        send_field(0, 56, 0);
        repeat (5) @(negedge clk);
        reset_job;

        // Raw SHA: hashlib.sha256(bytes(range(n))).hexdigest().
        check_job(0, 0, 0, 0, 1, 256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855);
        check_job(0, 0, 65, 0, 0, 256'h4bfd2c8b6f1eec7a2afeb48b934ee4b2694182027e6d0fc075074f2fabb31781);

        // Python hmac.digest(bytes(range(k)), bytes(range(n)), "sha256").
        // Vary the end marker independently for the key and the message.
        check_job(1, 0, 0, 1, 1, 256'hb613679a0814d9ec772f95d778c35fc5ff1697c493715653c6c712144292c5ad);
        check_job(1, 64, 55, 0, 0, 256'h5f25409bf0f0db615dbe5aca0382b14ce873e12c603e4eaeedfa0af329e52f38);
        check_job(1, 65, 56, 0, 1, 256'h313960c69b2fd23d7a2a08883e7a62434c47cd8b36090a5f48e5d85fad0fa6c1);
        check_job(1, 64, 63, 1, 0, 256'hc9daab95c23f3ea76e2eb215471bc00aec3e4ca229c2c55272be65e56431572d);
        check_job(1, 65, 64, 1, 1, 256'h521d8991df57dcbd8b052f7eb53c0eabc5eb939b8bce409f46e232f4166c7328);
        check_job(1, 128, 65, 1, 0, 256'he4f7b6006de84f7619731646e322cb5048ce92ad153eab6d113e51bdb9951fe7);
        check_job(1, 129, 130, 0, 0, 256'hf73c46704419f1ce342a0a5e243290be41bc27472d9039bd7f06c4a834dad55f);
        check_job(1, 119, 0, 0, 1, 256'h1aa7edd70112bf02840a6ea6c872fbdb5b9153ad84ae2c85d0416f871b3e1759);
        check_job(1, 120, 0, 1, 1, 256'hb40a307105753e1638dd1d1730853d61a7964f35b13f5c42e6011b962378327a);
        check_job(0, 0, 130, 0, 1, 256'h8d39b60b9c767c58975b270c1d6b13c9b4507e5aee7ad496a3528e4c7f880721);

        // RFC 4231 test cases 1, 2, 6 and 7.
        for (i = 0; i < 20; i = i + 1) key_bytes[i] = 8'h0b;
        load_message(8, "Hi There");
        check_job(1, 20, 8, 0, 0, 256'hb0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7);
        {key_bytes[0], key_bytes[1], key_bytes[2], key_bytes[3]} = "Jefe";
        load_message(28, "what do ya want for nothing?");
        check_job(1, 4, 28, 1, 0, 256'h5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843);
        for (i = 0; i < 131; i = i + 1) key_bytes[i] = 8'haa;
        load_message(54, "Test Using Larger Than Block-Size Key - Hash Key First");
        check_job(1, 131, 54, 0, 0, 256'h60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54);
        load_message(152, {"This is a test using a larger than block-size key and a larger ",
                           "than block-size data. The key needs to be hashed before being ",
                           "used by the HMAC algorithm."});
        check_job(1, 131, 152, 1, 1, 256'h9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2);
        if (done_pulses != passed || stall_cycles == 0) begin
            $display("FAIL completions=%0d passed=%0d stall cycles=%0d",
                     done_pulses, passed, stall_cycles);
            $finish;
        end
        $display("PASS sha256_engine_tb: %0d digests, 2 reset aborts", passed);
        $finish;
    end

    initial begin
        #1000000;
        $display("FAIL sha256_engine_tb timeout after %0d completed jobs", passed);
        $finish;
    end
endmodule
