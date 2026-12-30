
`timescale 1ns/1ps

module tb_shakti003_flash_xip;

    reg clk;
    reg rst_n;
    reg clk_en;

    reg req_valid;
    wire req_ready;
    reg [31:0] req_addr;

    wire rsp_valid;
    reg rsp_ready;
    wire [31:0] rsp_data;
    wire [1:0] rsp_code;

    wire spi_req_valid;
    reg spi_req_ready;
    wire [7:0] spi_req_opcode;
    wire [23:0] spi_req_addr;
    wire spi_req_addr_en;
    wire [2:0] spi_req_dummy_bytes;
    wire [1:0] spi_req_data_dir;
    wire [8:0] spi_req_data_len;

    reg [7:0] spi_rx_data;
    reg spi_rx_valid;
    wire spi_rx_ready;

    reg spi_tx_ready;
    wire spi_tx_valid;
    wire [7:0] spi_tx_data;

    reg spi_done;
    reg spi_error;
    reg cache_invalidate;

    integer i;
    integer spi_transactions;
    integer errors;

    // ---------------------------------------------------------
    // DUT
    // ---------------------------------------------------------

    shakti003_flash_xip #(
        .APP_FLASH_OFFSET(24'h10_0000)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .clk_en(clk_en),

        .req_valid(req_valid),
        .req_ready(req_ready),
        .req_addr(req_addr),

        .rsp_valid(rsp_valid),
        .rsp_ready(rsp_ready),
        .rsp_data(rsp_data),
        .rsp_code(rsp_code),

        .spi_req_valid(spi_req_valid),
        .spi_req_ready(spi_req_ready),
        .spi_req_opcode(spi_req_opcode),
        .spi_req_addr(spi_req_addr),
        .spi_req_addr_en(spi_req_addr_en),
        .spi_req_dummy_bytes(spi_req_dummy_bytes),
        .spi_req_data_dir(spi_req_data_dir),
        .spi_req_data_len(spi_req_data_len),

        .spi_rx_data(spi_rx_data),
        .spi_rx_valid(spi_rx_valid),
        .spi_rx_ready(spi_rx_ready),

        .spi_tx_ready(spi_tx_ready),
        .spi_tx_valid(spi_tx_valid),
        .spi_tx_data(spi_tx_data),

        .spi_done(spi_done),
        .spi_error(spi_error),

        .cache_invalidate(cache_invalidate)
    );

    // ---------------------------------------------------------
    // Clock: 100 MHz
    // ---------------------------------------------------------

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // ---------------------------------------------------------
    // Request task
    // ---------------------------------------------------------

    task send_request;
        input [31:0] address;
        begin
            @(negedge clk);
            req_addr  = address;
            req_valid = 1'b1;

            @(posedge clk);

            @(negedge clk);
            req_valid = 1'b0;
        end
    endtask

    // ---------------------------------------------------------
    // SPI read model
    // Sends 16 bytes: 00, 01, 02 ... 0F
    // ---------------------------------------------------------

    task spi_send_line;
        begin
            wait(spi_req_valid == 1'b1);

            // Check SPI command
            if (spi_req_opcode !== 8'h03) begin
                $display("ERROR: Incorrect SPI opcode");
                errors = errors + 1;
            end

            if (spi_req_data_len !== 9'd16) begin
                $display("ERROR: Incorrect SPI data length");
                errors = errors + 1;
            end

            if (spi_req_addr !== 24'h100000) begin
                $display("ERROR: Incorrect SPI line address: %h",
                         spi_req_addr);
                errors = errors + 1;
            end

            spi_transactions = spi_transactions + 1;

            // Accept SPI descriptor
            @(negedge clk);
            spi_req_ready = 1'b1;

            @(posedge clk);

            @(negedge clk);
            spi_req_ready = 1'b0;

            // Send 16 bytes
            for (i = 0; i < 16; i = i + 1) begin

                spi_rx_data  = i;
                spi_rx_valid = 1'b1;

                if (i == 15)
                    spi_done = 1'b1;
                else
                    spi_done = 1'b0;

                @(posedge clk);
                @(negedge clk);

                spi_rx_valid = 1'b0;
                spi_done = 1'b0;
            end
        end
    endtask

    // ---------------------------------------------------------
    // SPI error model
    // ---------------------------------------------------------

    task spi_send_error;
        begin
            wait(spi_req_valid == 1'b1);

            @(negedge clk);
            spi_error = 1'b1;

            @(posedge clk);

            @(negedge clk);
            spi_error = 1'b0;
        end
    endtask

    // ---------------------------------------------------------
    // Check response
    // ---------------------------------------------------------

    task check_response;
        input [31:0] expected_data;
        input [1:0] expected_code;
        input [255:0] test_name;

        begin
            wait(rsp_valid == 1'b1);

            if (rsp_data !== expected_data ||
                rsp_code !== expected_code) begin

                $display("FAIL: %0s", test_name);
                $display("Expected data = %h, code = %b",
                         expected_data, expected_code);
                $display("Actual data   = %h, code = %b",
                         rsp_data, rsp_code);

                errors = errors + 1;
            end
            else begin
                $display("PASS: %0s | Data = %h | Code = %b",
                         test_name, rsp_data, rsp_code);
            end

            // Accept response
            @(negedge clk);
            rsp_ready = 1'b1;

            @(posedge clk);

            @(negedge clk);
            rsp_ready = 1'b0;
        end
    endtask

    // ---------------------------------------------------------
    // Main test sequence
    // ---------------------------------------------------------

    initial begin

        rst_n = 1'b0;
        clk_en = 1'b1;

        req_valid = 1'b0;
        req_addr = 32'd0;
        rsp_ready = 1'b0;

        spi_req_ready = 1'b0;
        spi_rx_data = 8'd0;
        spi_rx_valid = 1'b0;

        spi_tx_ready = 1'b1;
        spi_done = 1'b0;
        spi_error = 1'b0;

        cache_invalidate = 1'b0;

        spi_transactions = 0;
        errors = 0;

        // Reset
        repeat (4) @(posedge clk);

        @(negedge clk);
        rst_n = 1'b1;

        $display("------------------------------------");
        $display(" SHAKTI003 XIP CONTROLLER TESTBENCH ");
        $display("------------------------------------");

        // TEST 1: Cache miss and SPI line fill
        fork
            send_request(32'h9000_0000);
            spi_send_line;
        join

        check_response(
            32'h03020100,
            2'b00,
            "Cache miss and first word read"
        );

        // TEST 2: Cache hit, second word
        send_request(32'h9000_0004);

        check_response(
            32'h07060504,
            2'b00,
            "Cache hit and second word read"
        );

        if (spi_transactions != 1) begin
            $display("FAIL: Cache hit caused another SPI transaction");
            errors = errors + 1;
        end
        else begin
            $display("PASS: Cache hit avoided SPI transaction");
        end

        // TEST 3: Unaligned address
        send_request(32'h9000_0001);

        check_response(
            32'h00000000,
            2'b10,
            "Unaligned address error"
        );

        // TEST 4: SPI error on another cache line
        fork
            send_request(32'h9000_0010);
            spi_send_error;
        join

        check_response(
            32'h00000000,
            2'b10,
            "SPI error response"
        );

        // TEST 5: Response backpressure
        // Hold response ready low and verify response remains stable.
        // First invalidate cache, then perform a new successful fill.
        @(negedge clk);
        cache_invalidate = 1'b1;

        @(posedge clk);
        @(negedge clk);
        cache_invalidate = 1'b0;

        fork
            send_request(32'h9000_0000);
            spi_send_line;
        join

        wait(rsp_valid == 1'b1);

        repeat (3) begin
            @(posedge clk);
            if (rsp_valid !== 1'b1 ||
                rsp_data !== 32'h03020100) begin
                $display("FAIL: Response changed during stall");
                errors = errors + 1;
            end
        end

        $display("PASS: Response held during backpressure");

        @(negedge clk);
        rsp_ready = 1'b1;

        @(posedge clk);

        @(negedge clk);
        rsp_ready = 1'b0;

        // Final report
        $display("------------------------------------");
        $display(" SPI transactions = %0d", spi_transactions);
        $display(" Total errors     = %0d", errors);

        if (errors == 0)
            $display(" ALL TESTS PASSED");
        else
            $display(" TESTBENCH FAILED");

        $display("------------------------------------");

        #20;
        $finish;
    end

    // Simulation timeout
    initial begin
        #100000;
        $display("ERROR: Simulation timeout");
        $finish;
    end

    // Waveform output
    initial begin
        $dumpfile("xip_controller.vcd");
        $dumpvars(0, tb_shakti003_flash_xip);
    end

endmodule
