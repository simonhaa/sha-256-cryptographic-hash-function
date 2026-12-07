`timescale 1ns/1ps

// Pulse start while idle. From the next cycle, transfer bytes on ready &&
// byte_valid, with last on the final byte. For an empty message pulse start
// with last=1 and byte_valid=0, or assert last alone while ready.
//
// Bytes are collected left-aligned in buffer (byte 0 in bits 511:504). Every
// full 64-byte block is hashed as-is. The final partial block (the tail) is
// padded by the padding module when it holds 0..55 bytes. A tail of 56..63
// bytes has no room for the length, so the 0x80 marker goes in this block
// and the length goes in an extra block (EXTRA).

module sha256 (
    input wire              clk, 
    input wire              rst,            // active high sync reset
    input wire              start,
    input wire [7:0]        byte_in,        
    input wire              byte_valid, 
    input wire              last,
    output wire             ready, 
    output wire             done,
    output wire [255:0]     digest
);
    localparam  IDLE=0, RECEIVE=1, PAD=2, EXTRA=3,
                LOAD=4, ROUNDS=5, UPDATE=6, COMPLETE=7;
               
    reg [3:0]       state, resume_state;
    reg [5:0]       used, round_index;                // used = bytes in buffer (0..63)
    reg [63:0]      bit_length;                      // total message length in bits
    reg [511:0]     buffer;                         // incoming bytes, zero past 'used'
    reg [511:0]     block;                          // block handed to message schedule
    wire [31:0]     word, constant_word;
    wire [255:0]    work;
    wire [511:0]    padded;

    assign ready = !rst && state == RECEIVE;
    assign done = !rst && state == COMPLETE;

    // padding takes the first 55 bytes of the tail. Its length field only
    // counts the tail, so the FSM replaces the low 64 bits with bit_length.
    padding pad(.message(buffer[511:72]), .message_length(used),
        .padded_block(padded));

    // 0x80 marker at byte position 'used', for tails of 56..63 bytes
    wire [511:0] marker = {8'h80, 504'b0} >> {used, 3'b000};

    message_schedule schedule(.clk(clk), .load(state == LOAD),
        .shift(state == ROUNDS), .block(block), .w_t(word));
    k_rom constants(.round(round_index), .k(constant_word));
    round_core core(.clk(clk), .load(state == LOAD), .en(state == ROUNDS),
        .h_in(digest), .w(word), .k(constant_word), .out(work));
    hash_state chaining(.clk(clk), .rst(rst), .init(state == IDLE && start),
        .update(state == UPDATE), .work(work), .h(digest));

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
        end else case (state)
            // IDLE: wait for start. On start, clear the byte count, length
            // and buffer (hash_state resets H to H_INIT on the same edge).
            // An empty message (last with no byte) skips straight to PAD
            IDLE: if (start) begin
                used <= 0;
                bit_length <= 0;
                buffer <= 0;
                state <= (last && !byte_valid) ? PAD : RECEIVE;
            end
            // RECEIVE: ready is high. Each valid byte is written into the
            // next free slot of buffer and counted in bit_length. The 64th
            // byte completes a block, which goes to LOAD for hashing; the
            // buffer is then emptied and we return here (or go to PAD if
            // that byte was the last). last on a partial block goes to PAD.
            RECEIVE: begin
                if (byte_valid) begin
                    bit_length <= bit_length + 64'd8;
                    if (used == 63) begin
                        // Block full: hash it, then start an empty buffer
                        block <= {buffer[511:8], byte_in};
                        buffer <= 0;
                        used <= 0;
                        resume_state <= last ? PAD : RECEIVE;
                        state <= LOAD;
                    end else begin
                        buffer[511 - 8*used -: 8] <= byte_in;
                        used <= used + 1'b1;
                        if (last)
                            state <= PAD;
                    end
                end else if (last)
                    state <= PAD;
            end
            // PAD: the whole message has arrived; buffer holds the tail
            // (the 0..63 bytes left after the last full block). Build the
            // final block from it, then hash it via LOAD.
            PAD: begin
                if (used <= 55) begin
                    // Tail, 0x80, zeros and length all fit in one block
                    block <= {padded[511:64], bit_length};
                    resume_state <= COMPLETE;
                end else begin
                    // Tail and 0x80 fill this block; length needs another
                    block <= buffer | marker;
                    resume_state <= EXTRA;
                end
                state <= LOAD;
            end
            // EXTRA: only reached when the tail was 56..63 bytes. The
            // previous block carried the tail and 0x80; this block is all
            // zeros except the 64-bit message length at the bottom.
            EXTRA: begin
                block <= {448'b0, bit_length};
                resume_state <= COMPLETE;
                state <= LOAD;
            end
            // LOAD (1 cycle): message_schedule copies block into its 16-word
            // window and round_core copies the current digest into a..h.
            // Every state that enters LOAD has already set block and
            // resume_state.
            LOAD: begin
                round_index <= 0;
                state <= ROUNDS;
            end
            // ROUNDS (64 cycles): each cycle runs one compression round with
            // W_t from the schedule and K_t from k_rom[round_index]
            ROUNDS: begin
                round_index <= round_index + 1'b1;
                if (round_index == 63)
                    state <= UPDATE;
            end
            // UPDATE (1 cycle): hash state adds a..h into H. Then go where
            // the state before LOAD asked: RECEIVE for more bytes, PAD or
            // EXTRA for more padding, or COMPLETE when the message is done
            UPDATE: state <= resume_state;
            // COMPLETE (1 cycle): done is high and digest holds the final
            // hash. Digest stays valid in IDLE until the next start.
            COMPLETE: state <= IDLE;
            // Unused encodings go to IDLE
            default: state <= IDLE;
        endcase
    end
endmodule
