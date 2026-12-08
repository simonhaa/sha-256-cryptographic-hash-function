`timescale 1ns/1ps

// 8N1 UART: 8-bit data, no parity, and 1 stop bit
// Samples each bit in the middle

module uart_rx #(
    parameter CLKS_PER_BIT = 868        // 100 MHz / 115200 Baud = 868
)(
    input wire          clk,
    input wire          rst,            // active high sync reset
    input wire          rx_line,        // serial line from host pc
    output reg [7:0]    rx_data,        // received byte
    output reg          rx_valid        // one cycle pulse when data is good
);

// Two flip-flop synchronizer (prevent metastability for an incoming async source)
// rx_line is HIGH; when it goes LOW, signals start
reg rx_s1 = 1'b1, rx_s2 = 1'b1;
always @(posedge clk) begin
    rx_s1 <= rx_line;
    rx_s2 <= rx_s1;
end

// FSM state encoding
localparam IDLE = 0;                    // waiting for the starting line to go low
localparam START = 1;                   // checking the start bit
localparam DATA = 2;                    // reading the 8 data bits
localparam STOP = 3;                    // checking the stop bit

reg [1:0]                       state = IDLE;
reg [$clog2(CLKS_PER_BIT) : 0]  clk_cnt = 0;
reg [2:0]                       bit_idx = 0;
reg [7:0]                       rx_buf = 0;

always @(posedge clk) begin
    rx_valid <= 1'b0;   // one cycle
    if (rst) begin
        state <= IDLE;
        clk_cnt <= 0;
        bit_idx <= 0;
    end else begin
        case (state)
            IDLE: begin
                clk_cnt <= 0;
                if (rx_s2 == 1'b0) state <= START;          // rx_line is LOW to signal start
            end
            // START: find the middle of the data bit
            START: begin
                if (clk_cnt == CLKS_PER_BIT/2 - 1) begin    // waits half a bit time (since middle is most stable)
                    clk_cnt <= 0;
                    if (rx_s1 == 1'b0) begin
                        bit_idx <= 0;
                        state <= DATA;
                    end else state <= IDLE;                 // noise filter
                end else clk_cnt <= clk_cnt + 1;
            end
            // DATA: read 8 data bits
            DATA: begin
                if (clk_cnt == CLKS_PER_BIT - 1) begin      // writes line's value into position bit_idx of rx_buf every bit
                    clk_cnt <= 0;
                    rx_buf[bit_idx] <= rx_s2;               // LSB first
                    if (bit_idx == 3'd7) state <= STOP;
                    else bit_idx <= bit_idx + 1;
                end else clk_cnt <= clk_cnt + 1;
            end
            // STOP: check the stop bit and output the byte
            STOP: begin
                if (clk_cnt == CLKS_PER_BIT - 1) begin
                    clk_cnt <= 0;
                    state <= IDLE;
                    if (rx_s2 == 1'b1) begin                    // valid stop bit
                        rx_data <= rx_buf;
                        rx_valid <= 1'b1;
                    end
                end else clk_cnt <= clk_cnt + 1;
            end
        default: state <= IDLE;
        endcase
    end
end

endmodule