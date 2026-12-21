# T02 - Program Flash, Boot and Unique ID

**Block:** `shakti003_flash`  
**Target board:** VSDSquadron FPGA Mini (FM), Lattice iCE40UP5K-SG48ITR  
**External Flash:** Winbond W25Q32JVSSIQ, 32 Mbit (4 MiB)  
**Architecture revision:** 1.0  
**RTL interface contract:** [`RTL_INTERFACE_SPEC.md`](RTL_INTERFACE_SPEC.md)  
**Scope:** Sprint Weeks 1-5 (Week 0 setup is tracked separately)

---

## 1. Purpose and scope

T02 provides a memory-mapped interface to the FPGA Mini's onboard SPI Flash. The subsystem must support:

1. Standard SPI Flash reads using command `0x03`.
2. A 16 KiB execute-in-place (XIP) window at `0x9000_0000` with a small prefetch buffer.
3. Booting an application from Flash after FPGA configuration, without rebuilding the bitstream for each application.
4. Software-controlled 4 KiB sector erase and 256-byte page programming through controller registers.
5. Access to the Flash's 64-bit unique ID and read-only status/configuration information.

The implementation uses **one physical SPI master** shared by XIP, program/erase commands, UID and status reads. Only one SPI transaction is active at a time. Multiple CPU read requests may be outstanding and queued while the SPI engine services transactions sequentially.

This README is the T02 architecture baseline. It defines module responsibilities, interfaces, address/register maps, Flash operations, boot flow, verification and the Week 1-5 deliverables. Exact physical pin access and the final Flash partition boundary are hardware validation gates described below.

## 2. Hardware and protocol baseline

| Item | Baseline |
|---|---|
| Flash device | W25Q32JVSSIQ |
| Capacity | 4 MiB = 4,194,304 bytes |
| Address width | 24 bits (`0x000000` to `0x3FFFFF`) |
| SPI mode | Mode 0 for the first implementation (CPOL=0, CPHA=0) |
| SPI width | Standard single-bit SPI (1-1-1); no Quad mode in this sprint |
| Initial SPI clock | 1 MHz target, configurable; increase only after board validation |
| Read command | `0x03` - Read Data |
| Write enable | `0x06` - Write Enable |
| Page program | `0x02` - Page Program, 1-256 bytes |
| Smallest erase | `0x20` - 4 KiB Sector Erase |
| Status read | `0x05` - Read Status Register-1 |
| Unique ID | `0x4B` - Read Unique ID, 4 dummy bytes then 64 bits |
| JEDEC ID | `0x9F` - Read JEDEC ID |

**Terminology correction:** the sprint workbook refers to a "page erase". The W25Q32JV does not provide a 256-byte page-erase command. Its smallest erase operation is a **4 KiB sector erase** (`0x20`). A programmable page is 256 bytes and is the unit used by the Page Program command (`0x02`). T02 will implement the actual device operation: 4 KiB sector erase and 1-256 byte page program.

A Write Enable command is required before every Page Program or erase operation. Status Register-1 bit 0 is WIP/BUSY and bit 1 is WEL. While WIP is set, normal commands are ignored; status-register reads remain available. The controller therefore deasserts chip select after launching a program/erase command and polls status in separate transactions.

## 3. Top-level system architecture

The SHAKTI core has separate instruction and data AXI4-Lite master paths. Both must be able to access the T02 Flash target: instruction fetches use the XIP window, while data accesses can read XIP memory or access the controller registers.

```mermaid
flowchart TD
    CPU[SHAKTI mkeclass CPU]
    IM[Instruction AXI-Lite master]
    DM[Data AXI-Lite master]
    BUS[Extended vsd_bus_min\nAddress decode + arbitration + response-owner tracking]
    ROM[Boot ROM\n0x00001000]
    RAM[SRAM\n0x80000000]
    FLASH[shakti003_flash\nAXI4-Lite slave]
    AXI[AXI frontend\nAR queue + R response queue\nAW/W capture + B response]
    XIP[XIP engine\n16-byte prefetch line]
    REG[Control/status register bank]
    CMD[Command sequencer\nPage program + sector erase]
    UID[UID / ID / status reader]
    SCHED[SPI scheduler\nOne active transaction]
    SPI[SPI master\nCommand/address/dummy/data phases]
    CHIP[W25Q32JV\n4 MiB SPI Flash]

    CPU --> IM
    CPU --> DM
    IM --> BUS
    DM --> BUS
    BUS --> ROM
    BUS --> RAM
    BUS --> FLASH
    FLASH --> AXI
    AXI --> XIP
    AXI --> REG
    REG --> CMD
    REG --> UID
    XIP <--> SCHED
    CMD <--> SCHED
    UID <--> SCHED
    SCHED <--> SPI
    SPI <--> CHIP
```

### 3.1 SoC integration decision

**Decision: Option A - extend the existing `vsd_bus_min`.** Do not replace the CPU or introduce a second interconnect for this sprint.

The supplied FM Kit `vsd_bus_min.v` is a reduced two-master fabric. It currently has one buffered read address per master and one shared active read operation; it has no external Flash slave connection and does not decode `0x9000_0000`. The supplied `vsd_soc_min.v` connects the CPU instruction and data masters to this bus.

T02 integration must:

