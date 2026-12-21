// -----------------------------------------------------------------------------
// Module : shakti003_flash_read_controller
// Purpose: Week 1 read-only adapter for the reusable SPI transaction engine.
// Project: SHAKTI T02 - Program Flash, Boot and Unique ID
// Language: Verilog-2005
//
// Converts a simple {address, length} request into the W25Q32JV Read Data
// transaction: opcode 0x03, 24-bit address, no dummy bytes, RX payload.
// This is a Week 1 unit/board smoke-test client, not the production XIP engine.
// Week 2+ XIP, command and UID clients will use the shared scheduler directly.
// -----------------------------------------------------------------------------

module shakti003_flash_read_controller #(
    parameter integer SPI_HALF_PERIOD_CLKS = 6
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    // Simple read request interface
    input  wire        req_valid,
    output wire        req_ready,
    input  wire [23:0] req_addr,
    input  wire [8:0]  req_length,

    // Returned byte stream
    output wire [7:0]  data_out,
    output wire        data_valid,
    input  wire        data_ready,

    // Controller status
    output wire        busy,
    output reg         done,
    output reg         error,

    // Physical SPI interface
    output wire        flash_cs_n,
    output wire        flash_sck,
    output wire        flash_mosi,
    input  wire        flash_miso
);

    localparam [1:0] RC_IDLE  = 2'd0;
    localparam [1:0] RC_ISSUE = 2'd1;
    localparam [1:0] RC_WAIT  = 2'd2;

    reg [1:0] state;
    reg [23:0] addr_reg;
    reg [8:0]  length_reg;

    wire       spi_req_ready;
    wire       spi_tx_ready;
    wire [7:0] spi_rx_data;
    wire       spi_rx_valid;
    wire       spi_txn_done;
    wire       spi_txn_error;

    wire spi_req_valid;

    assign req_ready  = (state == RC_IDLE) && clk_en;
    assign busy       = (state != RC_IDLE);
    assign data_out   = spi_rx_data;
    assign data_valid = spi_rx_valid;
    assign spi_req_valid = (state == RC_ISSUE);

    always @(posedge clk) begin
        if (!rst_n) begin
            state      <= RC_IDLE;
            addr_reg   <= 24'd0;
            length_reg <= 9'd0;
            done       <= 1'b0;
            error      <= 1'b0;
        end else if (clk_en) begin
            done  <= 1'b0;
            error <= 1'b0;

            case (state)
                RC_IDLE: begin
                    if (req_valid && req_ready) begin
                        if ((req_length == 9'd0) ||
                            (req_length > 9'd256)) begin
                            error <= 1'b1;
                        end else begin
                            addr_reg   <= req_addr;
                            length_reg <= req_length;
                            state      <= RC_ISSUE;
                        end
                    end
                end

                RC_ISSUE: begin
                    if (spi_req_valid && spi_req_ready) begin
                        state <= RC_WAIT;
                    end
                end

                RC_WAIT: begin
                    if (spi_txn_error) begin
                        error <= 1'b1;
                        state <= RC_IDLE;
                    end else if (spi_txn_done) begin
                        done  <= 1'b1;
                        state <= RC_IDLE;
                    end
                end

                default: begin
                    state <= RC_IDLE;
                    error <= 1'b1;
                end
            endcase
        end
    end

    // Read Data (03h): command + 24-bit address + RX byte stream.
    shakti003_flash_spi #(
        .SPI_HALF_PERIOD_CLKS(SPI_HALF_PERIOD_CLKS)
    ) spi_master_inst (
        .clk             (clk),
        .rst_n           (rst_n),
        .clk_en          (clk_en),

        .req_valid       (spi_req_valid),
        .req_ready       (spi_req_ready),
        .req_opcode      (8'h03),
        .req_addr        (addr_reg),
        .req_addr_en     (1'b1),
        .req_dummy_bytes (3'd0),
        .req_data_dir    (2'b10),
        .req_data_len    (length_reg),

        // RX transactions transmit 0xFF from the master during data clocks.
        .tx_data         (8'hFF),
        .tx_valid        (1'b0),
        .tx_ready        (spi_tx_ready),

        .rx_data         (spi_rx_data),
        .rx_valid        (spi_rx_valid),
        .rx_ready        (data_ready),

        .txn_done        (spi_txn_done),
        .txn_error       (spi_txn_error),

        .flash_cs_n      (flash_cs_n),
        .flash_sck       (flash_sck),
        .flash_mosi      (flash_mosi),
        .flash_miso      (flash_miso)
    );

endmodule
