// -----------------------------------------------------------------------------
// Module : shakti003_flash_reg_bank
// Purpose: Software-visible Flash control, status, interrupt and UID register bank.
// Project: SHAKTI T02 - Program Flash, Boot and Unique ID
// Contract: docs/flash/RTL_INTERFACE_SPEC.md (Interface revision 1.0)
// Language: Verilog-2005
// NOTE: Interface skeleton only. Implement logic without changing the port
//       contract unless the integration lead approves and updates the spec.
// -----------------------------------------------------------------------------

module shakti003_flash_reg_bank (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    // Register write request/response
    input  wire        wr_req_valid,
    output wire        wr_req_ready,
    input  wire [31:0] wr_req_addr,
    input  wire [31:0] wr_req_data,
    input  wire [3:0]  wr_req_strb,
    output wire        wr_rsp_valid,
    input  wire        wr_rsp_ready,
    output wire [1:0]  wr_rsp_code,

    // Register read request/response
    input  wire        rd_req_valid,
    output wire        rd_req_ready,
    input  wire [31:0] rd_req_addr,
    output wire        rd_rsp_valid,
    input  wire        rd_rsp_ready,
    output wire [31:0] rd_rsp_data,
    output wire [1:0]  rd_rsp_code,

    // Page staging buffer write port
    output wire        buf_wr_en,
    output wire [5:0]  buf_wr_addr,
    output wire [31:0] buf_wr_data,

    // Command sequencer launch/status
    output wire        cmd_req_valid,
    input  wire        cmd_req_ready,
    output wire [1:0]  cmd_req_op,
    output wire [23:0] cmd_req_addr,
    output wire [8:0]  cmd_req_length,
    input  wire        cmd_busy,
    input  wire        cmd_done,
    input  wire        cmd_error,
    input  wire [7:0]  cmd_error_code,
    input  wire        flash_wip,
    input  wire        flash_wel,

    // UID sequencer launch/status/data
    output wire        uid_req_valid,
    input  wire        uid_req_ready,
    input  wire        uid_busy,
    input  wire        uid_valid,
    input  wire        uid_done,
    input  wire        uid_error,
    input  wire [63:0] uid_data,
    input  wire [23:0] jedec_id,
    input  wire [7:0]  uid_sr1,
    input  wire [7:0]  uid_sr2,
    input  wire [7:0]  uid_sr3,

    output wire [0:0]  irq
);

    // TODO: Implement this module according to RTL_INTERFACE_SPEC.md.
    // Keep clk_en synchronous; do not infer gated clocks or FPGA primitives here.

endmodule
