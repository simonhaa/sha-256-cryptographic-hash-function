`timescale 1ns/1ps

module sha256_top #(
    parameter CLK_FREQ  = 100_000_000,
    parameter BAUD_RATE = 115_200
)(
    input wire  clk,
    input wire  rst,        // active-high
    input wire  rx,         // from the PC's USB-serial TX
    output wire tx          // to the PC's USB-serial RX

);
    localparam CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    localparam TIMEOUT      = CLK_FREQ / 10;        // used to check if theres a 100 ms gap mid message => abort
    
    // Reset synchronizer (using switch 1)
    wire rst_s1 = 1'b1, rst_s2 = 1'b1;
    always @(posedge clk) begin rst_s1 <= rst; rst_s2 <= rst_s1; end

    // UART Wrapper
    wire [7:0]   rx_data;
    wire         rx_valid, rx_busy, framing_error;
    wire         digest_ready, digest_busy, digest_done;
    reg          digest_valid = 1'b0;      // 1-cycle pulse: "send this digest"
    wire [255:0] sha_digest;

    uart_wrapper #(.CLK_FREQ(CLK_FREQ), .BAUD_RATE(BAUD_RATE)) u_uart (
        .clk(clk), .rst(rst_s2),
        .rx(rx), .tx(tx),
        .rx_data(rx_data), .rx_valid(rx_valid),
        .rx_busy(rx_busy), .framing_error(framing_error),
        .digest(sha_digest),               // core holds digest stable until next start
        .digest_valid(digest_valid),
        .digest_ready(digest_ready), .digest_busy(digest_busy),
        .digest_done(digest_done));

    // FSM states
    localparam LEN   = 3'd0;      // receive 4 length bytes
    localparam START = 3'd1;    // pulse core.start
    localparam DATA  = 3'd2;    // stream N bytes into the core
    localparam WAIT  = 3'd3;    // wait for core.done
    localparam REPLY = 3'd4;    // hand the digest to uart_wrapper
    localparam DRAIN = 3'd5;    // after an error: ignore bytes until the line goes quiet

    reg [2:0]   state       = LEN;
    reg [1:0]   len_cnt;                // counts how many of the 4 length bytes are received
    reg [31:0]  msg_len     = 32'd0;    // message length
    // One-byte buffer between the UART and the core
    // When rx_valid pulses, byte goes into 'hold' and pending is set to 1
    reg [31:0]  remaining   = 32'd0;    // how many message bytes are yet to come (if it equals 1, its the last byte)
    reg [7:0]   hold        = 8'h00;    // one received byte waiting for the core; stores the most recently received byte
    reg         pending     = 1'b0;     // flag: 1 = hold contains a byte the core hasn't taken yet
    reg [31:0]  idle_cnt    = 32'd0;

    reg        sha_start      = 1'b0;
    reg        sha_start_last = 1'b0;
    reg        sha_abort      = 1'b0;

    // SHA-256 Core
    wire sha_ready, sha_done;
    wire sha_byte_valid = (state == DATA) && pending;
    wire sha_last       = sha_start ? sha_start_last 
                                    : (sha_byte_valid && remaining == 32'd1);

    // SHA instantiation
    sha256 core (
        .clk(clk), .rst(rst_s2 | sha_abort),
        .start(sha_start),
        .byte_in(hold), .byte_valid(sha_byte_valid), .last(sha_last),
        .ready(sha_ready), .done(sha_done), .digest(sha_digest)
    );

    // Control FSM
    always @(posedge clk) begin
        sha_start       <= 1'b0;
        sha_abort       <= 1'b0;
        digest_valid    <= 1'b0;
        if (rst_s2) begin
            state <= LEN;
            len_cnt <= 2'd0;
            pending <= 1'b0;
        end else begin
            if (rx_valid) idle_cnt <= 32'd0;
            else if (idle_cnt != TIMEOUT) idle_cnt <= idle_cnt + 1;
            
            case (state)
                LEN: begin
                    if (framing_error) begin
                        len_cnt <= 2'd0;
                        state <= DRAIN;
                    end else if (rx_valid) begin
                        msg_len <= {msg_len[23:0], rx_data};
                        len_cnt <= len_cnt + 1'b1;
                        if (len_cnt == 2'd3) state <= START;
                    end else if (len_cnt != 2'd0 && idle_cnt == TIMEOUT)
                        len_cnt <= 2'd0;
                end

                START: begin
                    sha_start       <= 1'b1;
                    sha_start_last  <= (msg_len == 32'd0);      // decides whether last goes high with start (only for an empty message)
                    remaining       <= msg_len;
                    len_cnt         <= 2'd0;
                    pending         <= 1'b0;
                    state           <= (msg_len == 32'd0) ? WAIT : DATA;
                end

                DATA: begin
                    if (pending && sha_ready) begin
                        pending     <= 1'b0;
                        remaining   <= remaining - 1'b1;
                        if (remaining == 32'd1) state <= WAIT;
                    end
                    if (rx_valid) begin
                        hold        <= rx_data;        // core needs ~67 cycles per block
                        pending     <= 1'b1;        // so hold never overflows
                    end
                    if (framing_error) begin
                        sha_abort   <= 1'd1;
                        pending     <= 1'b0;
                        state       <= DRAIN;
                    end
                    else if (idle_cnt == TIMEOUT && !pending) begin
                        sha_abort   <= 1'b1;
                        state       <= LEN;
                    end
                end

                WAIT: if (sha_done) state <= REPLY;

                REPLY:
                    if (digest_ready) begin
                        digest_valid <= 1'b1;
                        state <= LEN;
                    end

                DRAIN:
                    if (idle_cnt == TIMEOUT) begin
                        len_cnt <= 2'd0;
                        state <= LEN;
                    end

                default: state <= LEN;
            endcase
        end
    end

endmodule