- Add Flash-window and Flash-register address decoding.
- Add a connection from the bus to the `shakti003_flash` AXI4-Lite slave.
- Arbitrate simultaneous instruction/data requests to the single Flash target.
- Record the source master for every accepted Flash read and route each response to that master.
- Preserve the current ROM, RAM and existing MMIO behaviour.
- Return an error response for unsupported Flash-window writes and unmapped addresses.

The bus response-owner queue is separate from the controller's AXI read queue. The owner queue tells the SoC interconnect which CPU master receives a response; the controller queue preserves the order of requests accepted at the Flash target.

**Outstanding-request limit:** the T02 slave will be designed for up to four outstanding read requests. The current FM Kit CPU/bus path has more restrictive per-master buffering. The SoC integration must preserve at least the existing one-pending-read-per-master behaviour and track owners correctly. Four-entry end-to-end CPU concurrency is only claimed after the `mkeclass` master adapters and the modified fabric are verified to support it. The T02 block itself must be tested with four outstanding requests in its standalone testbench.

The local SoC copy under `verilog/rtl/soc/` is for integration testing only. Keep a clean patch/diff for the `vsd_bus_min.v` and `vsd_soc_min.v` changes under `docs/flash/integration/` so the changes can be applied to the canonical FM Kit source. Coordinate the final merge with VSD because the submission sheet marks the local SoC copy as not collected.

## 4. Address map

The following addresses are frozen by the T02 sprint Address Map sheet.

| Region | Base | End | Size | Access |
|---|---:|---:|---:|---|
| XIP program window | `0x9000_0000` | `0x9000_3FFF` | 16 KiB | Read-only |
| Flash controller registers | `0x0002_0100` | `0x0002_01FF` | 256 B | Read/write as defined below |
| Unique ID and option/status information | `0x0005_0300` | `0x0005_03FF` | 256 B | Read-only data; UID refresh trigger |

The physical Flash has 4 MiB, but the sprint exposes only 16 KiB through the CPU XIP address window. The XIP address is translated to a physical Flash offset:

```text
physical_flash_address = APP_FLASH_OFFSET + (cpu_address - 0x9000_0000)
```

`APP_FLASH_OFFSET` is a build-time constant/parameter shared by the controller, boot-image writer and linker configuration. The proposed default is `0x0010_0000`; see the Flash layout and hardware validation section before programming the physical board.

## 5. Flash layout and boot image placement

### 5.1 Proposed partition for the sprint

| Physical Flash range | Size | Purpose |
|---|---:|---|
| `0x000000-0x0FFFFF` | 1 MiB reserved | FPGA configuration image and board/programmer-reserved area |
| `0x100000-0x103FFF` | 16 KiB | T02 application image exposed through the XIP window |
| `0x104000-0x3FFFFF` | Remaining | Reserved for future data/images; not used by the sprint XIP window |

The 1 MiB reserved region is a conservative proposed partition, not a measured bitstream boundary. **Before using `APP_FLASH_OFFSET=0x0010_0000`, inspect the actual programmed configuration image and confirm its occupied range.** Never erase or program any sector containing the FPGA configuration image or programmer metadata. If the configuration image extends beyond the proposed boundary, move `APP_FLASH_OFFSET` upward and update the boot/programming configuration consistently.

The Week 2 CPU-visible XIP window remains 16 KiB. Therefore, the Week 3 application image visible to the CPU must fit within that window for this sprint. A future sprint can expand the address map if larger XIP images are required.

### 5.2 Boot flow

1. FPGA configuration completes from the board's configuration Flash.
2. The SHAKTI CPU leaves reset and starts at the boot ROM mapped at `0x0000_1000`.
3. The T02-provided boot stub jumps to `0x9000_0000`.
4. The XIP controller translates the CPU address to `APP_FLASH_OFFSET` and supplies instructions through the AXI read path.
5. The application executes in place from Flash. Writable data, BSS and stack reside in SRAM at `0x8000_0000`.
6. The startup code supplied/maintained in coordination with T10 initializes the stack/global pointer, copies `.data` from its Flash load address to SRAM, clears `.bss`, and enters `main()`.

The existing FM Kit demo boot stub currently jumps to RAM at `0x8000_0000`; this must be changed for the T02 boot test. The boot ROM is VSD-owned in the Address Map, with boot code supplied by T02. Do not put boot-ROM storage logic inside `shakti003_flash`.

### 5.3 Host-side application programming

Provide a `program-app` target in `fpga/flash/Makefile` and a host utility (for example `fw/flash/tools/program_flash.py`) that writes the linked application binary to `APP_FLASH_OFFSET` without rebuilding the FPGA bitstream.

The exact host programming transport must be confirmed from the board schematic and programmer implementation. The board includes an onboard USB interface and a 4 MiB SPI Flash, but this README does not assume that the FTDI interface can directly own the Flash bus while the FPGA is configured. Use the validated board programming path, and ensure only one master drives the Flash at a time.

The programming utility must:

- Check the binary size against the 16 KiB XIP limit.
- Check that the target range is inside the application partition.
- Reject any request overlapping the reserved FPGA configuration range.
- Erase only the required 4 KiB sectors.
- Program in chunks that do not cross 256-byte page boundaries.
- Verify the written image by reading it back and comparing a checksum or byte-for-byte content.

