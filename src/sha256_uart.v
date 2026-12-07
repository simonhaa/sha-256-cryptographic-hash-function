`timescale 1ns/1ps
// Request: opcode (01=SHA, 02=HMAC, 03=Merkle), 16-bit key length, 16-bit message
// length. Lengths are big-endian. For each 06 credit, the host sends up to
// 16 bytes (exactly min(16, bytes left in this field)). Key precedes message.
// Success: 00 + 32 digest bytes, most significant first. Bad header: 15.
module sha256_uart #(
    parameter CLKS_PER_BIT = 868
) (
    input wire clk,
    input wire rst,
    input wire rx_line,
    output wire tx_line
);
    localparam OPCODE = 0, KEY_HI = 1, KEY_LO = 2, MSG_HI = 3, MSG_LO = 4,
               CHECK_HEADER = 5, START_ENGINE = 6, REQUEST_CHUNK = 7,
               RECEIVE_CHUNK = 8, STREAM_CHUNK = 9, NEXT_FIELD = 10,
               WAIT_RESULT = 11, SEND_STATUS = 12, SEND_DIGEST = 13,
               SEND_ERROR = 14;
    reg [3:0] state;
    reg [7:0] opcode;
    reg [15:0] key_length, msg_length, remaining;
    reg key_field;
    reg [7:0] chunk [0:15];
    reg [3:0] chunk_index, chunk_last;
    reg [4:0] digest_index;

    wire [7:0] rx_data;
    wire rx_valid, tx_busy;
    wire key_ready, msg_ready, hash_done;
    wire merkle_mode = opcode == 3;
    wire merkle_ready, merkle_done, merkle_hash_start, merkle_hash_valid, merkle_hash_last;
    wire [7:0] merkle_hash_byte;
    wire [255:0] digest;
    wire field_ready = merkle_mode ? merkle_ready : (key_field ? key_ready : msg_ready);
    wire done = merkle_mode ? merkle_done : hash_done;
    wire payload = state == STREAM_CHUNK;
    wire empty_field = state == REQUEST_CHUNK && remaining == 0;
    wire payload_last = empty_field || (payload && remaining == 1);

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) receiver (
        .clk(clk), .rst(rst), .rx_line(rx_line), .rx_data(rx_data), .rx_valid(rx_valid)
    );

    // The host waits for a credit before sending each chunk. This allows
    // the engine to stall even when a whole chunk arrives at line rate.
    wire credit = state == REQUEST_CHUNK && remaining != 0;
    wire tx_start = !tx_busy && (credit || state == SEND_STATUS ||
                                 state == SEND_DIGEST || state == SEND_ERROR);
    wire [7:0] tx_data = credit ? 8'h06 :
                         state == SEND_ERROR ? 8'h15 :
                         state == SEND_DIGEST ? digest[255 - 8*digest_index -: 8] :
                         8'h00;
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) transmitter (
        .clk(clk), .rst(rst), .tx_start(tx_start), .tx_data(tx_data),
        .tx_line(tx_line), .tx_busy(tx_busy)
    );

    sha256_merkle tree (
        .clk(clk), .rst(rst), .start(merkle_mode && state == START_ENGINE),
        .byte_in(chunk[chunk_index]), .byte_valid(payload), .last(payload_last),
        .ready(merkle_ready), .done(merkle_done),
        .hash_start(merkle_hash_start), .hash_byte(merkle_hash_byte),
        .hash_valid(merkle_hash_valid), .hash_last(merkle_hash_last),
        .hash_ready(msg_ready), .hash_done(hash_done), .hash_digest(digest)
    );
    sha256_engine engine (
        .clk(clk), .rst(rst), .hmac_mode(opcode == 2),
        .start(merkle_mode ? merkle_hash_start : state == START_ENGINE),
        .byte_in(merkle_mode ? merkle_hash_byte : chunk[chunk_index]),
        .byte_valid(merkle_mode ? merkle_hash_valid : payload),
        .last(merkle_mode ? merkle_hash_last : payload_last),
        .key_ready(key_ready), .msg_ready(msg_ready), .busy(), .done(hash_done), .digest(digest)
    );

    always @(posedge clk) begin
        if (rst) begin
            state <= OPCODE;
        end else case (state)
            OPCODE: if (rx_valid) begin
                opcode <= rx_data;
                state <= KEY_HI;
            end
            KEY_HI: if (rx_valid) begin
                key_length[15:8] <= rx_data;
                state <= KEY_LO;
            end
            KEY_LO: if (rx_valid) begin
                key_length[7:0] <= rx_data;
                state <= MSG_HI;
            end
            MSG_HI: if (rx_valid) begin
                msg_length[15:8] <= rx_data;
                state <= MSG_LO;
            end
            MSG_LO: if (rx_valid) begin
                msg_length[7:0] <= rx_data;
                state <= CHECK_HEADER;
            end
            CHECK_HEADER: begin
                if (((opcode == 1 || merkle_mode) && key_length == 0) || opcode == 2)
                    state <= START_ENGINE;
                else
                    state <= SEND_ERROR;
            end
            START_ENGINE: begin
                key_field <= opcode == 2;
                remaining <= opcode == 2 ? key_length : msg_length;
                state <= REQUEST_CHUNK;
            end
            REQUEST_CHUNK: begin
                if (empty_field && field_ready)
                    state <= NEXT_FIELD;
                else if (tx_start) begin
                    // Last index of a full chunk is 15. The low four
                    // bits of (remaining-1) also work for 1..15 bytes.
                    chunk_last <= remaining >= 16 ? 4'd15 : remaining[3:0] - 1'b1;
                    chunk_index <= 0;
                    state <= RECEIVE_CHUNK;
                end
            end
            RECEIVE_CHUNK: if (rx_valid) begin
                chunk[chunk_index] <= rx_data;
                if (chunk_index == chunk_last) begin
                    chunk_index <= 0;
                    state <= STREAM_CHUNK;
                end else chunk_index <= chunk_index + 1'b1;
            end
            STREAM_CHUNK: if (field_ready) begin
                remaining <= remaining - 1'b1;
                if (remaining == 1)
                    state <= NEXT_FIELD;
                else if (chunk_index == chunk_last)
                    state <= REQUEST_CHUNK;
                else
                    chunk_index <= chunk_index + 1'b1;
            end
            NEXT_FIELD: begin
                if (key_field) begin
                    key_field <= 0;
                    remaining <= msg_length;
                    state <= REQUEST_CHUNK;
                end else state <= WAIT_RESULT;
            end
            WAIT_RESULT: if (done) state <= SEND_STATUS;
            SEND_STATUS: if (tx_start) begin
                digest_index <= 0;
                state <= SEND_DIGEST;
            end
            SEND_DIGEST: if (tx_start) begin
                if (digest_index == 31) state <= OPCODE;
                else digest_index <= digest_index + 1'b1;
            end
            SEND_ERROR: if (tx_start) state <= OPCODE;
            default: state <= OPCODE;
        endcase
    end
endmodule
