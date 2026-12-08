`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/12/05 22:28:09
// Design Name: 
// Module Name: uart_loopback
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: The purpose of the loopback is to test if the RX and TX work together as a pair
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module uart_loopback#(
    parameter CLK_FREQ = 100_000_000,
    parameter BAUD_RATE = 115200
    )(
    input wire clk,
    input wire reset,
    input wire rx,
    output wire tx,
    output reg overflow
    );

    //UART RX signals
    wire [7:0] rx_data;
    wire rx_valid;
    wire rx_busy;
    wire framing_error;

    //UART TX signals
    reg [7:0] tx_data;
    reg tx_start;
    wire tx_busy;
    wire tx_done;

    //used to temporarily store the received byte
    reg [7:0] buffer;
    reg pending; //whether there is a byte waiting to be sent

    //check if TX is ready to send the buffered data
    wire send_buffer;
    assign send_buffer = pending && !tx_busy && !tx_start;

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

    //main loopback control logic
    always @(posedge clk) begin

        //reset all registers
        if (reset) begin
            tx_data <= 0;
            tx_start <= 0;
            buffer <= 0;
            pending <= 0;
            overflow <= 0;
        end

        else begin

            //default situation single clock pulse
            tx_start <= 1'b0;

            //send the stored byte when TX is available
            if (send_buffer) begin
                tx_data <= buffer;
                tx_start <= 1'b1;
                pending <= 1'b0;
            end

            //check if RX has received a valid byte
            if (rx_valid) begin

                //store the new byte if buffer is available
                if (!pending || send_buffer) begin
                    buffer <= rx_data;
                    pending <= 1'b1;
                end

                else begin
                    //buffer is full and cannot store another byte
                    overflow <= 1'b1;
                end
            end
        end
    end
endmodule