Programming the application is distinct from programming the FPGA bitstream. Week 3 acceptance specifically requires power-cycle execution without a bitstream rebuild.

## 6. `shakti003_flash` module architecture

`shakti003_flash` is the T02 top module. It implements the standard 32-bit AXI4-Lite peripheral interface from the Submission Format sheet and connects the following functional blocks.

| Module | File | Responsibility |
|---|---|---|
| Top-level integration | `shakti003_flash.v` | Connects AXI, request paths, scheduler, SPI engine, IRQ and pins |
| AXI frontend | `shakti003_flash_axi.v` | Independently captures AW/W, queues AR requests, generates B/R responses and maintains outstanding count |
| Read router | `shakti003_flash_read_router.v` | Dispatches ordered read requests to XIP or the register bank and returns responses |
| XIP engine | `shakti003_flash_xip.v` | Address translation, cache-hit/miss logic, line-fill requests and 32-bit response data |
| Prefetch buffer | `shakti003_flash_prefetch.v` | One 16-byte aligned line, tag and valid bit |
| FIFO | `shakti003_flash_fifo.v` | Parameterized synchronous FIFO used for read requests/responses or data staging where appropriate |
| Register bank | `shakti003_flash_reg_bank.v` | Implements the control and UID register maps and software-visible status |
| Command sequencer | `shakti003_flash_cmd.v` | Unlock check, Write Enable, sector erase, page program and WIP polling state machine |
| UID/status reader | `shakti003_flash_uid.v` | Reads 64-bit UID, JEDEC ID and status-register snapshots |
| SPI scheduler | `shakti003_flash_scheduler.v` | Selects XIP, command or UID transaction; routes byte streams and completion to the owner |
| SPI master | `shakti003_flash_spi.v` | Generates SCK/CS, shifts MOSI, samples MISO and executes one transaction |
| Week 1 read adapter | `shakti003_flash_read_controller.v` | Standalone `0x03` read client for Week 1 simulation/board smoke tests; later clients use the scheduler directly |
| Memory wrapper | `shakti003_flash_mem.v` | 256-byte page-program staging memory; isolates memory inference for later macro replacement |

Small logic such as IRQ status latching can remain inside the register bank/top module; it does not require a separate RTL file unless integration benefits from it.

### 6.1 Scheduler clients and transaction interface

The scheduler has three clients: XIP, command and UID. Each client presents one stable request descriptor until the scheduler accepts it.

The descriptor contains:

| Field | Width | Meaning |
|---|---:|---|
| `req_valid` / `req_ready` | 1 / 1 | Request handshake |
| `req_opcode` | 8 | SPI instruction byte |
| `req_addr` | 24 | Physical Flash address |
| `req_addr_en` | 1 | Whether a 24-bit address phase is present |
| `req_dummy_bytes` | 3 | Number of dummy bytes after command/address |
| `req_data_dir` | 2 | `00` no payload, `01` transmit, `10` receive |
| `req_data_len` | 9 | Payload bytes, 0-256 |

Payload data uses byte-stream handshakes (`tx_data/tx_valid/tx_ready` and `rx_data/rx_valid/rx_ready`). Completion is returned to the selected client with `txn_done` and `txn_error`. The scheduler remembers the active client until the transaction is complete, so receive bytes cannot be consumed by another requester.

The SPI master handles command, optional address, dummy and payload phases. It asserts CS for one complete transaction and deasserts CS afterward. It does not know whether a transaction is an XIP read, UID read or program command.

### 6.2 Scheduler arbitration policy

- Only one SPI transaction is active at any instant.
- While the Flash is internally busy (WIP=1), only Read Status Register-1 polling is scheduled. XIP and UID requests remain pending.
- A program/erase sequence is controlled by the command sequencer; it issues separate Write Enable, program/erase and status-poll transactions.
- When the Flash is ready, use round-robin arbitration among eligible XIP, command and UID requests. A command sequence already in progress may request its next required phase, but it must not hold CS low during the internal program/erase time.
- Status polling is periodic, not a continuous SPI transfer. Use a configurable poll interval and a timeout counter.
- After a successful program/erase, invalidate the XIP prefetch line before serving further XIP reads. The first implementation may invalidate the entire one-line buffer for every successful modification.

## 7. XIP subsystem

### 7.1 Prefetch/cache organisation

Use one direct-mapped 16-byte line buffer. A line contains four 32-bit words. Store:

- 128 bits of data;
- the aligned physical line tag;
- one valid bit.

For a CPU read address `A` in the XIP window:

```text
xip_offset       = A - 0x9000_0000
physical_address = APP_FLASH_OFFSET + xip_offset
line_address     = physical_address & 0xFFFFF0
byte_offset      = physical_address[3:0]
word_index       = physical_address[3:2]
```

For the sprint's aligned 32-bit access, select the word using `word_index`. The XIP line fill uses one Standard SPI Read Data transaction: opcode `0x03`, 24-bit `line_address`, then 16 received bytes. Standard Read Data has no dummy byte and supports sequential data output.

### 7.2 Request and response capacity

