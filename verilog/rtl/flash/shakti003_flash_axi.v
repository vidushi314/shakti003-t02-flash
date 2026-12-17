// -----------------------------------------------------------------------------
// Module : shakti003_flash_axi
// Purpose: AXI4-Lite frontend. Captures independent AW/W channels and queues ordered read requests/responses.
// Project: SHAKTI T02 - Program Flash, Boot and Unique ID
// Contract: docs/flash/RTL_INTERFACE_SPEC.md (Interface revision 1.0)
// Language: Verilog-2005
// NOTE: Interface skeleton only. Implement logic without changing the port
//       contract unless the integration lead approves and updates the spec.
// -----------------------------------------------------------------------------

module shakti003_flash_axi (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    // External AXI4-Lite slave channels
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

    // Internal write request to the register/write decoder
    output wire        wr_req_valid,
    input  wire        wr_req_ready,
    output wire [31:0] wr_req_addr,
    output wire [31:0] wr_req_data,
    output wire [3:0]  wr_req_strb,
    input  wire        wr_rsp_valid,
    output wire        wr_rsp_ready,
    input  wire [1:0]  wr_rsp_code,

    // Internal ordered read request stream
    output wire        rd_req_valid,
    input  wire        rd_req_ready,
    output wire [31:0] rd_req_addr,
    input  wire        rd_rsp_valid,
    output wire        rd_rsp_ready,
    input  wire [31:0] rd_rsp_data,
    input  wire [1:0]  rd_rsp_code
);

    // TODO: Implement this module according to RTL_INTERFACE_SPEC.md.
    // Keep clk_en synchronous; do not infer gated clocks or FPGA primitives here.

endmodule
