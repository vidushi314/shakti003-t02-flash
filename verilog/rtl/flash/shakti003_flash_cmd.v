// -----------------------------------------------------------------------------
// Module : shakti003_flash_cmd
// Purpose: Flash command sequencer for write-enable, sector erase, page program and WIP polling.
// Project: SHAKTI T02 - Program Flash, Boot and Unique ID
// Contract: docs/flash/RTL_INTERFACE_SPEC.md (Interface revision 1.0)
// Language: Verilog-2005
// NOTE: Interface skeleton only. Implement logic without changing the port
//       contract unless the integration lead approves and updates the spec.
// -----------------------------------------------------------------------------

module shakti003_flash_cmd #(
    parameter integer WIP_TIMEOUT_CLKS = 24_000_000
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    // Command request from register bank
    input  wire        cmd_req_valid,
    output wire        cmd_req_ready,
    input  wire [1:0]  cmd_req_op,
    input  wire [23:0] cmd_req_addr,
    input  wire [8:0]  cmd_req_length,

    // Page buffer synchronous read port
    output wire        buf_rd_en,
    output wire [5:0]  buf_rd_addr,
    input  wire [31:0] buf_rd_data,
    input  wire        buf_rd_valid,

    // Scheduler client transaction descriptor
    output wire        spi_req_valid,
    input  wire        spi_req_ready,
    output wire [7:0]  spi_req_opcode,
    output wire [23:0] spi_req_addr,
    output wire        spi_req_addr_en,
    output wire [2:0]  spi_req_dummy_bytes,
    output wire [1:0]  spi_req_data_dir,
    output wire [8:0]  spi_req_data_len,

    // Scheduler transmit-byte stream
    output wire [7:0]  spi_tx_data,
    output wire        spi_tx_valid,
    input  wire        spi_tx_ready,

    // Scheduler receive-byte stream
    input  wire [7:0]  spi_rx_data,
    input  wire        spi_rx_valid,
    output wire        spi_rx_ready,
    input  wire        spi_done,
    input  wire        spi_error,

    // Status/control outputs to scheduler and register bank
    output wire        cmd_lock,
    output wire        flash_wip,
    output wire        flash_wel,
    output wire        cmd_busy,
    output wire        cmd_done,
    output wire        cmd_error,
    output wire [7:0]  cmd_error_code,
    output wire        cache_invalidate
);

    // TODO: Implement this module according to RTL_INTERFACE_SPEC.md.
    // Keep clk_en synchronous; do not infer gated clocks or FPGA primitives here.

endmodule
