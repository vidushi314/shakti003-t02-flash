module flash_rom (
    input  wire       clk,
    input  wire [7:0] addr,
    output reg  [7:0] data
);
    // declare the memory: 256 locations, 8 bits each
reg [ 7:0 ] mem [ 0:255 ];
 
    initial begin
        $readmemh("pattern.hex", mem);
    end

    always @(posedge clk) begin
        data <= mem[addr];
    end
endmodule
