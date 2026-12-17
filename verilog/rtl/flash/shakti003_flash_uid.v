// -----------------------------------------------------------------------------
// Module : shakti003_flash_uid
// Purpose: UID, JEDEC ID and status-register snapshot reader.
// Project: SHAKTI T02 - Program Flash, Boot and Unique ID
// Contract: docs/flash/RTL_INTERFACE_SPEC.md (Interface revision 1.0)
// Language: Verilog-2005
// NOTE: Interface skeleton only. Implement logic without changing the port
//       contract unless the integration lead approves and updates the spec.
// -----------------------------------------------------------------------------

module shakti003_flash_uid (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    input  wire        uid_req_valid,
    output wire        uid_req_ready,

    // Scheduler client transaction descriptor
    output wire        spi_req_valid,
    input  wire        spi_req_ready,
    output wire [7:0]  spi_req_opcode,
    output wire [23:0] spi_req_addr,
    output wire        spi_req_addr_en,
    output wire [2:0]  spi_req_dummy_bytes,
    output wire [1:0]  spi_req_data_dir,
    output wire [8:0]  spi_req_data_len,

    // UID is receive-only; these outputs are tied to zero
    input  wire        spi_tx_ready,
    output wire        spi_tx_valid,
    output wire [7:0]  spi_tx_data,

    // Receive byte stream
    input  wire [7:0]  spi_rx_data,
    input  wire        spi_rx_valid,
    output wire        spi_rx_ready,
    input  wire        spi_done,
    input  wire        spi_error,

    // Stable snapshot to register bank
    output wire        uid_busy,
    output wire        uid_valid,
    output wire        uid_done,
    output wire        uid_error,
    output wire [63:0] uid_data,
    output wire [23:0] jedec_id,
    output wire [7:0]  uid_sr1,
    output wire [7:0]  uid_sr2,
    output wire [7:0]  uid_sr3
);

    // TODO: Implement this module according to RTL_INTERFACE_SPEC.md.
    // Keep clk_en synchronous; do not infer gated clocks or FPGA primitives here.

endmodule
