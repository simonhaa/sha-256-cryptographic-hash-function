`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/11/30 21:41:12
// Design Name: 
// Module Name: uart_rx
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


module uart_rx #(
    parameter CLK_FREQ = 100_000_000,
    parameter BAUD_RATE = 115_200
    )(
        input wire          clk,
        input wire          rst,
        input wire          rx,
        output reg [7:0]    rx_data,
        output reg          rx_valid,           // to notify other modules that a complete and valid byte has been received
        output wire         rx_busy,            // to determine whether error recovery is currently being received or awaited
        output reg          framing_error       // to detect whether there is an incorrect stop bit
    );      
    
    // clock cycles per UART bit
    localparam CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    localparam HALF_BIT = CLKS_PER_BIT / 2;

    // FSM states
    localparam IDLE         = 3'b000;
    localparam START        = 3'b001;
    localparam DATA         = 3'b010;
    localparam STOP         = 3'b011;
    localparam WAIT_HIGH    = 3'b100;

    //internal registers
    reg [2:0]   state;
    reg [31:0]  clock_count;
    reg [2:0]   bit_index;
    reg [7:0]   data_reg;
    //two-stage input synchronizer
    reg rx_meta;
    reg rx_sync;
    assign rx_busy = (state != IDLE);

    //synchronize the external RX signal
    always @(posedge clk) begin
        if (rst) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
        end
        else begin
            rx_meta <= rx;
            rx_sync <= rx_meta;
        end
    end
    
    
    //main receiver FSM
    always @(posedge clk) begin

        if (rst) begin
            state <= IDLE;
            clock_count <= 0;
            bit_index <= 0;
            data_reg <= 0;
            rx_data <= 0;
            rx_valid <= 1'b0;
            framing_error <= 1'b0;
        end

        else begin

            // default situation single clock pulses
            rx_valid <= 1'b0;
            framing_error <= 1'b0;

            case (state) //start different cases
                // State 1: wait for start bit
                IDLE: begin
                    clock_count <= 0;
                    bit_index <= 0;
                    if (rx_sync == 1'b0) begin
                        state <= START;
                    end
                end

                //state 2: confirm start bit
                START: begin
                    if (clock_count == HALF_BIT - 1) begin
                        clock_count <= 0;
                        if (rx_sync == 1'b0) begin
                            state <= DATA;
                        end
                        else begin
                            state <= IDLE;
                        end
                    end
                    else begin
                        clock_count <= clock_count + 1;
                    end
                end
                //state 3: receving 8 data bits
                // LSB first
                DATA: begin
                    if (clock_count == CLKS_PER_BIT - 1) begin
                        clock_count <= 0;
                        //sample current data bit
                        data_reg[bit_index] <= rx_sync;

                        if (bit_index == 7) begin
                            bit_index <= 0;
                            state     <= STOP;
                        end
                        else begin
                            bit_index <= bit_index + 1;
                        end
                    end
                    else begin
                        clock_count <= clock_count + 1;
                    end
                end

                //state 4: check stop bit
                STOP: begin
                    if (clock_count == CLKS_PER_BIT - 1) begin
                        clock_count <= 0;
                        if (rx_sync == 1'b1) begin
                            //output the received byte
                            rx_data  <= data_reg;
                            rx_valid <= 1'b1;
                            state <= IDLE;
                        end
                        else begin
                            //invalid stop bit
                            framing_error <= 1'b1;
                            state<= WAIT_HIGH;

                        end
                    end
                    else begin
                        clock_count <= clock_count + 1;
                    end
                end

                //state 5:recover from framing error
                WAIT_HIGH: begin
                    clock_count <= 0;
                    if (rx_sync == 1'b1) begin
                        state <= IDLE;
                    end
                end
                default: begin
                    state       <= IDLE;
                    clock_count <= 0;
                    bit_index   <= 0;
                end

            endcase
        end
    end
endmodule
