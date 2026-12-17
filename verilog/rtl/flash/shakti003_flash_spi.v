// -----------------------------------------------------------------------------
// Module : shakti003_flash_spi
// Purpose: W25Q32JV SPI mode-0 transaction engine (1-1-1, MSB-first).
// Project: SHAKTI T02 - Program Flash, Boot and Unique ID
// Contract: docs/flash/RTL_INTERFACE_SPEC.md (Interface revision 1.0)
// Language: Verilog-2005
// NOTE: Interface skeleton only. Implement logic without changing the port
//       contract unless the integration lead approves and updates the spec.
// -----------------------------------------------------------------------------

module shakti003_flash_spi #(
    parameter integer SPI_HALF_PERIOD_CLKS = 6
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    input  wire        req_valid,
    output wire        req_ready,
    input  wire [7:0]  req_opcode,
    input  wire [23:0] req_addr,
    input  wire        req_addr_en,
    input  wire [2:0]  req_dummy_bytes,
    input  wire [1:0]  req_data_dir,
    input  wire [8:0]  req_data_len,

    input  wire [7:0]  tx_data,
    input  wire        tx_valid,
    output wire        tx_ready,

    output wire [7:0]  rx_data,
    output wire        rx_valid,
    input  wire        rx_ready,

    output wire        txn_done,
    output wire        txn_error,

    output wire        flash_cs_n,
    output wire        flash_sck,
    output wire        flash_mosi,
    input  wire        flash_miso
);

    // TODO: Implement this module according to RTL_INTERFACE_SPEC.md.
    // Keep clk_en synchronous; do not infer gated clocks or FPGA primitives here.

endmodule
