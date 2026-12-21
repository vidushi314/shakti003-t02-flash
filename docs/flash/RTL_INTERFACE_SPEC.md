# T02 - RTL Module Interface Specification

**Block:** `shakti003_flash`  
**Architecture baseline:** T02 Flash Architecture v1.0  
**Interface revision:** 1.0  
**Target:** VSDSquadron FPGA Mini (FM), W25Q32JVSSIQ  
**Language:** Verilog-2005  
**Clock/reset:** `clk`, active-low `rst_n`, clock enable `clk_en`

> **Purpose.** This document freezes the module-level contracts for the first implementation. Teammates should implement the listed ports and handshake behaviour without independently changing widths, polarity, protocol, or reset behaviour. Internal implementation may change only if the externally visible contract remains compatible and the integration lead approves the change.

> **Relationship to the architecture README.** `docs/flash/README.md` remains the architectural source of truth for scope, memory map, register map, Flash operations, boot flow and Week 1-5 acceptance. This document is the detailed RTL interface companion.

---

## 1. Global conventions

### 1.1 Naming and coding

- Block top module is exactly `shakti003_flash`.
- Every other T02 module begins with `shakti003_flash_`.
- One module per file; filename must equal module name plus `.v`.
- Verilog-2005 only. Do not use `logic`, `always_ff`, `always_comb`, interfaces, `typedef`, or other SystemVerilog-only constructs.
- No FPGA-specific primitives inside `verilog/rtl/flash/`.
- No gated clocks. Use `clk_en` as a synchronous enable.
- All sequential state updates occur on `posedge clk`.
- Active-low reset is `rst_n`. Internal state is reset when `rst_n == 1'b0`; the SoC wrapper must ensure reset deassertion is synchronous to `clk`.
- When `clk_en == 1'b0`, internal state and handshakes pause. Valid/data outputs that are already asserted must remain stable.
- Unless explicitly stated, signals are active high.

### 1.2 AXI response encodings

| `RESP` | Meaning | Use in T02 |
|---|---|---|
| `2'b00` | OKAY | Successful access |
| `2'b10` | SLVERR | Access reached T02 but operation/address alignment/permission is invalid |
| `2'b11` | DECERR | Address is not implemented by T02 |

`2'b01` is not used.

### 1.3 Ready/valid rule

A transfer occurs only on a rising clock edge where both `VALID` and `READY` are HIGH. A source must hold `VALID` and its associated payload stable until the transfer occurs. A receiver must not consume a payload without the corresponding handshake.

### 1.4 Address constants

```verilog
`define T02_XIP_BASE       32'h9000_0000
`define T02_XIP_END        32'h9000_3FFF
`define T02_CTRL_BASE      32'h0002_0100
`define T02_CTRL_END       32'h0002_01FF
`define T02_UID_BASE       32'h0005_0300
`define T02_UID_END        32'h0005_03FF
```

The physical Flash offset is configured by `APP_FLASH_OFFSET` (default `24'h10_0000` in the baseline architecture). It must be 16-byte aligned and must be confirmed not to overlap the FPGA configuration/programmer-reserved region before board programming.

---

## 2. Top-level module: `shakti003_flash`

**File:** `verilog/rtl/flash/shakti003_flash.v`  
**Role:** T02 integration top. Exposes the sprint-standard AXI4-Lite slave interface, one logical IRQ output and four logical SPI pins.

### 2.1 Exact top-level port declaration

```verilog
module shakti003_flash #(
    parameter [23:0] APP_FLASH_OFFSET = 24'h10_0000,
    parameter integer SPI_HALF_PERIOD_CLKS = 6
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    // AXI4-Lite slave: 32-bit address/data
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

    // One logical interrupt line; SoC integration maps it to PLIC source 24
    output wire [0:0]  irq,

    // Logical SPI IO vector. io_oeb is active-low: 0=drive, 1=input.
    input  wire [3:0]  io_in,
    output wire [3:0]  io_out,
    output wire [3:0]  io_oeb
);
```

### 2.2 Logical IO bit mapping

| Bit | Signal | Direction at FPGA | `io_oeb` when active |
|---:|---|---|---:|
| 0 | `flash_cs_n` | Output | 0 |
| 1 | `flash_sck` | Output | 0 |
| 2 | `flash_mosi` | Output | 0 |
| 3 | `flash_miso` | Input | 1 |

Thus:

```verilog
io_out[0] = flash_cs_n;
io_out[1] = flash_sck;
io_out[2] = flash_mosi;
io_oeb    = 4'b1000;
flash_miso = io_in[3];
```

The logical bit mapping is frozen for RTL. Physical package-pin assignment and post-configuration access to pins 14-17 remain a hardware validation gate; do not create final board constraints until confirmed.