- Accept up to four outstanding read requests at the T02 AXI slave.
- Use a four-entry ordered AR request FIFO and a four-entry R response FIFO (or an equivalent credit-based implementation with identical capacity and ordering guarantees). In the RTL interface specification, the AR/R queues are owned by `shakti003_flash_axi`; the read router dispatches one request at a time, so `shakti003_flash_xip` does not duplicate the four-entry address FIFO.
- Count a request as outstanding from the AR handshake until its R response handshake.
- Preserve acceptance order. AXI4-Lite has no transaction IDs, so do not return read responses out of order.
- Hold `RVALID`, `RDATA` and `RRESP` stable while `RREADY` is low.
- The dispatcher processes queued reads in order. XIP cache hits can be returned without SPI; a cache miss launches a 16-byte line fill and then supplies the requested word.
- Multiple requests to the same 16-byte line reuse the filled line. Requests to different lines cause sequential line fills. The response queue decouples completed data from CPU backpressure.

The request FIFO and response FIFO are distinct: one stores addresses, the other stores completed response data. The SoC bus's response-owner queue is a third, separate structure used only to route returned data to the instruction or data master.

### 7.3 Cache and write policy

- XIP is read-only. Writes to `0x9000_0000-0x9000_3FFF` return `SLVERR`.
- Unmapped addresses return `DECERR`.
- A miss fetches one 16-byte-aligned line using `0x03`.
- A hit returns the requested word from the line buffer.
- Program/erase operations block new line fills while WIP is set.
- On successful modification, invalidate the line buffer. This avoids returning stale prefetched data.
- Requests received while Flash is busy remain queued; they are not completed with stale data.

The standard peripheral port list in the sprint workbook does not include `ARSIZE`; the initial T02 interface therefore returns a 32-bit word for each aligned read. Any subword-load behaviour must be agreed with T01/SoC integration and tested end-to-end. Do not silently add non-standard ports to `shakti003_flash` without VSD agreement.

## 8. Flash controller register map

Base address: `0x0002_0100`. All offsets below are byte offsets from this base. Registers are 32-bit and word-aligned.

| Offset | Register | Access | Description |
|---:|---|---|---|
| `0x00` | `KEY` | W | One-shot software unlock key. Write `0x4653_4C48` (`"FSLH"`) before each destructive command. |
| `0x04` | `CMD` | W | `[0] START`; `[2:1] OP`: `01` = 4 KiB sector erase, `10` = page program. Other values are invalid. |
| `0x08` | `STATUS` | R | `[0] CTRL_BUSY`, `[1] DONE`, `[2] ERROR`, `[3] FLASH_WIP`, `[4] FLASH_WEL`, `[5] BUFFER_READY`. DONE/ERROR are sticky until cleared. |
| `0x0C` | `FLASH_ADDR` | R/W | 24-bit physical Flash byte address; upper 8 bits read as zero. |
| `0x10` | `LENGTH` | R/W | Page-program byte count, 1-256. Sector erase requires no payload. |
| `0x14` | `DATA` | W | Push one 32-bit word into the 256-byte page staging buffer. Writes use word order; `WSTRB=4'b1111` for full words. Pad the final word; `LENGTH` determines valid bytes. |
| `0x18` | `BUFFER_COUNT` | R | Number of staged bytes available (in 4-byte increments). |
| `0x1C` | `INT_ENABLE` | R/W | Enables DONE and ERROR interrupt events. |
| `0x20` | `INT_STATUS` | R/W1C | Sticky event bits: bit 0 command done, bit 1 command error, bit 2 UID done, bit 3 UID error. Write 1 to clear. |
| `0x24` | `ERROR_CODE` | R | Last command error code (invalid key, invalid range, invalid length, page crossing, buffer underrun, WEL failure, timeout, unsupported command). |
| `0x28` | `FLASH_SR1` | R | Latest Status Register-1 snapshot. |
| `0x2C` | `FLASH_SR2` | R | Latest Status Register-2 snapshot. |
| `0x30` | `FLASH_SR3` | R | Latest Status Register-3 snapshot. |

### 8.1 Command programming model

**Page program:**

1. Software writes `FLASH_ADDR` and `LENGTH`.
2. Software writes `ceil(LENGTH/4)` words to `DATA`.
3. Software writes the unlock key to `KEY`.
4. Software writes `START | OP_PAGE_PROGRAM` to `CMD`.
5. Hardware checks key, length, buffer count and page boundary.
6. Hardware sends `0x06` Write Enable, reads SR1 to verify WEL=1, then sends `0x02 + 24-bit address + LENGTH data bytes`.
7. Hardware deasserts CS and polls `0x05` until WIP=0 or timeout.
8. Hardware sets DONE or ERROR, updates status snapshots, invalidates XIP cache after success and raises the enabled interrupt.

A Page Program must not cross a 256-byte page boundary. The controller rejects a request when `(FLASH_ADDR[7:0] + LENGTH) > 256`; it must not allow the Flash's page-wrap behaviour to overwrite earlier bytes in the same page.

**4 KiB sector erase:**

1. Software writes a 4 KiB-aligned `FLASH_ADDR`.
2. Software writes the unlock key.
3. Software writes `START | OP_SECTOR_ERASE` to `CMD`.
4. Hardware sends `0x06`, verifies WEL=1, then sends `0x20 + 24-bit sector address`.
5. Hardware deasserts CS and polls `0x05` until WIP=0 or timeout.
6. Hardware reports completion/error and invalidates XIP cache after success.

