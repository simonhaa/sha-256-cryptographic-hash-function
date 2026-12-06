module uart_rx #(
    parameter CLKS_PER_BIT = 868
)(
    input wire          clk,
    input wire          rst,
    input wire          rx_start,
    input wire [7:0]    rx_data,
    output reg          rx_line = 1'b1,    // idle HIGH immediately
    output reg          rx_busy = 1'b0
);

endmodule