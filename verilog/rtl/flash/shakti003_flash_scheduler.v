// -----------------------------------------------------------------------------
// Module : shakti003_flash_scheduler
// Purpose: Arbitrates XIP, command and UID transactions and routes byte streams to the SPI master.
// Project: SHAKTI T02 - Program Flash, Boot and Unique ID
// Contract: docs/flash/RTL_INTERFACE_SPEC.md (Interface revision 1.0)
// Language: Verilog-2005
// NOTE: Interface skeleton only. Implement logic without changing the port
//       contract unless the integration lead approves and updates the spec.
// -----------------------------------------------------------------------------

module shakti003_flash_scheduler (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    input  wire        flash_wip,
    input  wire        cmd_lock,

    // XIP client
    input  wire        xip_req_valid,
    output wire        xip_req_ready,
    input  wire [7:0]  xip_req_opcode,
    input  wire [23:0] xip_req_addr,
    input  wire        xip_req_addr_en,
    input  wire [2:0]  xip_req_dummy_bytes,
    input  wire [1:0]  xip_req_data_dir,
    input  wire [8:0]  xip_req_data_len,
    input  wire [7:0]  xip_tx_data,
    input  wire        xip_tx_valid,
    output wire        xip_tx_ready,
    output wire [7:0]  xip_rx_data,
    output wire        xip_rx_valid,
    input  wire        xip_rx_ready,
    output wire        xip_done,
    output wire        xip_error,

    // Command client
    input  wire        cmd_req_valid,
    output wire        cmd_req_ready,
    input  wire [7:0]  cmd_req_opcode,
    input  wire [23:0] cmd_req_addr,
    input  wire        cmd_req_addr_en,
    input  wire [2:0]  cmd_req_dummy_bytes,
    input  wire [1:0]  cmd_req_data_dir,
    input  wire [8:0]  cmd_req_data_len,
    input  wire [7:0]  cmd_tx_data,
    input  wire        cmd_tx_valid,
    output wire        cmd_tx_ready,
    output wire [7:0]  cmd_rx_data,
    output wire        cmd_rx_valid,
    input  wire        cmd_rx_ready,
    output wire        cmd_done,
    output wire        cmd_error,

    // UID client
    input  wire        uid_req_valid,
    output wire        uid_req_ready,
    input  wire [7:0]  uid_req_opcode,
    input  wire [23:0] uid_req_addr,
    input  wire        uid_req_addr_en,
    input  wire [2:0]  uid_req_dummy_bytes,
    input  wire [1:0]  uid_req_data_dir,
    input  wire [8:0]  uid_req_data_len,
    input  wire [7:0]  uid_tx_data,
    input  wire        uid_tx_valid,
    output wire        uid_tx_ready,
    output wire [7:0]  uid_rx_data,
    output wire        uid_rx_valid,
    input  wire        uid_rx_ready,
    output wire        uid_done,
    output wire        uid_error,

    // SPI master transaction interface
    output wire        spi_req_valid,
    input  wire        spi_req_ready,
    output wire [7:0]  spi_req_opcode,
    output wire [23:0] spi_req_addr,
    output wire        spi_req_addr_en,
    output wire [2:0]  spi_req_dummy_bytes,
    output wire [1:0]  spi_req_data_dir,
    output wire [8:0]  spi_req_data_len,
    output wire [7:0]  spi_tx_data,
    output wire        spi_tx_valid,
    input  wire        spi_tx_ready,
    input  wire [7:0]  spi_rx_data,
    input  wire        spi_rx_valid,
    output wire        spi_rx_ready,
    input  wire        spi_done,
    input  wire        spi_error
);

    // TODO: Implement this module according to RTL_INTERFACE_SPEC.md.
    // Keep clk_en synchronous; do not infer gated clocks or FPGA primitives here.

endmodule
