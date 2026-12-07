`timescale 1ns/1ps

// One SHA-256 datapath serves raw hashes and both HMAC passes. Start selects
// the mode. In HMAC mode send the key first, then send the message. On a
// ready cycle, last ends the current field, with or without a valid byte.
module sha256_engine (
    input wire clk, rst, start, hmac_mode,
    input wire [7:0] byte_in,
    input wire byte_valid, last,
    output wire key_ready, msg_ready, busy,
    output reg done,
    output reg [255:0] digest
);
    localparam IDLE = 0, COLLECT_KEY = 1, START_KEY_HASH = 2, REPLAY_KEY = 3,
               SEND_OVERFLOW = 4, STREAM_KEY = 5, WAIT_KEY_HASH = 6,
               START_INNER = 7, INNER_PAD = 8, MESSAGE = 9, WAIT_INNER = 10,
               START_OUTER = 11, OUTER_PAD = 12, INNER_DIGEST = 13, RESULT = 14;
    reg [3:0] state;
    reg keyed, hashed_key;
    reg [7:0] key_bytes [0:63];
    reg [6:0] key_count;
    reg [5:0] index;
    reg [7:0] overflow_byte;
    reg overflow_last;
    reg [255:0] key_hash, inner_hash;

    wire [255:0] core_digest;
    wire core_ready, core_done;
    wire core_start = (state == IDLE && start && !hmac_mode) ||
                      state == START_KEY_HASH || state == START_INNER || state == START_OUTER;
    reg [7:0] core_byte;
    reg core_valid, core_last;
    assign busy = state != IDLE;
    assign key_ready = !rst && (state == COLLECT_KEY || (state == STREAM_KEY && core_ready));
    assign msg_ready = state == MESSAGE && core_ready;

    // Short keys are zero-extended on read. The array only needs writes for
    // actual bytes. A long key uses its 32-byte SHA-256 digest instead.
    wire [7:0] normalized_byte = hashed_key ?
        (index < 32 ? key_hash[255 - 8*index[4:0] -: 8] : 8'h00) :
        (index < key_count ? key_bytes[index] : 8'h00);

    always @* begin
        core_byte = 0;
        core_valid = 0;
        core_last = 0;
        case (state)
            REPLAY_KEY: begin
                core_byte = key_bytes[index];
                core_valid = 1;
            end
            SEND_OVERFLOW: begin
                core_byte = overflow_byte;
                core_valid = 1;
                core_last = overflow_last;
            end
            STREAM_KEY, MESSAGE: begin
                core_byte = byte_in;
                core_valid = byte_valid;
                core_last = last;
            end
            INNER_PAD, OUTER_PAD: begin
                core_byte = normalized_byte ^ (state == INNER_PAD ? 8'h36 : 8'h5c);
                core_valid = 1;
            end
            INNER_DIGEST: begin
                core_byte = inner_hash[255 - 8*index[4:0] -: 8];
                core_valid = 1;
                core_last = index == 31;
            end
            default: ;
        endcase
    end

    sha256 core (.clk(clk), .rst(rst), .start(core_start), .byte_in(core_byte),
                 .byte_valid(core_valid), .last(core_last), .ready(core_ready),
                 .done(core_done), .digest(core_digest));

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            done <= 0;
            digest <= 0;
        end else begin
            done <= 0;
            case (state)
                IDLE: if (start) begin
                    keyed <= hmac_mode;
                    key_count <= 0;
                    hashed_key <= 0;
                    state <= hmac_mode ? COLLECT_KEY : MESSAGE;
                end
                COLLECT_KEY: begin
                    if (byte_valid && key_count == 64) begin
                        // Accept byte 65 before stalling the producer. Only
                        // this path needs an extra SHA pass over the key.
                        overflow_byte <= byte_in;
                        overflow_last <= last;
                        state <= START_KEY_HASH;
                    end else begin
                        if (byte_valid) begin
                            key_bytes[key_count[5:0]] <= byte_in;
                            key_count <= key_count + 1'b1;
                        end
                        if (last) state <= START_INNER;
                    end
                end
                START_KEY_HASH: begin
                    index <= 0;
                    state <= REPLAY_KEY;
                end
                REPLAY_KEY: if (core_ready) begin
                    index <= index + 1'b1;
                    if (index == 63) state <= SEND_OVERFLOW;
                end
                SEND_OVERFLOW: if (core_ready)
                    state <= overflow_last ? WAIT_KEY_HASH : STREAM_KEY;
                STREAM_KEY: if (core_ready && last) state <= WAIT_KEY_HASH;
                WAIT_KEY_HASH: if (core_done) begin
                    key_hash <= core_digest;
                    hashed_key <= 1;
                    state <= START_INNER;
                end
                START_INNER, START_OUTER: begin
                    index <= 0;
                    state <= state == START_INNER ? INNER_PAD : OUTER_PAD;
                end
                INNER_PAD, OUTER_PAD: if (core_ready) begin
                    index <= index + 1'b1;
                    if (index == 63) state <= state == INNER_PAD ? MESSAGE : INNER_DIGEST;
                end
                MESSAGE: if (core_ready && last)
                    state <= keyed ? WAIT_INNER : RESULT;
                WAIT_INNER: if (core_done) begin
                    inner_hash <= core_digest;
                    state <= START_OUTER;
                end
                INNER_DIGEST: if (core_ready) begin
                    index <= index + 1'b1;
                    if (index == 31) state <= RESULT;
                end
                RESULT: if (core_done) begin
                    digest <= core_digest;
                    done <= 1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