The controller must reject unaligned sector erase addresses rather than silently erasing a different sector. The command sequencer must issue a new Write Enable command before every separate program or erase operation because WEL is cleared after a program/erase completes.

### 8.2 Safety and error handling

- Reset state is locked; destructive commands require the one-shot key.
- The controller does not expose arbitrary writes to Flash status/configuration registers in this sprint.
- The controller validates physical address range, erase alignment, page length, page crossing and staging-buffer count before asserting CS.
- A configurable WIP timeout prevents permanent busy lock-up. Report timeout as an error and do not acknowledge success.
- If the Flash reports protection or a program/erase has no effect, software verification/readback must detect the mismatch. Do not automatically clear block-protection/status bits.
- Control-register writes should support the standard AXI write strobes where meaningful. DATA staging writes require full-word strobes for the initial implementation.

## 9. Unique ID and option/status map

Base address: `0x0005_0300`.

The W25Q32JV exposes a factory-programmed, read-only 64-bit unique number. The command is `0x4B`, followed by four dummy bytes, then eight UID bytes. It also exposes a JEDEC ID (`0x9F`) and three 8-bit status/configuration registers (`0x05`, `0x35`, `0x15`). The sprint workbook calls this region "Unique ID and option bytes"; for this Flash device, T02 maps the available status/configuration registers as read-only snapshots. It does **not** write OTP or status-protection bits in this sprint.

| Offset | Register | Access | Description |
|---:|---|---|---|
| `0x00` | `UID_CTRL` | W/R | Write bit 0 = START refresh; read bit 0 = BUSY, bit 1 = VALID, bit 2 = ERROR. |
| `0x04` | `UID_LO` | R | UID bits `[31:0]`. |
| `0x08` | `UID_HI` | R | UID bits `[63:32]`. |
| `0x0C` | `JEDEC_ID` | R | Three-byte manufacturer/type/capacity ID from `0x9F`. |
| `0x10` | `STATUS_REG1` | R | Snapshot from `0x05`; includes WEL and WIP. |
| `0x14` | `STATUS_REG2` | R | Snapshot from `0x35`. |
| `0x18` | `STATUS_REG3` | R | Snapshot from `0x15`. |
| `0x1C` | `UID_STATUS` | R | Valid/error flags and last refresh result. |

Writing START causes the UID block to request the UID, JEDEC ID and status snapshots through the shared scheduler. Software polls BUSY until VALID or ERROR, then reads the values. The register bank returns the last completed snapshot; it must not expose partially received UID data.

## 10. Interrupt behaviour

T02 uses one interrupt output connected to **PLIC source 24**, as specified by the sprint Address Map sheet.

The interrupt is level-sensitive and asserted while an enabled event is pending in `INT_STATUS`. Software clears events by writing 1 to the corresponding `INT_STATUS` bits. Command completion/error and UID completion/error share this interrupt source. Confirm the exact scalar/vector form and polarity expected by the integrated PLIC wrapper; the logical source assignment remains source 24.

## 11. Board pin and clock integration

The supplied FM board guide lists the FPGA configuration-SPI pin assignments as follows:

| FPGA package pin | Guide signal | T02 signal in standard SPI mode |
|---:|---|---|
| 14 | SPI SO | `flash_miso` (Flash DO to FPGA) |
| 17 | SPI SI | `flash_mosi` (FPGA to Flash DI) |
| 15 | SPI SCK | `flash_sck` |
| 16 | SPI SS | `flash_cs_n` |

The guide describes these as `DPIO/CONFIG_SPI` pins. It also describes an integrated 4 MB SPI Flash used for configuration and data storage. These facts do **not**, by themselves, prove that the four configuration pins are available as ordinary fabric I/O after configuration or establish how the onboard programmer shares the bus. This is a required hardware validation before claiming the Week 1 on-board read test is complete.

Recommended logical IO vector convention for the standard T02 `io_in/io_out/io_oeb` port (M=4):

| IO bit | Use | Direction |
|---:|---|---|
| 0 | CS# | Output |
| 1 | SCK | Output |
| 2 | MOSI / SI | Output |
| 3 | MISO / SO | Input |

For the active-low output-enable convention in the sprint sheet, `io_oeb[2:0]=0` when driving CS#/SCK/MOSI and `io_oeb[3]=1` for MISO input. The FPGA wrapper maps these logical signals to physical pins 16, 15, 17 and 14 respectively. Keep FPGA-specific I/O handling and constraints in `fpga/flash/`, not inside `verilog/rtl/flash/`.

The shared `fpga/shakti003_fpga_mini.pcf` must be copied unchanged. Keep T02-specific constraints in a separate board wrapper/constraint file only after the configuration-pin reuse has been confirmed and VSD has approved the method.

The current board-family repository records FM Version 2 (`20250321_J`) as changing the internal ICE clock to 12 MHz and the RGB LED resistors. The supplied user guide is marked REV1; check the serial number on the physical board and verify its pinout before hardware sign-off.

## 12. Reset, clock and RTL coding rules