### 2.3 Top-level behaviour

- XIP accesses are read-only.
- Control and UID/status regions use the register bank.
- Unknown addresses return DECERR.
- XIP writes return SLVERR.
- The module provides one IRQ output. `irq[0]` is connected to PLIC source 24 by the SoC integration layer; T02 does not implement the PLIC.
- The module does not reset or erase the external Flash device when `rst_n` is asserted.

---

## 3. AXI frontend: `shakti003_flash_axi`

**File:** `verilog/rtl/flash/shakti003_flash_axi.v`  
**Role:** Implements the external AXI4-Lite slave channels and converts them into internal read/write request-response channels.

### 3.1 Exact port declaration

```verilog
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
```

### 3.2 Write-channel requirements

- AW and W are independent AXI channels and must be captured independently.
- Capture one AW payload and one W payload in holding registers.
- Do not issue `wr_req_valid` until both AW and W have been captured.
- Hold `wr_req_valid`, address, data and strobes stable until `wr_req_ready` is HIGH on a rising edge.
- Accept one write transaction at a time. Do not accept another AW/W pair until the previous B response has been accepted (`s_bvalid && s_bready`). This is an intentional first-version limitation.
- After the internal write response arrives, assert `s_bvalid` and hold `s_bresp` stable until `s_bready`.
- The register bank/write decoder returns the response code. The AXI frontend must not invent success for a failed operation.

### 3.3 Read-channel requirements

- Accept up to **four outstanding read requests total** at the T02 slave.
- Maintain a four-entry ordered AR-address queue and a four-entry ordered R-response queue, or a functionally equivalent implementation.
- Count a request as outstanding from `s_arvalid && s_arready` until `s_rvalid && s_rready`.
- Assert `s_arready` only when `clk_en` is HIGH, the outstanding count is below four, and the AR queue can accept an address.
- Present the oldest address on `rd_req_addr` and hold `rd_req_valid` until `rd_req_ready`.
- Accept downstream responses in request order. The read router in Section 4 processes one request at a time, so no response IDs are required.
- `rd_rsp_ready` must deassert when the response queue cannot accept another response.
- Drive `s_rvalid`, `s_rdata` and `s_rresp` from the response queue head. Hold all three stable while `s_rvalid && !s_rready`.
- Simultaneous AR acceptance and R response consumption must update the outstanding count correctly.

**Important queue ownership decision:** the four-entry AR queue is the XIP/request queue at the AXI boundary for this first implementation. Do not add a second four-entry address FIFO inside `shakti003_flash_xip`; that would duplicate capacity and complicate accounting. `shakti003_flash_xip` processes one dispatched request at a time, while the AXI frontend can accept and queue up to four total outstanding reads.

---

## 4. Read router: `shakti003_flash_read_router`

**File:** `verilog/rtl/flash/shakti003_flash_read_router.v`  
**Role:** Decodes an accepted internal read request and routes it to XIP or the register bank. It handles one dispatched request at a time and preserves request/response order.

### 4.1 Port declaration

```verilog
module shakti003_flash_read_router (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    // Request/response side connected to shakti003_flash_axi
    input  wire        rd_req_valid,
    output wire        rd_req_ready,
    input  wire [31:0] rd_req_addr,
    output wire        rd_rsp_valid,
    input  wire        rd_rsp_ready,
    output wire [31:0] rd_rsp_data,
    output wire [1:0]  rd_rsp_code,

    // XIP request/response client
    output wire        xip_req_valid,
    input  wire        xip_req_ready,
    output wire [31:0] xip_req_addr,
    input  wire        xip_rsp_valid,
    output wire        xip_rsp_ready,
    input  wire [31:0] xip_rsp_data,
    input  wire [1:0]  xip_rsp_code,

    // Register-bank read client
    output wire        reg_rd_req_valid,
    input  wire        reg_rd_req_ready,
    output wire [31:0] reg_rd_req_addr,
    input  wire        reg_rd_rsp_valid,
    output wire        reg_rd_rsp_ready,
    input  wire [31:0] reg_rd_rsp_data,
    input  wire [1:0]  reg_rd_rsp_code
);
```

### 4.2 Behaviour

- Accept a new `rd_req` only when the router is idle and can hold the next response.
- Decode `0x9000_0000-0x9000_3FFF` to XIP.
- Decode `0x0002_0100-0x0002_01FF` and `0x0005_0300-0x0005_03FF` to the register bank.
- Any other address returns DECERR (`2'b11`).
- Hold the selected target request valid and its address stable until target READY.
- After target acceptance, wait for the target response. Do not accept a second request until the previous response has been captured/forwarded.
- Hold `rd_rsp_valid`, data and response stable until `rd_rsp_ready`.
- The router is intentionally single-dispatch at a time. Multiple outstanding requests are stored upstream in `shakti003_flash_axi`.

