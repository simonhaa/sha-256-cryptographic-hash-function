module round_core_tb;

reg clk, load, en;
reg [255:0] h_in;
reg [31:0] w, k;
wire [255:0] out; 

round_core dut (
    .clk(clk),
    .load(load),
    .en(en),
    .h_in(h_in),
    .w(w),
    .k(k),
    .out(out)
);

always #5 clk = ~clk;       // 10 ns period = 100 MHz

endmodule