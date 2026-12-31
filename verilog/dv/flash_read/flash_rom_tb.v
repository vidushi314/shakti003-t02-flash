`timescale 1ns/1ps
module flash_rom_tb;
    reg        clk = 0;
    reg  [7:0] addr = 0;
    wire [7:0] data;

    flash_rom dut (.clk(clk), .addr(addr), .data(data));

    always #5 clk = ~clk;   // flips every 5 ns

    initial begin
        addr = 0;           
        @(posedge clk); #1; 
        $display("addr=%0d data=%h", addr, data);
        
        addr = 1;  
       @(posedge clk); #1; 
        $display("addr=%0d data=%h", addr, data);


        addr = 2;
        @(posedge clk); #1;  
        $display("addr=%0d data=%h", addr, data);
        $finish;
    end
endmodule
