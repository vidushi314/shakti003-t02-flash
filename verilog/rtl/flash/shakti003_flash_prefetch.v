// -----------------------------------------------------------------------------
// Module : shakti003_flash_prefetch
// Purpose: One-line, 16-byte direct-mapped prefetch buffer.
// Project: SHAKTI T02 - Program Flash, Boot and Unique ID
// Contract: docs/flash/RTL_INTERFACE_SPEC.md (Interface revision 1.0)
// Language: Verilog-2005
// NOTE: Interface skeleton only. Implement logic without changing the port
//       contract unless the integration lead approves and updates the spec.
// -----------------------------------------------------------------------------

module shakti003_flash_prefetch (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         clk_en,

    input  wire         lookup_valid,
    input  wire [23:0]  lookup_addr,
    output wire         lookup_hit,
    output wire [31:0]  lookup_data,

    input  wire         fill_valid,
    input  wire [23:0]  fill_addr,
    input  wire [127:0] fill_data,

    input  wire         invalidate
);

    // TODO: Implement this module according to RTL_INTERFACE_SPEC.md.
    // Keep clk_en synchronous; do not infer gated clocks or FPGA primitives here.

endmodule
