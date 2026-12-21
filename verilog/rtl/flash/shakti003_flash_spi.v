// -----------------------------------------------------------------------------
// Module : shakti003_flash_spi
// Purpose: Reusable W25Q32JV 1-1-1 SPI transaction engine (Mode 0, MSB-first).
// Project: SHAKTI T02 - Program Flash, Boot and Unique ID
// Contract: docs/flash/RTL_INTERFACE_SPEC.md, Section 12
// Language: Verilog-2005
//
// A request consists of an opcode, optional 24-bit address, optional dummy
// bytes, and an optional byte-stream payload. The engine owns CS#/SCK/MOSI.
// It does not decode XIP/register addresses or arbitrate among clients.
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

    localparam [3:0] ST_IDLE    = 4'd0;
    localparam [3:0] ST_SHIFT   = 4'd1;
    localparam [3:0] ST_WAIT_TX = 4'd2;
    localparam [3:0] ST_HOLD_RX = 4'd3;
    localparam [3:0] ST_FINISH  = 4'd4;
    localparam [3:0] ST_DONE    = 4'd5;

    localparam [1:0] PH_OPCODE  = 2'd0;
    localparam [1:0] PH_ADDRESS = 2'd1;
    localparam [1:0] PH_DUMMY   = 2'd2;
    localparam [1:0] PH_PAYLOAD = 2'd3;

    localparam [1:0] DIR_NONE = 2'b00;
    localparam [1:0] DIR_TX   = 2'b01;
    localparam [1:0] DIR_RX   = 2'b10;

    localparam integer HALF_PERIOD =
        (SPI_HALF_PERIOD_CLKS < 1) ? 1 : SPI_HALF_PERIOD_CLKS;

    reg [3:0] state;
    reg [1:0] phase;

    reg [23:0] addr_reg;
    reg        addr_en_reg;
    reg [1:0]  data_dir_reg;
    reg [8:0]  bytes_remaining;
    reg [2:0]  dummy_remaining;
    reg [1:0]  addr_byte_index;

    reg [7:0] tx_shift;
    reg [7:0] rx_shift;
    reg [7:0] rx_data_reg;
    reg       rx_valid_reg;

    reg [2:0]  bit_count;
    reg [15:0] div_count;
    reg        sck_high;

    reg flash_cs_n_reg;
    reg flash_sck_reg;
    reg flash_mosi_reg;
    reg txn_done_reg;
    reg txn_error_reg;

    assign req_ready  = (state == ST_IDLE) && clk_en;
    assign tx_ready   = (state == ST_WAIT_TX) && clk_en;
    assign rx_data    = rx_data_reg;
    assign rx_valid   = rx_valid_reg;
    assign txn_done   = txn_done_reg;
    assign txn_error  = txn_error_reg;
    assign flash_cs_n = flash_cs_n_reg;
    assign flash_sck  = flash_sck_reg;
    assign flash_mosi = flash_mosi_reg;

    // Enter the payload phase after the optional dummy bytes have completed.
    task start_payload_phase;
    begin
        phase <= PH_PAYLOAD;
        if (data_dir_reg == DIR_NONE) begin
            state <= ST_FINISH;
        end else if (data_dir_reg == DIR_TX) begin
            state <= ST_WAIT_TX;
        end else begin
            // During RX, send 0xFF while sampling MISO.
            tx_shift       <= 8'hFF;
            rx_shift       <= 8'h00;
            bit_count      <= 3'd7;
            flash_mosi_reg <= 1'b1;
            div_count      <= 16'd0;
            sck_high       <= 1'b0;
            state          <= ST_SHIFT;
        end
    end
    endtask

    task start_dummy_or_payload;
    begin
        if (dummy_remaining != 3'd0) begin
            phase          <= PH_DUMMY;
            tx_shift       <= 8'hFF;
            bit_count      <= 3'd7;
            flash_mosi_reg <= 1'b1;
            div_count      <= 16'd0;
            sck_high       <= 1'b0;
            state          <= ST_SHIFT;
        end else begin
            start_payload_phase;
        end
    end
    endtask

    // The project convention requires synchronous active-low reset and clk_en.
    // No internal clock is gated or generated; SCK is an output data signal.
    always @(posedge clk) begin
        if (!rst_n) begin
            state           <= ST_IDLE;
            phase           <= PH_OPCODE;

            addr_reg        <= 24'd0;
            addr_en_reg     <= 1'b0;
            data_dir_reg    <= DIR_NONE;
            bytes_remaining <= 9'd0;
            dummy_remaining <= 3'd0;
            addr_byte_index <= 2'd0;

            tx_shift        <= 8'd0;
            rx_shift        <= 8'd0;
            rx_data_reg     <= 8'd0;
            rx_valid_reg    <= 1'b0;

            bit_count       <= 3'd0;
            div_count       <= 16'd0;
            sck_high        <= 1'b0;

            flash_cs_n_reg  <= 1'b1;
            flash_sck_reg   <= 1'b0;
            flash_mosi_reg  <= 1'b0;
            txn_done_reg    <= 1'b0;
            txn_error_reg   <= 1'b0;
        end else if (clk_en) begin
            txn_done_reg  <= 1'b0;
            txn_error_reg <= 1'b0;

            case (state)
                ST_IDLE: begin
                    flash_cs_n_reg <= 1'b1;
                    flash_sck_reg  <= 1'b0;
                    flash_mosi_reg <= 1'b0;
                    div_count      <= 16'd0;
                    sck_high       <= 1'b0;
                    rx_valid_reg   <= 1'b0;

                    if (req_valid && req_ready) begin
                        // Legal payload lengths are 1..256. No-payload
                        // transactions must specify a zero length.
                        if ((req_data_dir == 2'b11) ||
                            ((req_data_dir == DIR_NONE) &&
                             (req_data_len != 9'd0)) ||
                            ((req_data_dir != DIR_NONE) &&
                             ((req_data_len == 9'd0) ||
                              (req_data_len > 9'd256)))) begin
                            txn_error_reg <= 1'b1;
                        end else begin
                            addr_reg        <= req_addr;
                            addr_en_reg     <= req_addr_en;
                            data_dir_reg    <= req_data_dir;
                            bytes_remaining <= req_data_len;
                            dummy_remaining <= req_dummy_bytes;
                            addr_byte_index <= 2'd0;

                            phase           <= PH_OPCODE;
                            tx_shift        <= req_opcode;
                            bit_count       <= 3'd7;
                            rx_shift        <= 8'd0;
                            rx_valid_reg    <= 1'b0;

                            // Mode 0: SCK idles low; present bit 7 before
                            // the first rising edge.
                            flash_cs_n_reg  <= 1'b0;
                            flash_sck_reg   <= 1'b0;
                            flash_mosi_reg  <= req_opcode[7];
                            div_count       <= 16'd0;
                            sck_high        <= 1'b0;
                            state           <= ST_SHIFT;
                        end
                    end
                end

                ST_SHIFT: begin
                    if (div_count == HALF_PERIOD - 1) begin
                        div_count <= 16'd0;

                        if (!sck_high) begin
                            // SPI Mode 0 leading/rising edge: sample MISO.
                            flash_sck_reg <= 1'b1;
                            sck_high      <= 1'b1;
                            if ((phase == PH_PAYLOAD) &&
                                (data_dir_reg == DIR_RX)) begin
                                rx_shift <= {rx_shift[6:0], flash_miso};
                            end
                        end else begin
                            // SPI Mode 0 trailing/falling edge: advance MOSI
                            // or finish the current byte.
                            flash_sck_reg <= 1'b0;
                            sck_high      <= 1'b0;

                            if (bit_count != 3'd0) begin
                                bit_count <= bit_count - 1'b1;
                                if ((phase == PH_PAYLOAD) &&
                                    (data_dir_reg == DIR_RX)) begin
                                    flash_mosi_reg <= 1'b1;
                                end else begin
                                    tx_shift       <= {tx_shift[6:0], 1'b0};
                                    flash_mosi_reg <= tx_shift[6];
                                end
                            end else begin
                                case (phase)
                                    PH_OPCODE: begin
                                        if (addr_en_reg) begin
                                            phase           <= PH_ADDRESS;
                                            addr_byte_index <= 2'd0;
                                            tx_shift        <= addr_reg[23:16];
                                            bit_count       <= 3'd7;
                                            flash_mosi_reg  <= addr_reg[23];
                                        end else begin
                                            start_dummy_or_payload;
                                        end
                                    end

                                    PH_ADDRESS: begin
                                        case (addr_byte_index)
                                            2'd0: begin
                                                addr_byte_index <= 2'd1;
                                                tx_shift        <= addr_reg[15:8];
                                                bit_count       <= 3'd7;
                                                flash_mosi_reg  <= addr_reg[15];
                                            end
                                            2'd1: begin
                                                addr_byte_index <= 2'd2;
                                                tx_shift        <= addr_reg[7:0];
                                                bit_count       <= 3'd7;
                                                flash_mosi_reg  <= addr_reg[7];
                                            end
                                            default: begin
                                                start_dummy_or_payload;
                                            end
                                        endcase
                                    end

                                    PH_DUMMY: begin
                                        if (dummy_remaining > 3'd1) begin
                                            dummy_remaining <= dummy_remaining - 1'b1;
                                            tx_shift        <= 8'hFF;
                                            bit_count       <= 3'd7;
                                            flash_mosi_reg  <= 1'b1;
                                        end else begin
                                            dummy_remaining <= 3'd0;
                                            start_payload_phase;
                                        end
                                    end

                                    PH_PAYLOAD: begin
                                        if (data_dir_reg == DIR_RX) begin
                                            rx_data_reg  <= rx_shift;
                                            rx_valid_reg <= 1'b1;
                                            state        <= ST_HOLD_RX;
                                        end else if (data_dir_reg == DIR_TX) begin
                                            if (bytes_remaining == 9'd1) begin
                                                bytes_remaining <= 9'd0;
                                                state <= ST_FINISH;
                                            end else begin
                                                bytes_remaining <= bytes_remaining - 1'b1;
                                                state <= ST_WAIT_TX;
                                            end
                                        end else begin
                                            state <= ST_FINISH;
                                        end
                                    end

                                    default: begin
                                        state <= ST_FINISH;
                                    end
                                endcase
                            end
                        end
                    end else begin
                        div_count <= div_count + 1'b1;
                    end
                end

                ST_WAIT_TX: begin
                    // Do not start a transmit byte until the client presents
                    // VALID. tx_ready is asserted in this state only.
                    if (tx_valid && tx_ready) begin
                        tx_shift       <= tx_data;
                        bit_count      <= 3'd7;
                        flash_mosi_reg <= tx_data[7];
                        div_count      <= 16'd0;
                        sck_high       <= 1'b0;
                        state          <= ST_SHIFT;
                    end
                end

                ST_HOLD_RX: begin
                    // Preserve RX data and CS# while the consumer stalls.
                    if (rx_valid_reg && rx_ready) begin
                        rx_valid_reg <= 1'b0;
                        if (bytes_remaining == 9'd1) begin
                            bytes_remaining <= 9'd0;
                            state <= ST_FINISH;
                        end else begin
                            bytes_remaining <= bytes_remaining - 1'b1;
                            tx_shift        <= 8'hFF;
                            rx_shift        <= 8'd0;
                            bit_count       <= 3'd7;
                            flash_mosi_reg  <= 1'b1;
                            div_count       <= 16'd0;
                            sck_high        <= 1'b0;
                            state           <= ST_SHIFT;
                        end
                    end
                end

                ST_FINISH: begin
                    // Deassert CS# only after the last payload byte.
                    flash_cs_n_reg <= 1'b1;
                    flash_sck_reg  <= 1'b0;
                    flash_mosi_reg <= 1'b0;
                    sck_high       <= 1'b0;
                    div_count      <= 16'd0;
                    state          <= ST_DONE;
                end

                ST_DONE: begin
                    // Completion is pulsed after CS# has returned HIGH.
                    txn_done_reg <= 1'b1;
                    state        <= ST_IDLE;
                end

                default: begin
                    state          <= ST_IDLE;
                    flash_cs_n_reg <= 1'b1;
                    flash_sck_reg  <= 1'b0;
                    flash_mosi_reg <= 1'b0;
                    rx_valid_reg   <= 1'b0;
                    txn_error_reg  <= 1'b1;
                end
            endcase
        end
    end

endmodule