- One clock input: `clk`.
- Active-low reset: `rst_n`, with synchronous release as required by the sprint rules.
- `clk_en` is an enable; do not create gated clocks.
- Use a parameterized SPI divider; start with a 1 MHz SPI clock target on the nominal 12 MHz FM Version 2 clock.
- On reset, clear internal FIFOs, invalidate the prefetch line, clear command state and deassert CS#. Do not assume the Flash itself was erased/reset by FPGA reset.
- At startup, read SR1 and wait for WIP=0 before accepting non-status Flash operations. A reset may occur while the Flash is completing an earlier program/erase operation.
- Verilog-2005 only. No SystemVerilog constructs.
- Every RTL module name begins with `shakti003_flash_`; the block top is exactly `shakti003_flash`.
- No FPGA primitives inside `verilog/rtl/flash/`. Put FPGA-specific logic in `fpga/flash/`.
- Memories must be isolated in `shakti003_flash_mem` for later SRAM macro substitution.
- No `initial` blocks in synthesizable RTL except memory initialization inside the memory wrapper.
- One module per file; filename matches module name.

## 13. Repository layout and deliverables

```text
shakti003-t02-flash/
├── docs/
│   └── flash/
│       ├── README.md
│       ├── RTL_INTERFACE_SPEC.md
│       ├── TEAM_WORKFLOW.md
│       └── integration/
│           ├── vsd_bus_min.patch
│           └── vsd_soc_min.patch
├── fpga/
│   ├── shakti003_fpga_mini.pcf       # shared copy; do not modify
│   └── flash/
│       ├── shakti003_flash_top.v    # FPGA wrapper / pin mapping
│       ├── Makefile
│       └── reports/
├── fw/
│   └── flash/
│       ├── boot/
│       │   ├── boot.S
│       │   └── boot.mem
│       ├── demo/
│       │   └── main.c
│       └── tools/
│           └── program_flash.py
├── verilog/
│   ├── dv/
│   │   ├── flash_read/
│   │   ├── flash_xip/
│   │   ├── flash_boot/
│   │   ├── flash_prog/
│   │   └── flash_uid/
│   ├── gl/
│   │   └── .gitkeep
│   ├── includes/
│   │   └── includes.rtl.flash
│   ├── rtl/
│   │   ├── flash/
│   │   │   ├── shakti003_flash.v
│   │   │   ├── shakti003_flash_axi.v
│   │   │   ├── shakti003_flash_xip.v
│   │   │   ├── shakti003_flash_prefetch.v
│   │   │   ├── shakti003_flash_fifo.v
│   │   │   ├── shakti003_flash_reg_bank.v
│   │   │   ├── shakti003_flash_cmd.v
│   │   │   ├── shakti003_flash_uid.v
│   │   │   ├── shakti003_flash_scheduler.v
│   │   │   ├── shakti003_flash_spi.v
│   │   │   └── shakti003_flash_mem.v
│   │   └── soc/                      # local FM Kit copy for testing only
│   └── README.md
```

The sprint submission sheet says the local SoC copy in `verilog/rtl/soc/` is for testing and is not collected. Keep the interconnect patch in `docs/flash/integration/` and agree with VSD on how it is merged. The workbook's initial collection list also omits `fpga/`; retain the FPGA wrapper/build material for board testing and confirm its final handoff location with VSD.

Every test folder contains `<test>_tb.v`, a firmware C test where applicable, and a Makefile with `make sim`. Each testbench prints `PASS` or `FAIL` as its last line; `make sim` must exit non-zero on failure.

## 14. Week 1-5 implementation plan

### Week 1 - SPI Flash reader (28 Dec 2026 - 3 Jan 2027)

**Scope**
- Implement the reusable Standard SPI master.
- Implement the Read Data command `0x03` with a 24-bit address and sequential byte reads.
- Add reset, CS#, SCK, MOSI and MISO handling.
- Start with a configurable 1 MHz SPI clock and Mode 0.
- Create a behavioural W25Q32JV model for the testbench.

**Files**
- `verilog/rtl/flash/shakti003_flash_spi.v` — reusable descriptor-driven SPI transaction engine.
- `verilog/rtl/flash/shakti003_flash_read_controller.v` — Week 1 adapter for Read Data (`0x03`).
- `verilog/dv/flash_read/` — behavioural Flash model and self-checking tests (to be added).
- `verilog/includes/includes.rtl.flash.week1` — standalone Week 1 compile list.
- `verilog/includes/includes.rtl.flash` — production T02 source list; retains the generic SPI engine entry.

**Tests**
- Read a known byte pattern from several physical addresses in simulation.
- Verify command/address bit order, byte order, CS# framing and sequential reads.
- Verify no data is accepted before the transaction completes.
- On the board, read a known Flash pattern only after pin reuse and bus ownership are verified.

**Acceptance**
- A known pattern is read correctly from the Flash model in simulation and from the real Flash on the FPGA Mini.

### Week 2 - XIP window and prefetch (4-10 Jan 2027)

**Scope**
- Add the `0x9000_0000-0x9000_3FFF` read-only AXI4-Lite window.
- Implement `APP_FLASH_OFFSET` address translation.
- Add one 16-byte aligned prefetch line with valid/tag and four 32-bit words.
- Add four-entry ordered AR and R queues/credits at the T02 target.
- Implement cache hits, misses, refill, ordered responses and response backpressure.
- Extend `vsd_bus_min` and `vsd_soc_min` to route instruction/data masters to the Flash target.

**Files**
- `verilog/rtl/flash/*.v`
- `verilog/rtl/soc/` local integration copy and `docs/flash/integration/` patch
- `verilog/dv/flash_xip/`

