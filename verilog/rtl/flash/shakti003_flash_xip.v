// -----------------------------------------------------------------------------
// Module : shakti003_flash_xip
// Purpose: Execute-in-place read engine with address translation and 16-byte line-fill requests.
// Project: SHAKTI T02 - Program Flash, Boot and Unique ID
// Contract: docs/flash/RTL_INTERFACE_SPEC.md (Interface revision 1.0)
// Language: Verilog-2005
// NOTE: Interface skeleton only. Implement logic without changing the port
//       contract unless the integration lead approves and updates the spec.
// -----------------------------------------------------------------------------

module shakti003_flash_xip #(
    parameter [23:0] APP_FLASH_OFFSET = 24'h10_0000
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    // One dispatched CPU read at a time
    input  wire        req_valid,
    output wire        req_ready,
    input  wire [31:0] req_addr,
    output wire        rsp_valid,
    input  wire        rsp_ready,
    output wire [31:0] rsp_data,
    output wire [1:0]  rsp_code,

    // Scheduler client request descriptor
    output wire        spi_req_valid,
    input  wire        spi_req_ready,
    output wire [7:0]  spi_req_opcode,
    output wire [23:0] spi_req_addr,
    output wire        spi_req_addr_en,
    output wire [2:0]  spi_req_dummy_bytes,
    output wire [1:0]  spi_req_data_dir,
    output wire [8:0]  spi_req_data_len,

    // Scheduler receive-byte stream (XIP is receive-only)
    input  wire [7:0]  spi_rx_data,
    input  wire        spi_rx_valid,
    output wire        spi_rx_ready,
    input  wire        spi_tx_ready,
    output wire        spi_tx_valid,
    output wire [7:0]  spi_tx_data,
    input  wire        spi_done,
    input  wire        spi_error,

    // Invalidate after a successful program/erase operation
    input  wire        cache_invalidate
);

    // TODO: Implement this module according to RTL_INTERFACE_SPEC.md.
    // Keep clk_en synchronous; do not infer gated clocks or FPGA primitives here.

endmodule
