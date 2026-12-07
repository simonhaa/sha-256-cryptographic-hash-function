`timescale 1ns/1ps

// Streaming tree controller for the UART's 16-bit message length. Assert
// last with the final byte (last alone represents an empty request). The
// caller supplies one raw hash engine; its result register holds the current
// subtree between hashes and holds the root when done is asserted.
module sha256_merkle (
    input wire clk, rst, start,
    input wire [7:0] byte_in,
    input wire byte_valid, last,
    output wire ready, done,
    output wire hash_start,
    output reg [7:0] hash_byte,
    output reg hash_valid, hash_last,
    input wire hash_ready, hash_done,
    input wire [255:0] hash_digest
);
    localparam IDLE = 0, START_LEAF = 1, LEAF_TAG = 2, LEAF_DATA = 3,
               WAIT_LEAF = 4, CHECK_STACK = 5, SAVE_NODE = 6,
               START_PARENT = 7, PARENT_TAG = 8, LEFT_DIGEST = 9,
               RIGHT_DIGEST = 10, WAIT_PARENT = 11, COMPLETE = 12;
    reg [3:0] state;
    reg [7:0] leaf_offset;
    reg final_leaf;
    reg [7:0] occupied;
    reg [2:0] level;
    reg [4:0] digest_index;
    // At most 255 earlier leaves can precede a new leaf. Their subtree
    // sizes form the eight bits of a binary counter (1,2,...,128 leaves).
    (* ram_style = "distributed" *) reg [7:0] stack [0:255];
    wire [7:0] address = {level, digest_index};
    wire [7:0] digest_byte = hash_digest[255 - 8*digest_index -: 8];
    wire end_leaf = last || (byte_valid && leaf_offset == 255);

    assign hash_start = state == START_LEAF || state == START_PARENT;
    assign ready = state == LEAF_DATA && hash_ready;
    assign done = state == COMPLETE;

    always @* begin
        hash_byte = 0;
        hash_valid = 0;
        hash_last = 0;
        case (state)
            LEAF_TAG: hash_valid = 1;           // SHA256(00 || payload)
            LEAF_DATA: begin
                hash_byte = byte_in;
                hash_valid = byte_valid;
                hash_last = end_leaf;
            end
            PARENT_TAG: begin                  // SHA256(01 || left || right)
                hash_byte = 8'h01;
                hash_valid = 1;
            end
            LEFT_DIGEST: begin
                hash_byte = stack[address];
                hash_valid = 1;
            end
            RIGHT_DIGEST: begin
                hash_byte = digest_byte;
                hash_valid = 1;
                hash_last = digest_index == 31;
            end
            default: ;
        endcase
    end

    always @(posedge clk) begin
        if (state == SAVE_NODE) stack[address] <= digest_byte;
    end

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
        end else case (state)
            IDLE: if (start) begin
                occupied <= 0;
                state <= START_LEAF;
            end
            START_LEAF: begin
                leaf_offset <= 0;
                state <= LEAF_TAG;
            end
            LEAF_TAG: if (hash_ready) state <= LEAF_DATA;
            LEAF_DATA: if (ready) begin
                if (byte_valid) leaf_offset <= leaf_offset + 1'b1;
                if (end_leaf) begin
                    final_leaf <= last;
                    level <= 0;
                    state <= WAIT_LEAF;
                end
            end
            WAIT_LEAF: if (hash_done) state <= CHECK_STACK;
            CHECK_STACK: begin
                digest_index <= 0;
                if (final_leaf && occupied == 0)
                    state <= COMPLETE;
                else if (occupied[level]) begin
                    occupied[level] <= 0;
                    state <= START_PARENT;
                end else if (final_leaf) begin
                    // Promote the unpaired right subtree to the next
                    // occupied level without rehashing or duplicating it.
                    level <= level + 1'b1;
                end else state <= SAVE_NODE;
            end
            SAVE_NODE: begin
                digest_index <= digest_index + 1'b1;
                if (digest_index == 31) begin
                    occupied[level] <= 1;
                    state <= START_LEAF;
                end
            end
            START_PARENT: state <= PARENT_TAG;
            PARENT_TAG: if (hash_ready) state <= LEFT_DIGEST;
            LEFT_DIGEST: if (hash_ready) begin
                digest_index <= digest_index + 1'b1;
                if (digest_index == 31) state <= RIGHT_DIGEST;
            end
            RIGHT_DIGEST: if (hash_ready) begin
                digest_index <= digest_index + 1'b1;
                if (digest_index == 31) state <= WAIT_PARENT;
            end
            WAIT_PARENT: if (hash_done) begin
                level <= level + 1'b1;
                state <= CHECK_STACK;
            end
            COMPLETE: state <= IDLE;
            default: state <= IDLE;
        endcase
    end
endmodule
