`timescale 1ns/1ps
module sha256_tb;
    reg clk=0, rst=1, start=0, byte_valid=0, last=0;
    reg [7:0] byte_in=0;
    wire ready, done;
    wire [255:0] digest;
    integer passed=0;
    always #5 clk=~clk;
    sha256 dut(.clk(clk),.rst(rst),.start(start),.byte_in(byte_in),
        .byte_valid(byte_valid),.last(last),.ready(ready),.done(done),.digest(digest));

    // Three-byte vector uses "abc"; others use byte i = (37*i+11) mod 256.
    task check_hash;
        input integer size;
        input [255:0] expected;
        integer i;
        begin
            start=1; last=(size==0);
            @(negedge clk); start=0; last=0;
            for (i=0; i<size; i=i+1) begin
                if (i%7==2) @(negedge clk);
                byte_in=(size==3) ? 8'h61+i : 37*i+11;
                byte_valid=1; last=(i==size-1);
                while (!ready) @(negedge clk);
                @(negedge clk); byte_valid=0; last=0;
            end
            while (!done) @(negedge clk);
            if (digest !== expected) begin
                $display("FAIL %0d bytes: got %h expected %h", size,digest,expected);
                $finish;
            end
            @(negedge clk);
            if (done !== 0) begin $display("FAIL done pulse"); $finish; end
            passed=passed+1;
        end
    endtask

    initial begin
        repeat (3) @(negedge clk); rst=0;
        // Abort an in-progress compression, then start a fresh message.
        start=1; last=1; @(negedge clk); start=0; last=0;
        repeat (75) @(negedge clk); rst=1; @(negedge clk); rst=0;
        check_hash(0, 256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855);
        check_hash(3, 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad);
        check_hash(1, 256'he7cf46a078fed4fafd0b5e3aff144802b853f8ae459a4f0c14add3314b7cc3a6);
        check_hash(55, 256'h2900465fcb533e05a158fd2b3be0e5e3b03740d83060aa3580e0d98a96bf2384);
        check_hash(56, 256'h31454ff48ef36af2f08fd511bdc37d9d5855ac23e992e5ff5445cb6b7674a674);
        check_hash(63, 256'h5f6401b96532c36de4e65beec0409b69b1d181864c8009b7a04f43e5d56350d1);
        check_hash(64, 256'h94eb5de4943613fd048dc93393ab06877405faa39c11f53e9386083339833e7e);
        check_hash(65, 256'hfc518669b6eb4b4dd91827ecacef86689c725bd5bab888fd3b26dbb196eec954);
        check_hash(119, 256'hb0dc41b1a384e2f1203f0351b38fbeaafceef577ce1191d5bfc25da39f721eae);
        check_hash(120, 256'h5df24dd802ac26132ce608dcb5f09841eef039ee0f152acf98d26d17fe4e88e6);
        check_hash(128, 256'h0aedd4856f8eba0963627336ad5144a9a7dbe12498e6066f0165fc97d8ddee4c);
        check_hash(300, 256'h9b854f0a59eabeac0b0ecaee1f5cd7ab3bfbc93e9b33e2a89ac338b237f300f2);
        check_hash(3, 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad);
        $display("PASS sha256_tb: %0d end-to-end digests", passed);
        $finish;
    end
    initial begin #200000; $display("FAIL timeout"); $finish; end
endmodule