---

## 5. XIP engine: `shakti003_flash_xip`

**File:** `verilog/rtl/flash/shakti003_flash_xip.v`  
**Role:** Translates CPU XIP reads into physical Flash line fills, checks the one-line prefetch buffer and returns a 32-bit word.

### 5.1 Port declaration

```verilog
module shakti003_flash_xip #(
    parameter [23:0] APP_FLASH_OFFSET = 24'h10_0000
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    // One dispatched CPU read at a time
    input  wire        req_valid,
    output wire        req_ready,
    input  wire [31:0] req_addr,
    output wire        rsp_valid,
    input  wire        rsp_ready,
    output wire [31:0] rsp_data,
    output wire [1:0]  rsp_code,

    // Scheduler client request descriptor
    output wire        spi_req_valid,
    input  wire        spi_req_ready,
    output wire [7:0]  spi_req_opcode,
    output wire [23:0] spi_req_addr,
    output wire        spi_req_addr_en,
    output wire [2:0]  spi_req_dummy_bytes,
    output wire [1:0]  spi_req_data_dir,
    output wire [8:0]  spi_req_data_len,

    // Scheduler receive-byte stream (XIP is receive-only)
    input  wire [7:0]  spi_rx_data,
    input  wire        spi_rx_valid,
    output wire        spi_rx_ready,
    input  wire        spi_tx_ready,
    output wire        spi_tx_valid,
    output wire [7:0]  spi_tx_data,
    input  wire        spi_done,
    input  wire        spi_error,

    // Invalidate after a successful program/erase operation
    input  wire        cache_invalidate
);
```

`spi_tx_*` are included for the common client-bus shape; XIP does not transmit payload bytes. The scheduler/SPI engine generates `8'hFF` dummy MOSI bytes during receive phases. XIP may tie its transmit-valid low and ignore transmit-ready/data.

### 5.2 Behaviour and formats

- Accept aligned 32-bit read addresses only. If `req_addr[1:0] != 2'b00`, return SLVERR (`2'b10`).
- Convert CPU address to physical address:

```text
xip_offset       = req_addr - 0x9000_0000
physical_address = APP_FLASH_OFFSET + xip_offset
line_address     = physical_address & 24'hFFFFF0
```

- Reject a physical address outside `0x000000-0x3FFFFF` with SLVERR.
- Look up the physical address in `shakti003_flash_prefetch`.
- On a hit, return the selected 32-bit word without an SPI transaction.
- On a miss, submit one transaction: opcode `8'h03`, 24-bit `line_address`, address enabled, zero dummy bytes, receive direction, 16 payload bytes.
- Capture the 16 returned bytes in ascending Flash address order. Byte at the lowest address maps to the least-significant byte lane of the 128-bit line (`line_data[7:0]`). Select word `req_addr[3:2]` relative to the aligned line.
- Do not assert response-valid until the line fill has completed successfully.
- On SPI error, return SLVERR and do not mark the line valid.
- Hold response data/code stable until `rsp_valid && rsp_ready`.
- Accept one dispatched request at a time. Additional requests remain in the AXI frontend AR queue.
- The cache is invalidated when `cache_invalidate` is asserted. A new fill must not be marked valid from stale/partial data.

---

## 6. Prefetch buffer: `shakti003_flash_prefetch`

**File:** `verilog/rtl/flash/shakti003_flash_prefetch.v`  
**Role:** One direct-mapped 16-byte line. This is a register-based cache line, not a general-purpose cache hierarchy.

### 6.1 Port declaration

```verilog
module shakti003_flash_prefetch (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         clk_en,

    input  wire         lookup_valid,
    input  wire [23:0]  lookup_addr,
    output wire         lookup_hit,
    output wire [31:0]  lookup_data,

    input  wire         fill_valid,
    input  wire [23:0]  fill_addr,
    input  wire [127:0] fill_data,

    input  wire         invalidate
);
```

### 6.2 Behaviour

- Store one 128-bit line, its 16-byte-aligned physical tag and one valid bit.
- `lookup_hit` is combinational and is true only when `lookup_valid`, the valid bit is set and `lookup_addr[23:4]` matches the stored tag.
- `lookup_data` selects the little-endian 32-bit word using `lookup_addr[3:2]`.
- On `fill_valid` at a rising edge with `clk_en`, store `fill_data`, store `fill_addr[23:4]` and set valid.
- `invalidate` clears valid. Invalidate has priority over fill if both are asserted in the same cycle.
- Reset clears valid. The data/tag registers need not be reset.

---

## 7. Register bank: `shakti003_flash_reg_bank`