**Tests**
- Read a known 16 KiB application image in simulation.
- Confirm four consecutive word requests can be served from one 16-byte line fill.
- Confirm line miss/refill, address translation, range errors and read-only behaviour.
- Drive up to four outstanding requests directly into the T02 slave and verify response order while randomly stalling `RREADY`.
- Run a small C program from the XIP mapping in simulation.

**Acceptance**
- A C program runs from the 16 KiB Flash mapping in simulation; XIP cache and multiple-outstanding tests pass.

### Week 3 - Boot from Flash (11-17 Jan 2027)

**Scope**
- Change the boot-ROM stub to jump from `0x0000_1000` to `0x9000_0000`.
- Link the demo's code/rodata to the XIP address and writable sections/stack to SRAM.
- Add startup copy/clear support in coordination with T10 (`.data` copy and `.bss` clear).
- Add the host application programming utility and `program-app` Makefile target.
- Use a fixed and verified `APP_FLASH_OFFSET`; do not overlap the FPGA configuration region.

**Files**
- `fw/flash/boot/`
- `fw/flash/tools/`
- `fw/flash/demo/`
- `fpga/flash/Makefile`
- `docs/flash/integration/`

**Tests**
- Simulate CPU reset, boot-ROM fetch and jump to XIP.
- Verify that the boot code fetches the expected application instructions.
- Program the application without rebuilding the bitstream.
- Power-cycle the board and verify the application executes and reports over UART.

**Acceptance**
- After a power cycle, the programmed application runs from Flash with no bitstream rebuild.

### Week 4 - Software erase and page program (18-24 Jan 2027)

**Scope**
- Implement the control register bank at `0x0002_0100`.
- Implement the one-shot software unlock key.
- Implement a 256-byte page staging buffer.
- Implement Write Enable (`0x06`), Page Program (`0x02`), Sector Erase (`0x20`) and Read Status Register-1 (`0x05`).
- Poll WIP after every program/erase and report timeout/errors.
- Invalidate XIP prefetch data after a successful modifying operation.

**Files**
- `verilog/rtl/flash/*.v`
- `verilog/dv/flash_prog/`

**Tests**
- Program 1 byte, a partial page and a full 256-byte page.
- Reject a page-program request that crosses a 256-byte boundary.
- Reject unaligned sector erase and invalid physical addresses.
- Erase one 4 KiB sector and verify all bytes read as `0xFF`.
- Program a page, read it back through XIP where mapped, and compare contents.
- Verify WIP polling, WEL handling, unlock key enforcement, protected/invalid operation error paths and response stability.

**Acceptance**
- Software erases a 4 KiB sector, programs a page and reads the programmed data back correctly.

### Week 5 - Unique ID, status/configuration and sign-off (25-31 Jan 2027)

**Scope**
- Implement UID command `0x4B` with four dummy bytes and 64-bit capture.
- Implement JEDEC ID command `0x9F`.
- Snapshot Status Registers 1-3 using `0x05`, `0x35` and `0x15`.
- Map the values at `0x0005_0300` and document the register table.
- Complete interrupt/status handling and the complete regression.

**Files**
- `verilog/rtl/flash/*.v`
- `verilog/dv/flash_uid/`
- `docs/flash/README.md`

**Tests**
- Verify exact UID command framing and 64-bit byte order in the Flash model.
- Read UID_LO and UID_HI from C and confirm stable values across repeated reads and power cycles.
- Verify JEDEC ID and SR1/SR2/SR3 snapshots.
- Run all Week 1-5 tests and the SoC integration regression.

**Acceptance**
- UID is readable from C, all Flash tests pass, register documentation is complete, and the `final` tag is ready by the sprint deadline.

## 15. Verification strategy

Use a layered test strategy:

| Test level | Scope | Required evidence |
|---|---|---|
| SPI unit test | SPI master and Flash model | Command/address/data waveforms; known-pattern reads |
| XIP unit test | AXI frontend, request queues, prefetch and response logic | Hit/miss tests; four outstanding requests; ordered responses; backpressure |
| Command unit test | Register bank and command sequencer | Unlock, WREN/WEL, page program, sector erase, WIP and timeout tests |
| UID unit test | UID/JEDEC/status reader | Correct dummy cycles, UID byte order and status snapshots |
| SoC simulation | CPU, `vsd_bus_min`, ROM/RAM and Flash target | Boot to XIP and execute a small C test |
| FPGA board test | Physical board and real Flash | Read ID/pattern, program app, power-cycle boot, UART output |

Every testbench must self-check and print `PASS` or `FAIL` as its last line. `make sim` must return a non-zero exit status if any check fails. Record simulation commands, test results and board evidence in this README before tagging each week.

## 16. Critical validation items and assumptions

These items are explicit sign-off gates, not silently assumed facts:

