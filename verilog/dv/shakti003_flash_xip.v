
// -----------------------------------------------------------------------------
// Module : shakti003_flash_xip
// Purpose: Execute-in-place read engine with 16-byte line fills.
// Language: Verilog-2005
// -----------------------------------------------------------------------------

module shakti003_flash_xip #(
    parameter [23:0] APP_FLASH_OFFSET = 24'h10_0000
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    input  wire        req_valid,
    output wire        req_ready,
    input  wire [31:0] req_addr,

    output wire        rsp_valid,
    input  wire        rsp_ready,
    output wire [31:0] rsp_data,
    output wire [1:0]  rsp_code,

    output wire        spi_req_valid,
    input  wire        spi_req_ready,
    output wire [7:0]  spi_req_opcode,
    output wire [23:0] spi_req_addr,
    output wire        spi_req_addr_en,
    output wire [2:0]  spi_req_dummy_bytes,
    output wire [1:0]  spi_req_data_dir,
    output wire [8:0]  spi_req_data_len,

    input  wire [7:0]  spi_rx_data,
    input  wire        spi_rx_valid,
    output wire        spi_rx_ready,

    input  wire        spi_tx_ready,
    output wire        spi_tx_valid,
    output wire [7:0]  spi_tx_data,

    input  wire        spi_done,
    input  wire        spi_error,

    input  wire        cache_invalidate
);

    localparam [31:0] XIP_BASE = 32'h9000_0000;
    localparam [31:0] XIP_LAST = 32'h9000_3FFF;

    localparam [1:0] RESP_OKAY  = 2'b00;
    localparam [1:0] RESP_SLVERR = 2'b10;

    localparam [2:0] ST_IDLE = 3'd0;
    localparam [2:0] ST_REQ  = 3'd1;
    localparam [2:0] ST_RX   = 3'd2;
    localparam [2:0] ST_RESP = 3'd3;

    reg [2:0] state;

    reg [23:0] line_addr_reg;
    reg [1:0]  word_index_reg;

    reg [127:0] line_buffer;
    reg [4:0] byte_count;

    reg [31:0] response_data_reg;
    reg [1:0] response_code_reg;
    reg response_valid_reg;

    reg fill_pulse;
    reg [127:0] fill_data_reg;
    reg [23:0] fill_addr_reg;

    reg [24:0] physical_sum;
    reg [127:0] completed_line;

    wire cache_lookup_valid;
    wire cache_hit;
    wire [31:0] cache_data;

    wire rx_fire;
    wire [127:0] line_with_rx;

    // CPU request/response interface
    assign req_ready = (state == ST_IDLE) && clk_en;

    assign rsp_valid = response_valid_reg;
    assign rsp_data  = response_data_reg;
    assign rsp_code  = response_code_reg;

    // SPI read descriptor
    assign spi_req_valid       = (state == ST_REQ);
    assign spi_req_opcode      = 8'h03;
    assign spi_req_addr        = line_addr_reg;
    assign spi_req_addr_en     = 1'b1;
    assign spi_req_dummy_bytes = 3'd0;
    assign spi_req_data_dir    = 2'b10;
    assign spi_req_data_len    = 9'd16;

    // SPI receive interface
    assign spi_rx_ready = (state == ST_RX) && clk_en;

    // XIP does not transmit payload data
    assign spi_tx_valid = 1'b0;
    assign spi_tx_data  = 8'hFF;

    assign rx_fire = spi_rx_valid && spi_rx_ready;

    // Append incoming byte in ascending Flash address order
    assign line_with_rx = {spi_rx_data, line_buffer[119:0]};

    // CPU address to physical Flash address
    always @* begin
        physical_sum = {1'b0, APP_FLASH_OFFSET} +
                       {1'b0, (req_addr - XIP_BASE)};

        completed_line = line_buffer;

        if (rx_fire)
            completed_line = line_with_rx;
    end

    // Prefetch cache instance
    assign cache_lookup_valid =
        (state == ST_IDLE) && req_valid && req_ready;

    shakti003_flash_prefetch u_prefetch (
        .clk(clk),
        .rst_n(rst_n),
        .clk_en(clk_en),

        .lookup_valid(cache_lookup_valid),
        .lookup_addr(physical_sum[23:0]),
        .lookup_hit(cache_hit),
        .lookup_data(cache_data),

        .fill_valid(fill_pulse),
        .fill_addr(fill_addr_reg),
        .fill_data(fill_data_reg),

        .invalidate(cache_invalidate)
    );

    // Main XIP state machine
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state              <= ST_IDLE;

            line_addr_reg      <= 24'd0;
            word_index_reg     <= 2'd0;

            line_buffer        <= 128'd0;
            byte_count         <= 5'd0;

            response_data_reg  <= 32'd0;
            response_code_reg  <= RESP_OKAY;
            response_valid_reg <= 1'b0;

            fill_pulse         <= 1'b0;
            fill_data_reg      <= 128'd0;
            fill_addr_reg      <= 24'd0;
        end
        else if (clk_en) begin

            fill_pulse <= 1'b0;

            case (state)

                // ---------------------------------------------------------
                // IDLE: Accept CPU request
                // ---------------------------------------------------------
                ST_IDLE: begin
                    response_valid_reg <= 1'b0;

                    if (req_valid && req_ready) begin

                        // Check address range and alignment
                        if ((req_addr < XIP_BASE) ||
                            (req_addr > XIP_LAST) ||
                            (req_addr[1:0] != 2'b00) ||
                            physical_sum[24] ||
                            (physical_sum[23:0] > 24'h3F_FFFF)) begin

                            response_data_reg  <= 32'd0;
                            response_code_reg  <= RESP_SLVERR;
                            response_valid_reg <= 1'b1;
                            state <= ST_RESP;
                        end

                        // Cache hit
                        else if (cache_hit) begin

                            response_data_reg  <= cache_data;
                            response_code_reg  <= RESP_OKAY;
                            response_valid_reg <= 1'b1;
                            state <= ST_RESP;
                        end

                        // Cache miss: Start SPI transaction
                        else begin

                            line_addr_reg <=
                                {physical_sum[23:4], 4'b0000};

                            word_index_reg <= physical_sum[3:2];

                            byte_count <= 5'd0;
                            line_buffer <= 128'd0;

                            state <= ST_REQ;
                        end
                    end
                end

                // ---------------------------------------------------------
                // SPI request
                // ---------------------------------------------------------
                ST_REQ: begin

                    if (spi_error) begin
                        response_data_reg  <= 32'd0;
                        response_code_reg  <= RESP_SLVERR;
                        response_valid_reg <= 1'b1;
                        state <= ST_RESP;
                    end

                    else if (spi_req_valid && spi_req_ready) begin
                        state <= ST_RX;
                    end
                end

                // ---------------------------------------------------------
                // Receive 16 bytes from Flash
                // ---------------------------------------------------------
                ST_RX: begin

                    if (spi_error) begin

                        response_data_reg  <= 32'd0;
                        response_code_reg  <= RESP_SLVERR;
                        response_valid_reg <= 1'b1;
                        state <= ST_RESP;

                    end
                    else begin

                        if (rx_fire) begin
                            line_buffer <= line_with_rx;
                            byte_count <= byte_count + 1'b1;
                        end

                        if (spi_done) begin

                            // Verify that exactly 16 bytes were received
                            if ((byte_count == 5'd15 && rx_fire) ||
                                (byte_count == 5'd16 && !rx_fire)) begin

                                fill_data_reg <= completed_line;
                                fill_addr_reg <= line_addr_reg;
                                fill_pulse <= 1'b1;

                                // Select requested 32-bit word
                                case (word_index_reg)

                                    2'd0:
                                        response_data_reg <=
                                            completed_line[31:0];

                                    2'd1:
                                        response_data_reg <=
                                            completed_line[63:32];

                                    2'd2:
                                        response_data_reg <=
                                            completed_line[95:64];

                                    default:
                                        response_data_reg <=
                                            completed_line[127:96];

                                endcase

                                response_code_reg <= RESP_OKAY;
                                response_valid_reg <= 1'b1;
                                state <= ST_RESP;

                            end
                            else begin

                                response_data_reg  <= 32'd0;
                                response_code_reg  <= RESP_SLVERR;
                                response_valid_reg <= 1'b1;
                                state <= ST_RESP;

                            end
                        end
                    end
                end

                // ---------------------------------------------------------
                // Hold response until CPU accepts it
                // ---------------------------------------------------------
                ST_RESP: begin

                    if (response_valid_reg && rsp_ready) begin
                        response_valid_reg <= 1'b0;
                        state <= ST_IDLE;
                    end
                end

                default: begin
                    state <= ST_IDLE;
                end

            endcase
        end
    end

endmodule
