`timescale 1ns/1ps

// 8N1 UART: 8-bit data, no parity, and 1 stop bit
// The transmission works as follows: the tx_line idles HIGH until the start bit comes
// tx_line drops LOW, beginning the data transmission, where tx_line is loaded with each data bit
// sent LSB first.
// tx_busy goes HIGH the cycle after tx_start is accepted and stays HIGH
// through the start, data and stop bits. It drops LOW at the end of the stop
// bit and stays LOW while idle. The SHA top module only starts a new byte
// when tx_busy is LOW.
// tx_line idles HIGH again.

module uart_tx #(
    parameter CLKS_PER_BIT = 868    // 100 MHz / 115200 Baud = 868
)(
    input wire          clk,
    input wire          rst,                // active high sync reset
    input wire          tx_start,           // start flag
    input wire [7:0]    tx_data,            // input data
    output reg          tx_line = 1'b1,     // idle HIGH immediately
    output reg          tx_busy = 1'b0      // when busy flag falls from 1 to 0, byte finishes, sha top module checks for LOW busy flag
);

// FSM state encoding
localparam  IDLE = 0;               // hold TX line HIGH and wait for a transmit request
localparam  START = 1;              // drive TX LOW for one bit time to mark the start bit
localparam  DATA = 2;               // shift out the 8 bits one at a time, LSB first
localparam  STOP = 3;               // drive TX HIGH for one bit time as the stop bit

reg [1:0]                       state = IDLE;
reg [$clog2(CLKS_PER_BIT) : 0]  clk_cnt = 0;    // tells you how many bits you need to count that high
reg [2:0]                       bit_idx = 0;
reg [7:0]                       tx_buf = 0;     // holds private copy of the byte being sent

always @(posedge clk) begin
    if (rst) begin
        state   <= IDLE;
        tx_line <= 1'b1;
        tx_busy <= 1'b0;
        clk_cnt <= 0;
    end else begin
        case (state)
            IDLE: begin
                tx_line <= 1'b1;        // line idles HIGH
                clk_cnt <= 0;
                if (tx_start) begin
                    tx_buf <= tx_data;
                    tx_busy <= 1'b1;        // raise busy flag
                    state <= START;
                end
            end
            // one clock cycle
            START: begin
                tx_line <= 1'b0;
                if (clk_cnt == CLKS_PER_BIT - 1) begin
                    clk_cnt <= 0;
                    bit_idx <= 0;
                    state <= DATA;
                end else
                    clk_cnt <= clk_cnt + 1;
            end
            // DATA: 8 bits of the byte go out on the TX line. Each bit is held for
            // 868 cycles, starting at 0 and ending at 7. Then the FSM moves onto the stop bit
            // TX_line is driven with the current bit of the saved byte, and stays the same for
            // the whole bit time, so the line is steady
            // State lasts 8 x 868 = 6944 cycles total, LSB first
            // 8 clock cycles
            DATA: begin
                tx_line <= tx_buf[bit_idx];                 // LSB first
                if (clk_cnt == CLKS_PER_BIT - 1) begin      // wait one bit
                    clk_cnt <= 0;
                    if (bit_idx == 3'd7) state <= STOP;
                    else bit_idx <= bit_idx + 1;
                end else clk_cnt <= clk_cnt + 1;
            end
            // one clock cycle
            STOP: begin
                tx_line <= 1'b1;        // stop bit is high
                if (clk_cnt == CLKS_PER_BIT - 1) begin
                    clk_cnt <= 0;
                    tx_busy <= 1'b0;
                    state <= IDLE;
                end else clk_cnt <= clk_cnt + 1;
            end
            default: state <= IDLE;
        endcase
    end
end

endmodule