**File:** `verilog/rtl/flash/shakti003_flash_reg_bank.v`  
**Role:** Implements the control register map (`0x0002_0100`) and UID/status map (`0x0005_0300`). Handles software unlock, page-buffer writes, interrupt status and launch handshakes to command/UID engines.

### 7.1 Port declaration

```verilog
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
```

### 7.2 Register-bank rules

- Decode only the two register regions. Unknown addresses return DECERR.
- All registers are 32-bit and word-aligned. Unaligned register accesses return SLVERR.
- `KEY` accepts only `32'h4653_4C48`. A valid key arms one destructive command and is consumed when a program/erase command is accepted. Reset clears the unlock state.
- `CMD` write launches only the operation documented in the architecture README: `2'b01` sector erase, `2'b10` page program. Invalid operation encodings return SLVERR.
- Command launch is a valid/ready handshake. Keep its descriptor stable until `cmd_req_ready`.
- `DATA` writes push one 32-bit word into the 64-word page staging buffer. For this version, require `WSTRB == 4'b1111`; partial-word staging writes return SLVERR.
- `LENGTH` is 1-256 for page program. The register bank/command sequencer validates buffer word count and page-boundary crossing before starting the destructive operation.
- Clear the page-buffer word count when a new accepted page-program command consumes the staged data. Do not clear the physical buffer contents; count/valid state determines which words are used.
- UID refresh is launched by a valid/ready handshake from `UID_CTRL.START`. Keep the previous UID snapshot intact until the new full refresh completes.
- `INT_STATUS` is write-one-to-clear. `irq[0]` is asserted while `(INT_STATUS & INT_ENABLE) != 0`.
- `DONE`/`ERROR` status and interrupt event bits are sticky until software clears them, as defined in the architecture README.
- Status-register snapshots are read-only. T02 does not write status/protection/OTP bits in this sprint.

The register offsets, field bit positions, key value and error-code enumeration are defined in `docs/flash/README.md`, Section 8 and Section 9. Do not change those definitions in an implementation branch without approval.

---

## 8. Page staging memory: `shakti003_flash_mem`

**File:** `verilog/rtl/flash/shakti003_flash_mem.v`  
**Role:** Isolates the 256-byte page-program staging memory so VSD can replace the implementation with a technology memory macro if required.

### 8.1 Port declaration

```verilog
module shakti003_flash_mem (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    input  wire        wr_en,
    input  wire [5:0]  wr_addr,
    input  wire [31:0] wr_data,

    input  wire        rd_en,
    input  wire [5:0]  rd_addr,
    output reg  [31:0] rd_data,
    output reg         rd_valid
);
```

### 8.2 Behaviour

- Capacity is 64 words x 32 bits = 256 bytes.
- Synchronous write: on `posedge clk`, when `clk_en && wr_en`, write `wr_data` to `wr_addr`.
- Synchronous one-cycle read: when `clk_en && rd_en`, capture the selected word and assert `rd_valid` for the corresponding returned data cycle.
- `rd_valid` deasserts when no enabled read is accepted.
- Do not reset the memory array. Reset only the read-valid/output control state.
- Byte order is little-endian within each staged 32-bit word: byte 0 is `rd_data[7:0]`, byte 1 is `[15:8]`, byte 2 is `[23:16]`, byte 3 is `[31:24]`.
- The command sequencer must honour the one-cycle read latency when streaming the page payload to SPI.

---

## 9. Command sequencer: `shakti003_flash_cmd`

**File:** `verilog/rtl/flash/shakti003_flash_cmd.v`  
**Role:** Executes software-authorised 4 KiB sector erase and 1-256 byte page program. Handles WREN/WEL validation, WIP polling, timeout and cache invalidation.

### 9.1 Port declaration

```verilog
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
```

### 9.2 Command sequencing contract

**Sector erase** (`cmd_req_op == 2'b01`):

1. Validate 4 KiB alignment (`cmd_req_addr[11:0] == 0`) and physical address range.
2. Request Write Enable (`0x06`).
3. Read SR1 (`0x05`) and require WEL=1.
4. Request Sector Erase (`0x20`) with 24-bit address and no payload.
5. Deassert CS through completion of the SPI transaction; set internal WIP tracking and poll SR1 (`0x05`) in separate transactions.
6. Complete only when WIP=0. Assert `cache_invalidate` for one cycle after successful completion.

**Page program** (`cmd_req_op == 2'b10`):

1. Validate length 1-256, staged byte count, physical address range and no 256-byte page crossing: `{addr[7:0]} + length <= 256`.
2. Request Write Enable (`0x06`).
3. Read SR1 (`0x05`) and require WEL=1.
4. Request Page Program (`0x02`) with 24-bit address and exactly `cmd_req_length` payload bytes, streamed from `shakti003_flash_mem` in ascending address order.
5. Deassert CS and poll SR1 (`0x05`) until WIP=0.
6. Assert `cache_invalidate` for one cycle after successful completion.

