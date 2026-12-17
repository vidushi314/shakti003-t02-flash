// -----------------------------------------------------------------------------
// Module : shakti003_flash
// Purpose: T02 top-level integration wrapper: AXI4-Lite slave, IRQ and logical SPI IO.
// Project: SHAKTI T02 - Program Flash, Boot and Unique ID
// Contract: docs/flash/RTL_INTERFACE_SPEC.md (Interface revision 1.0)
// Language: Verilog-2005
// NOTE: Interface skeleton only. Implement logic without changing the port
//       contract unless the integration lead approves and updates the spec.
// -----------------------------------------------------------------------------

module shakti003_flash #(
    parameter [23:0] APP_FLASH_OFFSET = 24'h10_0000,
    parameter integer SPI_HALF_PERIOD_CLKS = 6
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    // AXI4-Lite slave: 32-bit address/data
    input  wire [31:0] s_awaddr,
    input  wire        s_awvalid,
    output wire        s_awready,

    input  wire [31:0] s_wdata,
    input  wire [3:0]  s_wstrb,
    input  wire        s_wvalid,
    output wire        s_wready,

    output wire [1:0]  s_bresp,
    output wire        s_bvalid,
    input  wire        s_bready,

    input  wire [31:0] s_araddr,
    input  wire        s_arvalid,
    output wire        s_arready,

    output wire [31:0] s_rdata,
    output wire [1:0]  s_rresp,
    output wire        s_rvalid,
    input  wire        s_rready,

    // One logical interrupt line; SoC integration maps it to PLIC source 24
    output wire [0:0]  irq,

    // Logical SPI IO vector. io_oeb is active-low: 0=drive, 1=input.
    input  wire [3:0]  io_in,
    output wire [3:0]  io_out,
    output wire [3:0]  io_oeb
);

    // TODO: Implement this module according to RTL_INTERFACE_SPEC.md.
    // Keep clk_en synchronous; do not infer gated clocks or FPGA primitives here.

endmodule
