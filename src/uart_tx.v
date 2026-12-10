`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/11/29 21:05:16
// Design Name: 
// Module Name: uart_tx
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


module uart_tx #(
    parameter CLK_FREQ = 100_000_000, //A parameter is a constant determined during module configuration;
    // it is not an input that can be changed at runtime. so that if they change baud just need to change parameter
    parameter BAUD_RATE = 115_200
    )(
        input wire          clk,
        input wire          rst,
        input wire          tx_start,
        input wire [7:0]    tx_data,
        output reg          tx = 1'b1,
        output reg          tx_busy,
        output reg          tx_done
    );
    
     // the number of clock cycles for each UART bit
    localparam CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    
    //FSM state
    localparam IDLE     = 2'b00;
    localparam START    = 2'b01;
    localparam DATA     = 2'b10;
    localparam STOP     = 2'b11;
    
    //internal registers
    reg [1:0]   state;
    reg [31:0]  clock_count;
    reg [2:0]   bit_index;
    reg [7:0]   data_reg;

    always @(posedge clk) begin
        // Reset logic
        if (rst) begin
            state <= IDLE;
            clock_count <= 0;
            bit_index <= 0;
            data_reg <= 0;
            tx <= 1'b1;
            tx_busy <= 1'b0;
            tx_done <= 1'b0;
        end
        else begin
            // default situation: tx_done is a single clock pulse
            tx_done <= 1'b0;
            case (state)
            
                // state 1: wait for transmission request
                IDLE: begin
                    tx <= 1'b1;
                    tx_busy <= 1'b0;
                    clock_count <= 0;
                    bit_index <= 0;
                    
                    if (tx_start) begin
                        data_reg <= tx_data;
                        tx_busy <= 1'b1;
                        tx  <= 1'b0;
                        state <= START;
                    end
                end
                
                //state 2: send start bit
                START: begin
                    if (clock_count == CLKS_PER_BIT - 1) begin
                        clock_count <= 0;
                        tx <= data_reg[0];
                        state <= DATA; //when clock count is done, move to next state DATA
                    end
                    else begin
                        clock_count <= clock_count + 1;//otherwise continue clock counting
                    end
                end

                // state 3: send 8 data bits, LSB first
                DATA: begin
                    if (clock_count == CLKS_PER_BIT - 1) begin
                        clock_count <= 0;

                        // Check if all 8 bits have been sent
                        if (bit_index == 7) begin
                            bit_index <= 0;
                            tx <= 1'b1;
                            state <= STOP;
                        end
                        else begin
                            bit_index <= bit_index + 1;
                            tx <= data_reg[bit_index + 1];
                        end
                    end
                    else begin
                        clock_count <= clock_count + 1;
                    end
                end

                // state 4: send stop bit
                STOP: begin
                    if (clock_count == CLKS_PER_BIT - 1) begin
                        clock_count <= 0;
                        tx_busy <= 1'b0;
                        tx_done <= 1'b1;
                        state <= IDLE;
                    end
                    else begin
                        clock_count <= clock_count + 1;
                    end
                end

                // return to IDLE if state is invalid
                default: begin
                    state       <= IDLE;
                    clock_count <= 0;
                    bit_index   <= 0;
                    tx          <= 1'b1;
                    tx_busy     <= 1'b0;
                end

            endcase
        end
    end
endmodule