Additional rules:

- `cmd_req_ready` is HIGH only when the command sequencer can accept a new command.
- `cmd_busy` remains HIGH from command acceptance until done/error.
- `cmd_done` and `cmd_error` are one-cycle completion pulses; error code remains latched until the next command/reset or is held by the register bank.
- `cmd_lock` is asserted from the WREN phase until the destructive command transaction has completed. This prevents an unrelated client transaction from being scheduled between WREN and the corresponding program/erase command.
- `flash_wip` is asserted while the Flash is known to be internally busy. While it is HIGH, the scheduler must grant only command-client transactions (the command FSM will request status polls).
- `flash_wel` reflects the most recently sampled WEL bit.
- Use a programmable/parameterized timeout. Timeout reports error; never report success while WIP remains set.
- On reset, issue a status read during initialization before allowing non-status requests if the implementation can safely do so. Do not assume FPGA reset resets the Flash chip.

---

## 10. UID/status reader: `shakti003_flash_uid`

**File:** `verilog/rtl/flash/shakti003_flash_uid.v`  
**Role:** Reads the 64-bit unique ID, JEDEC ID and status-register snapshots through the shared SPI scheduler.

### 10.1 Port declaration

```verilog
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
```

### 10.2 Operation sequence

On accepted `uid_req_valid && uid_req_ready`, perform these transactions in order:

1. Unique ID: opcode `0x4B`, four dummy bytes, receive eight bytes.
2. JEDEC ID: opcode `0x9F`, no address/dummy phase, receive three bytes.
3. Status Register-1: opcode `0x05`, receive one byte.
4. Status Register-2: opcode `0x35`, receive one byte.
5. Status Register-3: opcode `0x15`, receive one byte.

- `uid_busy` remains HIGH for the refresh sequence.
- Do not modify the visible snapshot until all required reads complete successfully.
- `uid_valid` becomes HIGH after the first successful complete refresh and remains HIGH until reset; later refreshes atomically replace the snapshot.
- `uid_done` and `uid_error` are one-cycle completion pulses.
- The first UID byte received maps to `uid_data[63:56]`; subsequent bytes fill toward `uid_data[7:0]` (MSB-first serial byte order).
- `jedec_id[23:16]` is the first byte received, then `[15:8]`, then `[7:0]`.
- A failure in any subtransaction sets `uid_error`; the prior complete snapshot remains unchanged.

---

## 11. SPI scheduler: `shakti003_flash_scheduler`

**File:** `verilog/rtl/flash/shakti003_flash_scheduler.v`  
**Role:** Selects one of the XIP, command or UID clients, routes byte streams to/from the SPI master and returns completion to the selected owner.

### 11.1 Exact port declaration

```verilog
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
```

XIP and UID are receive-only clients; their `*_tx_valid` signals are tied LOW and `*_tx_data` are tied to `8'hFF` (ignored). The corresponding `*_tx_ready` signals may be left unconnected by those modules. Command uses both TX and RX streams.

### 11.3 Arbitration rules

- The scheduler accepts a client descriptor only when idle and the selected client performs `req_valid && req_ready`.
- Once accepted, latch the owner and descriptor. Keep that owner selected for the full SPI transaction and route all TX/RX bytes and completion only to that owner.
- If `cmd_lock` is HIGH, grant only the command client. The command engine asserts this from WREN through the corresponding destructive-command transaction.
- If `flash_wip` is HIGH, grant only the command client; the command FSM must request status polling (`0x05`) until WIP clears.
- When neither lock nor WIP is active, arbitrate among currently valid XIP, command and UID requests using round-robin fairness.
- The scheduler does not queue client descriptors. A client must hold its descriptor stable until accepted.
- Only one SPI transaction is active at a time.
- Completion/error is pulsed to the owner after the SPI master completes and deasserts CS#.
- No requester may consume another requester's receive bytes.

---

## 12. SPI master: `shakti003_flash_spi`

**File:** `verilog/rtl/flash/shakti003_flash_spi.v`  
**Role:** Performs one complete W25Q32JV 1-1-1 SPI transaction. It does not implement XIP, register decoding, erase policy or arbitration.

### 12.1 Port declaration

```verilog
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
```

### 12.2 Descriptor encodings

| Field | Encoding | Meaning |
|---|---|---|
| `req_addr_en` | 0 | No address phase |
| `req_addr_en` | 1 | Send 24-bit address, MSB first |
| `req_data_dir` | `2'b00` | No payload |
| `req_data_dir` | `2'b01` | Transmit `req_data_len` bytes from TX stream |
| `req_data_dir` | `2'b10` | Receive `req_data_len` bytes; transmit `8'hFF` during data phase |
| `req_data_dir` | `2'b11` | Invalid descriptor; report `txn_error` |
| `req_data_len` | 0 | Required for no-payload transactions |
| `req_data_len` | 1-256 | Number of payload bytes for TX/RX |

