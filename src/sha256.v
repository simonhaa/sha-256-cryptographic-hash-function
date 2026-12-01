`timescale 1ns/1ps

// Pulse start while idle. From the next cycle, transfer bytes on ready &&
// byte_valid, with last on the final byte. For an empty message pulse start
// with last=1 and byte_valid=0, or assert last alone while ready.
module sha256 (
    input wire              clk, 
    input wire              rst, 
    input wire              start,
    input wire [7:0]        byte_in,
    input wire              byte_valid, 
    input wire              last,
    output wire             ready, 
    output wire             done,
    output wire [255:0]     digest
);
    localparam IDLE=0, RECEIVE=1, MARK=2, ZEROS=3, LENGTH=4,
               LOAD=5, ROUNDS=6, UPDATE=7, COMPLETE=8;
               
    reg [3:0] state, resume_state;
    reg [5:0] used, round_index;
    reg [63:0] bit_length;
    reg [511:0] block;
    wire [31:0] word, constant_word;
    wire [255:0] work;
    assign ready = !rst && state == RECEIVE;
    assign done = !rst && state == COMPLETE;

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
            IDLE: if (start) begin
                used <= 0;
                bit_length <= 0;
                state <= (last && !byte_valid) ? MARK : RECEIVE;
            end
            RECEIVE: begin
                if (byte_valid) begin
                    block <= {block[503:0], byte_in};
                    used <= used + 1'b1;
                    bit_length <= bit_length + 64'd8;
                    if (used == 63) begin
                        resume_state <= last ? MARK : RECEIVE;
                        state <= LOAD;
                    end else if (last)
                        state <= MARK;
                end else if (last)
                    state <= MARK;
            end
            MARK, ZEROS: begin
                block <= {block[503:0], (state == MARK ? 8'h80 : 8'h00)};
                used <= used + 1'b1;
                if (used == 63) begin
                    resume_state <= ZEROS;
                    state <= LOAD;
                end else if (used == 55)
                    state <= LENGTH;
                else
                    state <= ZEROS;
            end
            LENGTH: begin
                // The low 56 bytes now hold the message tail and padding.
                block <= {block[447:0], bit_length};
                resume_state <= COMPLETE;
                state <= LOAD;
            end
            LOAD: begin
                round_index <= 0;
                state <= ROUNDS;
            end
            ROUNDS: begin
                round_index <= round_index + 1'b1;
                if (round_index == 63)
                    state <= UPDATE;
            end
            UPDATE: state <= resume_state;
            COMPLETE: state <= IDLE;
            default: state <= IDLE;
        endcase
    end
endmodule
