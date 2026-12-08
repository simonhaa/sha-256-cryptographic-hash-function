`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/12/07 22:37:21
// Design Name: 
// Module Name: uart_wrapper
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module uart_wrapper#(
    parameter CLK_FREQ = 100_000_000,
    parameter BAUD_RATE = 115200
    )(
    input wire clk,
    input wire reset,

    //external UART signals
    input wire rx,
    output wire tx,

    //received data for SHA-256 controller
    output wire [7:0] rx_data,
    output wire rx_valid,
    output wire rx_busy,
    output wire framing_error,

    //hash result from SHA-256 controller
    input wire [255:0] digest,
    input wire digest_valid,

    //status of digest transmission
    output wire digest_ready,
    output wire digest_busy,
    output reg digest_done
    );

    //UART TX signals
    wire [7:0] tx_data;
    reg tx_start;
    wire tx_busy;
    wire tx_done;

    //FSM states
    localparam IDLE = 2'b00;
    localparam SEND_BYTE = 2'b01;
    localparam WAIT_TX = 2'b10;

    //internal registers
    reg [1:0] state;

    //used to store the complete 256-bit digest
    reg [255:0] digest_reg;

    //used to count 32 bytes from 0 to 31
    reg [4:0] byte_index;

    //take the highest 8 bits from digest_reg
    assign tx_data = digest_reg[255:248];

    //check if wrapper is ready or busy
    assign digest_ready = (state == IDLE);
    assign digest_busy = (state != IDLE);

    //instantiate UART RX
    uart_rx #(
        .CLK_FREQ(CLK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) receiver (
        .clk(clk),
        .reset(reset),
        .rx(rx),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_busy(rx_busy),
        .framing_error(framing_error)
    );

    //instantiate UART TX
    uart_tx #(
        .CLK_FREQ(CLK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) transmitter (
        .clk(clk),
        .reset(reset),
        .tx_start(tx_start),
        .tx_data(tx_data),
        .tx(tx),
        .tx_busy(tx_busy),
        .tx_done(tx_done)
    );

    //main FSM for digest transmission
    always @(posedge clk) begin

        //reset all registers
        if (reset) begin
            state <= IDLE;
            digest_reg <= 0;
            byte_index <= 0;
            tx_start <= 0;
            digest_done <= 0;
        end

        else begin

            //default situation single clock pulses
            tx_start <= 1'b0;
            digest_done <= 1'b0;

            case (state)

                //state 1:wait for the SHA-256 result
                IDLE: begin
                    byte_index <= 0;

                    //store the digest when it is valid
                    if (digest_valid) begin
                        digest_reg <= digest;
                        state <= SEND_BYTE;
                    end
                end

                //state 2:start sending one byte
                SEND_BYTE: begin

                    //check if UART TX is available
                    if (!tx_busy) begin
                        tx_start <= 1'b1;
                        state <= WAIT_TX;
                    end
                end

                //state 3:wait for the current byte to finish
                WAIT_TX: begin

                    if (tx_done) begin

                        //check if all 32 bytes have been sent
                        if (byte_index == 31) begin
                            digest_done <= 1'b1;
                            byte_index <= 0;
                            state <= IDLE;
                        end

                        else begin

                            //shift the digest left by 8 bits
                            //so the next byte moves to the highest position
                            digest_reg <= {
                                digest_reg[247:0],
                                8'b00000000
                            };

                            byte_index <= byte_index + 1;
                            state <= SEND_BYTE;

                        end
                    end
                end

                default: begin
                    state <= IDLE;
                    byte_index <= 0;
                end

            endcase
        end
    end
endmodule
