`timescale 1ns/1ps

module sha256_top #(
    parameter CLK_FREQ  = 100_000_000,
    parameter BAUD_RATE = 115_200;
)(
    input wire  clk,
    input wire  rst,        // active-high
    input wire  rx,         // from the PC's USB-serial TX
    output wire tx          // to the PC's USB-serial RX

);
    localparam CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    localparam TIMEOUT      = CLK_FREQ / 10;        // used to check if theres a 100 ms gap mid message => abort
    
    // UART Wrapper
    wire [7:0]   rx_data;
    wire         rx_valid, rx_busy, framing_error;
    wire         digest_ready, digest_busy, digest_done;
    reg          digest_valid = 1'b0;      // 1-cycle pulse: "send this digest"
    wire [255:0] sha_digest;

    uart_wrapper #(.CLK_FREQ(CLK_FREQ), .BAUD_RATE(BAUD_RATE)) u_uart (
        .clk(clk), .reset(rst),
        .rx(rx), .tx(tx),
        .rx_data(rx_data), .rx_valid(rx_valid),
        .rx_busy(rx_busy), .framing_error(framing_error),
        .digest(sha_digest),               // core holds digest stable until next start
        .digest_valid(digest_valid),
        .digest_ready(digest_ready), .digest_busy(digest_busy),
        .digest_done(digest_done));

    // FSM states
    localparam LEN = 3'd0;      // receive 4 length bytes
    localparam START = 3'd1;    // pulse core.start
    localparam DATA  = 3'd2;    // stream N bytes into the core
    localparam WAIT  = 3'd3;    // wait for core.done
    localparam REPLY = 3'd4;    // hand the digest to uart_wrapper
    localparam DRAIN = 3'd5;    // after an error: ignore bytes until the line goes quiet

    reg [2:0]   state       = LEN;
    reg [1:0]   len_cnt;
    reg [31:0]  msg_len     = 32'd0;
    reg [31:0]  remaining   = 32'd0;
    reg [7:0]   hold        = 8'h00;   // one received byte waiting for the core
    reg         pending     = 1'b0;
    reg [31:0]  idle_cnt    = 32'd0;

endmodule