### 12.3 Serial protocol rules

- SPI mode 0: CPOL=0, CPHA=0.
- MSB-first for opcode, address, transmit bytes and receive bytes.
- Idle SCK is LOW. CS# is HIGH when idle and LOW for the complete opcode/address/dummy/data transaction.
- Opcode is always transmitted first; address is transmitted only when `req_addr_en=1`; then send `req_dummy_bytes` dummy bytes; then perform the payload phase.
- During RX payload, transmit `8'hFF` on MOSI while sampling MISO.
- During TX payload, obtain each byte through the TX ready/valid handshake.
- During RX payload, hold `rx_valid` and `rx_data` stable until `rx_ready`. Pause SCK safely if the receiver applies backpressure.
- If a TX byte is not valid, pause before beginning that byte; do not send stale data.
- `txn_done` is a one-cycle pulse after the final byte has completed and CS# has returned HIGH.
- `txn_error` is a one-cycle pulse for invalid descriptors or an internal engine fault. The SPI wires themselves do not provide a protocol-level acknowledgement.
- `SPI_HALF_PERIOD_CLKS` is the number of `clk` cycles per SCK half-period. At a 12 MHz system clock, value 6 gives a nominal 1 MHz SCK.
- When `clk_en=0`, freeze the transaction state and hold output levels. Reset must force CS# HIGH and SCK LOW.

### 12.4 Week 1 read-request adapter: `shakti003_flash_read_controller`

**File:** `verilog/rtl/flash/shakti003_flash_read_controller.v`  
**Role:** A small Week 1 client wrapper for standalone SPI-read simulation and board smoke testing. It is not the production XIP/register decoder or the shared scheduler. Later XIP, command and UID clients use the generic SPI descriptor interface directly through `shakti003_flash_scheduler`.

#### Port declaration

```verilog
module shakti003_flash_read_controller #(
    parameter integer SPI_HALF_PERIOD_CLKS = 6
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clk_en,

    input  wire        req_valid,
    output wire        req_ready,
    input  wire [23:0] req_addr,
    input  wire [8:0]  req_length,

    output wire [7:0]  data_out,
    output wire        data_valid,
    input  wire        data_ready,

    output wire        busy,
    output reg         done,
    output reg         error,

    output wire        flash_cs_n,
    output wire        flash_sck,
    output wire        flash_mosi,
    input  wire        flash_miso
);
```

#### Behaviour

- Accept one read request when `req_valid && req_ready` is sampled on a rising edge with `clk_en=1`.
- Latch the 24-bit address and 9-bit byte count at request acceptance.
- A length of 1-256 bytes is valid. A zero-length or greater-than-256-byte request is accepted and reported with a one-cycle `error` pulse without asserting CS#.
- Issue the generic SPI descriptor `opcode=8'h03`, `addr_en=1`, `dummy_bytes=0`, `data_dir=2'b10`, and `data_len=req_length`.
- Forward the SPI RX stream as `data_out/data_valid`; only consume a byte when `data_valid && data_ready`.
- `done` pulses after the SPI engine has deasserted CS# and reports `txn_done`; `error` pulses on an invalid length or SPI transaction error.
- The adapter uses no transmit payload. The SPI engine drives `8'hFF` on MOSI during the RX payload phase.
- When `clk_en=0`, controller state and handshake progression pause.

---

## 13. FIFO utility: `shakti003_flash_fifo`

**File:** `verilog/rtl/flash/shakti003_flash_fifo.v`  
**Role:** Optional small register-based FIFO helper. It may be used for the four-entry address/response queues if the implementation lead prefers a shared primitive. It is not the 256-byte page staging memory; that memory must use `shakti003_flash_mem`.

### 13.1 Port declaration

```verilog
module shakti003_flash_fifo #(
    parameter integer WIDTH = 32,
    parameter integer DEPTH = 4,
    parameter integer ADDR_WIDTH = 2
)(
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  clk_en,
    input  wire                  wr_en,
    input  wire [WIDTH-1:0]      wr_data,
    output wire                  full,
    input  wire                  rd_en,
    output wire [WIDTH-1:0]      rd_data,
    output wire                  empty,
    output wire [ADDR_WIDTH:0]   count
);
```

### 13.2 Behaviour