1. **Configuration-pin reuse:** pins 14-17 are labelled `DPIO/CONFIG_SPI` in the supplied REV1 user guide. Verify that the FPGA fabric can drive/sample them after configuration and that the board wiring permits the intended runtime SPI transactions.
2. **Programmer/FPGA bus ownership:** inspect the board schematic and actual board revision to determine how the onboard USB/FTDI programmer connects to the Flash. Ensure the host programmer and FPGA never drive the shared bus simultaneously.
3. **Flash partition boundary:** confirm the actual bitstream/programmer-reserved range before using `APP_FLASH_OFFSET=0x0010_0000`. Move the app offset if necessary; update all software/RTL constants together.
4. **FM board revision:** confirm the board serial number. The public board-family repository lists FM Version 2 (`20250321_J`) with a 12 MHz ICE clock; the supplied user guide is REV1.
5. **SoC/PLIC integration:** verify the PLIC source 24 wiring and whether the integration expects a scalar IRQ or a vector port. Keep the logical source number 24.
6. **CPU read concurrency:** verify the actual `mkeclass` master adapters and updated `vsd_bus_min` before claiming four outstanding requests end-to-end. The T02 slave must independently pass a four-request test.
7. **XIP subword reads:** the standard peripheral port list does not expose ARSIZE. Coordinate with T01/VSD to confirm how byte/halfword loads are represented at the Flash slave.
8. **Collection path:** the sprint submission sheet excludes the local `verilog/rtl/soc/` copy and does not list `fpga/` in its initial collection list. Hand off the interconnect patch and FPGA build assets explicitly to VSD.

Until items 1-3 are verified, simulation architecture can proceed, but do not claim the physical XIP/boot path is hardware-validated and do not run destructive erase/program tests on the onboard Flash.

## 17. Definition of done

T02 is complete when:

- The `shakti003_flash` AXI4-Lite slave passes the complete read/write protocol tests.
- The W25Q32JV Standard SPI read path works in simulation and on hardware.
- The 16 KiB XIP window and 16-byte prefetch buffer work, including ordered outstanding reads and backpressure.
- A C application executes from Flash after power-cycle without rebuilding the FPGA bitstream.
- Software can perform a protected 4 KiB sector erase and 1-256 byte page program, then read back the result.
- The 64-bit UID, JEDEC ID and status/configuration snapshots are readable from C.
- PLIC source 24, error reporting and all regression tests work.
- `includes.rtl.flash`, register tables, test results, build reports and board evidence are committed.
- Weekly tags `week1` through `week5` and final tag `final` are created as required by the sprint submission process.

## 18. References

1. **T02 sprint source of truth:** `Shakti003_internal_sprint_plan.xlsx` - Weekly Plan, Address Map, Submission Format and Breadboard Parts sheets.
2. **Board user guide:** supplied `VSDSquadron FPGA Mini (FM) User Guide`, especially the board feature/pin assignment tables. The supplied copy is marked REV1.
3. **Board revision and schematic repository:** [VSDSquadron_Home](https://github.com/VSDSquadron/VSDSquadron_Home) - includes board descriptions, schematics and board-version notes.
4. **FM Kit source:** [VSDSquadron FM repository](https://github.com/VSDSquadron/VSDSquadron_FM) and the supplied `shakti_vsdfpga` FM Kit sources, especially `fm_kit/rtl/vsd_bus_min.v`, `fm_kit/rtl/vsd_soc_min.v`, `fm_kit/rtl/vsd_shakti_top.v`, `fm_kit/rtl_sources.f` and `fm_kit/docs/IMPLEMENTATION.md`.
5. **Flash datasheet:** [Winbond W25Q32JV datasheet, Revision I (4 May 2021)](https://media.digikey.com/pdf/Data%20Sheets/Winbond%20PDFs/W25Q32JV_RevI_5-4-21.pdf) - command set, status bits, page program, 4 KiB sector erase and 64-bit unique ID.

---

**Architecture owner:** T02  
**Top module:** `shakti003_flash`  
**Current engineering activity:** initial Week 1 SPI engine and read-adapter RTL have been added on `feature/week1-spi-read`. Behavioural Flash modelling, self-checking simulation, waveform review and board-level fabric access remain pending.

---

## Week 1 implementation log — 21 December 2026

### Initial RTL files added

- `verilog/rtl/flash/shakti003_flash_spi.v` — reusable descriptor-driven SPI engine. It supports opcode, optional 24-bit address, optional dummy bytes, TX/RX byte streams, Mode 0 timing, MSB-first shifting, ready/valid backpressure and synchronous `clk_en` pause behaviour.
- `verilog/rtl/flash/shakti003_flash_read_controller.v` — Week 1 read-only adapter. It captures an address and length, then issues W25Q32JV Read Data (`0x03`) with a 24-bit address and RX payload.
- `verilog/includes/includes.rtl.flash.week1` — standalone source list for compiling the Week 1 adapter and SPI engine.

### Verification status

| Check | Status |
|---|---|
| Source files and interfaces aligned to Verilog-2005 T02 conventions | Initial implementation added; compile/lint still required |
| W25Q32JV behavioural model | Pending |
| Self-checking Icarus Verilog testbench | Pending |
| Mode 0 timing and MSB-first waveform review | Pending |
| Backpressure, reset and 1/256-byte boundary tests | Pending |
| Physical FPGA-fabric read of the onboard Flash | Pending; configuration-pin access and bus ownership must be verified first |

The source addition is **not** a Week 1 acceptance sign-off. Do not mark the reader verified until the behavioural model/testbench passes and the hardware read path is demonstrated under the board-validation gates in Section 16. Do not run destructive erase/program operations as part of this read-only milestone.
