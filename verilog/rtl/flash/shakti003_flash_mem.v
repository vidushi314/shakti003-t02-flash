// -----------------------------------------------------------------------------
// Module : shakti003_flash_mem
// Purpose: 256-byte page-program staging memory wrapper (64 x 32-bit words).
// Project: SHAKTI T02 - Program Flash, Boot and Unique ID
// Contract: docs/flash/RTL_INTERFACE_SPEC.md (Interface revision 1.0)
// Language: Verilog-2005
// NOTE: Interface skeleton only. Implement logic without changing the port
//       contract unless the integration lead approves and updates the spec.
// -----------------------------------------------------------------------------

module shakti003_flash_mem (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    input  wire        wr_en,
    input  wire [5:0]  wr_addr,
    input  wire [31:0] wr_data,

    input  wire        rd_en,
    input  wire [5:0]  rd_addr,
    output reg  [31:0] rd_data,
    output reg         rd_valid
);

    // TODO: Implement this module according to RTL_INTERFACE_SPEC.md.
    // Keep clk_en synchronous; do not infer gated clocks or FPGA primitives here.

endmodule