- `DEPTH` must be a power of two and `ADDR_WIDTH == log2(DEPTH)`.
- Write accepted only when `wr_en && !full && clk_en`.
- Read accepted only when `rd_en && !empty && clk_en`.
- `rd_data` is show-ahead (head entry) and valid when `empty==0`.
- Support simultaneous read and write.
- Reset clears pointers and count; data storage is not reset.
- For the initial implementation, use a small flop-based queue or verify that synthesis does not infer an unsupported memory primitive. The 256-byte page staging array remains isolated in `shakti003_flash_mem`.

---

## 14. SoC bus integration contract

**Files affected:** local integration copies of `fm_kit/rtl/vsd_bus_min.v` and `fm_kit/rtl/vsd_soc_min.v`.  
**Decision:** extend `vsd_bus_min` (Option A). Do not change the `mkeclass` CPU interface for this sprint.

### 14.1 Existing FM Kit master convention

The supplied FM Kit uses packed two-master vectors:

- Master index 0 = data master (`master_d`).
- Master index 1 = instruction master (`master_i`).
- `awaddr`, `wdata` and `araddr` are packed as 64-bit values, 32 bits per master.
- `wstrb` is packed as 8 bits, four per master.
- `arsize` is packed as 4 bits, two per master.

The current reduced bus permits one pending read per master and has one shared read operation in flight. This integration specification does **not** claim four end-to-end CPU outstanding reads. The T02 AXI slave must pass four-outstanding standalone tests; end-to-end concurrency is limited by the CPU master adapters and bus until those are explicitly expanded and verified.

### 14.2 New Flash target AXI ports on `vsd_bus_min`

Add one 32-bit AXI4-Lite master port group from the bus to `shakti003_flash`:

```verilog
    // Bus-to-T02 Flash AXI master: write address/data/response
    output wire        flash_awvalid,
    output wire [31:0] flash_awaddr,
    input  wire        flash_awready,

    output wire        flash_wvalid,
    output wire [31:0] flash_wdata,
    output wire [3:0]  flash_wstrb,
    input  wire        flash_wready,

    input  wire        flash_bvalid,
    input  wire [1:0]  flash_bresp,
    output wire        flash_bready,

    // Bus-to-T02 Flash AXI master: read address/data/response
    output wire        flash_arvalid,
    output wire [31:0] flash_araddr,
    input  wire        flash_arready,

    input  wire        flash_rvalid,
    input  wire [31:0] flash_rdata,
    input  wire [1:0]  flash_rresp,
    output wire        flash_rready
```

### 14.3 Routing rules

- Decode the three T02 ranges listed in Section 1.4 and route them to the Flash target.
- Validate `arsize == 2'd2` and word alignment before forwarding because the sprint-standard T02 slave interface does not contain `ARSIZE`. Return SLVERR to the requesting CPU master for unsupported subword/unaligned reads.
- Route AW and W independently but preserve their source master. Pair AW and W from the same master before issuing a Flash write.
- Permit one Flash write in flight through the bus in this first integration. Latch its owner until the Flash B response is returned to that master.
- Push the source-master bit into a read-owner FIFO when `flash_arvalid && flash_arready`. Pop it when `flash_rvalid && flash_rready`. Route each read response to the oldest owner.
- Initially allow at most one outstanding Flash read per CPU master (two total) unless the generated master adapters are proven to support more. Do not claim four-outstanding CPU concurrency from the T02 slave test alone.
- Preserve existing ROM, RAM, UART and GPIO address behaviour.
- An unmapped bus address returns DECERR. A write to the XIP window returns SLVERR.

### 14.4 `vsd_soc_min` integration

- Instantiate `shakti003_flash` and connect the `flash_*` AXI group to the new bus ports.
- Connect `clk` and `rst_n` to the SoC clock/reset. Tie `clk_en` HIGH for the initial FM Kit integration unless the SoC later provides a real peripheral clock enable.
- Expose the four logical Flash IO bits from `vsd_soc_min` to the FPGA-specific top wrapper. Do not hard-code unverified package pins inside the portable SoC RTL.
- Route `irq[0]` to the system interrupt integration point assigned to PLIC source 24. The current reduced FM Kit may not yet expose the complete PLIC path; keep the connection explicit and document any integration stub rather than silently discarding the interrupt.

---

## 15. Reset values and error handling

| Item | Reset behaviour |
|---|---|
| AXI read/write queues | Empty |
| Outstanding read count | 0 |
| B/R valid outputs | 0 |
| XIP prefetch valid | 0 |
| SPI CS# | HIGH |
| SPI SCK | LOW |
| SPI state | IDLE |
| Command FSM | IDLE; unlock disarmed |
| UID snapshot valid | 0 |
| Interrupt enable/status | 0 |
| Page staging word count | 0 |
| Flash contents | Unchanged; never reset by FPGA logic |

All error outputs must be deterministic. Invalid descriptors or register operations must not start SPI activity. Errors must not corrupt FIFO accounting or release a response before the relevant handshake.

