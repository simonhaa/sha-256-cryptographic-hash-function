`timescale 1ns/1ps
// Nexys A7-100T board clock, center button, and USB-UART.
module nexys_a7_hash (
    input wire clk100, btn_center, rx_line,
    output wire tx_line
);
    wire feedback, clk25_raw, clk25, locked;
    PLLE2_BASE #(.CLKIN1_PERIOD(10.0), .DIVCLK_DIVIDE(1),
                 .CLKFBOUT_MULT(10), .CLKOUT0_DIVIDE(40)) pll (
        .CLKIN1(clk100), .CLKFBIN(feedback), .CLKFBOUT(feedback),
        .CLKOUT0(clk25_raw), .LOCKED(locked), .PWRDWN(1'b0), .RST(1'b0)
    );
    BUFG clock_buffer (.I(clk25_raw), .O(clk25));

    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_sync = 2'b11;
    always @(posedge clk25) reset_sync <= {reset_sync[0], btn_center || !locked};

    sha256_uart #(.CLKS_PER_BIT(217)) accelerator (
        .clk(clk25), .rst(reset_sync[1]), .rx_line(rx_line), .tx_line(tx_line)
    );
endmodule