---

## 16. Module dependency and implementation order

```text
shakti003_flash
├── shakti003_flash_axi
├── shakti003_flash_read_router
├── shakti003_flash_reg_bank
├── shakti003_flash_xip
│   └── shakti003_flash_prefetch
├── shakti003_flash_cmd
│   └── shakti003_flash_mem
├── shakti003_flash_uid
├── shakti003_flash_scheduler
├── shakti003_flash_spi
└── shakti003_flash_fifo  (optional utility)
```

Recommended implementation sequence:

1. `shakti003_flash_spi` plus W25Q32JV behavioural model (Week 1).
2. `shakti003_flash_scheduler` and common client transaction handshake.
3. `shakti003_flash_axi` plus `shakti003_flash_read_router` and XIP read path (Week 2).
4. `shakti003_flash_prefetch` and `shakti003_flash_xip` line fill/cache tests.
5. `shakti003_flash_reg_bank`, `shakti003_flash_cmd` and `shakti003_flash_mem` (Week 4).
6. `shakti003_flash_uid` and complete register/IRQ regression (Week 5).
7. Bus/SoC integration and boot flow in parallel with VSD coordination (Weeks 2-3).

---

## 17. Verification requirements for interface sign-off

Every module owner must provide a self-checking testbench or contribute to its parent-level testbench.

| Module | Minimum interface tests |
|---|---|
| `shakti003_flash_axi` | Independent AW/W arrival; B backpressure; four AR accepted; AR queue full backpressure; R backpressure; stable R payload; simultaneous AR/R handshakes; no overflow/underflow |
| `shakti003_flash_read_router` | XIP/control/UID decode; invalid address DECERR; target backpressure; response held stable; response order |
| `shakti003_flash_xip` | Hit; miss; aligned line address; 16-byte fill; byte/word ordering; SPI error; invalidation; request/response stalls |
| `shakti003_flash_prefetch` | Tag hit/miss; all four word offsets; refill; invalidate priority; reset invalid |
| `shakti003_flash_reg_bank` | All documented offsets; key accepted/rejected/consumed; WSTRB enforcement; DATA count; command/UID start handshake; W1C interrupt |
| `shakti003_flash_mem` | All 64 word locations; synchronous read latency; write/read ordering; reset does not clear data |
| `shakti003_flash_cmd` | WREN/WEL check; 4 KiB erase; 1/partial/256-byte program; page-crossing reject; WIP polling; timeout; cache invalidate |
| `shakti003_flash_uid` | `0x4B` framing; four dummy bytes; 64-bit byte order; `0x9F`; SR1/SR2/SR3; atomic snapshot; error handling |
| `shakti003_flash_scheduler` | Owner routing; command lock; WIP-only polling; round-robin fairness; byte backpressure; completion to correct requester |
| `shakti003_flash_spi` | Mode 0; MSB-first; opcode/address/dummy/data phases; CS framing; TX/RX stalls; descriptor errors; clock divider |
| `vsd_bus_min` integration | Data/instruction owner routing; independent AW/W; read-owner FIFO; unsupported ARSIZE; existing ROM/RAM/MMIO regression |

Every testbench must end with a final `PASS` or `FAIL` line. `make sim` must return non-zero on any failure, per sprint rules.

---

## 18. Interface freeze checklist

Before a teammate starts implementation, confirm that their task includes:

- [ ] Exact module name and filename from this document.
- [ ] Exact port names, directions and widths.
- [ ] Ready/valid acceptance point and payload-stability rule.
- [ ] Reset values and `clk_en` behaviour.
- [ ] Which module owns each FIFO/buffer (no duplicate queues).
- [ ] Error/timeout behaviour.
- [ ] A module-level testbench or integration test plan.

Any proposed port change must be raised to the integration lead first. Update this document and all affected module stubs in one reviewed change before implementation branches diverge.

---

## 19. Open integration gates (not RTL-interface blockers)

These are still to be validated before physical board sign-off:

1. Whether FPGA pins 14-17 can be driven/sampled by fabric after configuration on the actual FM board revision.
2. How the onboard programmer and FPGA share ownership of the configuration Flash bus.
3. The actual configuration-image/programmer-reserved Flash boundary before using `APP_FLASH_OFFSET=0x0010_0000`.
4. The exact scalar/vector and polarity expected for PLIC source 24 by the integrated SoC.
5. Whether the CPU master adapters can support more than one outstanding read per master. The T02 slave's four-request capacity is independently testable regardless.
6. How subword loads are represented, because the sprint-standard T02 port list omits `ARSIZE`; the bus must validate size before forwarding.

Do not claim the physical XIP/program/boot path is validated until these gates have evidence.

---

**End of T02 RTL Module Interface Specification v1.0**
