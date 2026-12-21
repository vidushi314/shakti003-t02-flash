# SHAKTI T02 — Program Flash, Boot and Unique ID

**Repository:** `shakti003-t02-flash`  
**Team:** T02  
**Block top:** `shakti003_flash`  
**Target platform:** VSDSquadron FPGA Mini (FM), Lattice iCE40UP5K-SG48ITR  
**External Flash:** Winbond W25Q32JVSSIQ (32 Mbit / 4 MiB)  
**Scope:** Sprint Weeks 1–5; Week 0 setup is tracked separately  
**Architecture baseline:** v1.0

T02 develops the SPI Flash subsystem for the SHAKTI FM Kit. The subsystem provides a software-visible controller, an execute-in-place (XIP) read window, application boot from external Flash, software-controlled erase/program operations, and access to the Flash device's unique ID and status information.

This file is the **repository landing page**. The detailed technical source of truth is in [`docs/flash/README.md`](docs/flash/README.md), and exact RTL port contracts are in [`docs/flash/RTL_INTERFACE_SPEC.md`](docs/flash/RTL_INTERFACE_SPEC.md).

---

## Current development status — Week 1 bring-up

| Item | Status |
|---|---|
| T02 architecture and frozen RTL interfaces | Documented |
| Reusable descriptor-driven SPI master | Initial RTL implementation added; simulation pending |
| Week 1 `0x03` read-request adapter | Initial RTL implementation added; simulation pending |
| W25Q32JV behavioural model and self-checking testbench | Pending |
| FPGA-fabric access to configuration-SPI pins | Hardware validation gate |
| Physical Flash read through the FPGA fabric | Pending |

The two Week 1 RTL files are initial implementations, not yet simulation-verified or board-validated. Do not treat the Week 1 acceptance criteria as met until the behavioural model/testbench passes and the physical Flash bus ownership and pin-access gates have evidence.

## Project objectives

T02 is responsible for delivering the following capabilities:

1. Read data from the onboard W25Q32JV using standard SPI Read Data command `0x03`.
2. Expose a 16 KiB, read-only XIP window at `0x9000_0000` with a 16-byte aligned prefetch line.
3. Boot and execute an application from Flash after FPGA configuration, without rebuilding the FPGA bitstream for each application update.
4. Provide software-controlled 4 KiB sector erase and 1–256 byte page-program operations through memory-mapped controller registers.
5. Make the 64-bit Flash unique ID, JEDEC ID and read-only status/configuration snapshots available to software.

The controller uses one physical SPI master shared by XIP, command and UID/status clients. Only one physical SPI transaction is active at a time. Requests may queue while the SPI engine services transactions sequentially.

## System architecture

The SHAKTI CPU has separate instruction and data AXI4-Lite master paths. Both must be able to access the Flash target. The existing FM Kit `vsd_bus_min` is extended to decode and route Flash accesses; the CPU core is not replaced.

```mermaid
flowchart TD
    CPU[SHAKTI mkeclass CPU]
    IM[Instruction master]
    DM[Data master]
    BUS[Extended vsd_bus_min\nAddress decode and arbitration]
    ROM[Boot ROM]
    RAM[SRAM]
    FLASH[shakti003_flash\nAXI4-Lite slave]
    AXI[AXI frontend and read router]
    XIP[XIP engine\n16-byte prefetch]
    REG[Control and status registers]
    CMD[Program / sector erase sequencer]
    UID[UID / JEDEC / status reader]
    SCHED[SPI scheduler]
    SPI[SPI master]
    CHIP[W25Q32JV SPI Flash]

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

### Main design decisions

| Area | Baseline decision |
|---|---|
| SoC integration | Extend existing `vsd_bus_min`; preserve the CPU and current ROM/RAM/MMIO behaviour |
| T02 interface | 32-bit AXI4-Lite slave, one logical IRQ output |
| Outstanding reads | T02 slave target: up to four outstanding read requests, returned in acceptance order |
| XIP prefetch | One 16-byte aligned line containing four 32-bit words |
| Flash SPI | Standard single-bit SPI (1-1-1), Mode 0 initial target; one shared SPI engine |
| Read command | `0x03` Read Data |
| Program command | `0x02` Page Program; maximum 256 bytes and must not cross a page boundary |
| Erase command | `0x20` 4 KiB Sector Erase |
| Busy handling | Poll Status Register-1 (`0x05`) between separate SPI transactions; keep XIP reads pending while WIP is set |
| Unique ID | `0x4B`, four dummy bytes, followed by 64 UID bits |
| Interrupt | Logical T02 interrupt mapped to PLIC source 24 by SoC integration |

**Terminology:** the sprint workbook uses the phrase “page erase”. The W25Q32JV's smallest erase operation is a **4 KiB sector erase**. A page is 256 bytes and is the page-program unit.

## Address map

The following regions are assigned to T02 by the sprint Address Map sheet.

| Function | Base address | End address | Size | Access |
|---|---:|---:|---:|---|
| XIP program window | `0x9000_0000` | `0x9000_3FFF` | 16 KiB | Read-only |
| Flash controller registers | `0x0002_0100` | `0x0002_01FF` | 256 B | Read/write as defined in the architecture |
| Unique ID and option/status information | `0x0005_0300` | `0x0005_03FF` | 256 B | Primarily read-only; UID refresh trigger |

The CPU-visible XIP address is translated to a physical Flash address using:

```text
physical_flash_address = APP_FLASH_OFFSET + (cpu_address - 0x9000_0000)
```

The architecture currently proposes `APP_FLASH_OFFSET = 0x0010_0000`. This is a **provisional partition boundary**, not a verified location. Confirm the actual FPGA configuration image and programmer-reserved range before programming or erasing the physical Flash.

## RTL module inventory

All T02 synthesizable RTL belongs under `verilog/rtl/flash/`. Each module is in its own Verilog-2005 source file.

| Module | File | Responsibility |
|---|---|---|
| `shakti003_flash` | `shakti003_flash.v` | Top-level T02 integration, AXI and logical IO |
| `shakti003_flash_axi` | `shakti003_flash_axi.v` | AXI4-Lite channel capture, outstanding-read accounting and responses |
| `shakti003_flash_read_router` | `shakti003_flash_read_router.v` | Routes internal reads to XIP or register bank |
| `shakti003_flash_xip` | `shakti003_flash_xip.v` | XIP address translation, hit/miss control and line fills |
| `shakti003_flash_prefetch` | `shakti003_flash_prefetch.v` | One 16-byte aligned prefetch line, tag and valid bit |
| `shakti003_flash_fifo` | `shakti003_flash_fifo.v` | Reusable synchronous FIFO |
| `shakti003_flash_reg_bank` | `shakti003_flash_reg_bank.v` | Control, status, interrupt and UID register maps |
| `shakti003_flash_cmd` | `shakti003_flash_cmd.v` | Unlock, Write Enable, page program, sector erase and WIP polling |
| `shakti003_flash_uid` | `shakti003_flash_uid.v` | UID, JEDEC ID and status-register reads |
| `shakti003_flash_scheduler` | `shakti003_flash_scheduler.v` | Selects XIP, command or UID transactions and routes streams/completion |
| `shakti003_flash_spi` | `shakti003_flash_spi.v` | SPI SCK/CS/MOSI/MISO transaction engine |
| `shakti003_flash_read_controller` | `shakti003_flash_read_controller.v` | Week 1 standalone Read Data (`0x03`) request adapter |
| `shakti003_flash_mem` | `shakti003_flash_mem.v` | Page-program staging memory wrapper |

The SPI master and Week 1 read-request adapter now have initial RTL implementations. The remaining skeleton files still define module boundaries and ports only. The Week 1 SPI/read RTL has not yet passed simulation or board validation. See the interface specification before implementing or changing a module.

## Repository layout

```text
.
├── README.md
├── docs/
│   └── flash/
│       ├── README.md                  # Detailed architecture and Week 1–5 plan
│       ├── RTL_INTERFACE_SPEC.md      # Exact module ports and handshake contracts
│       └── TEAM_WORKFLOW.md           # Team branching and review workflow
├── fpga/
│   ├── flash/                         # T02 FPGA wrapper/build assets (as developed)
│   └── shakti003_fpga_mini.pcf        # Shared board pin file; do not edit
├── fw/
│   └── flash/
│       ├── boot/                      # Boot stub / boot support
│       ├── demo/                      # XIP demo application(s)
│       └── tools/                     # Flash application programming utility
├── verilog/
│   ├── dv/
│   │   ├── flash_read/                # Week 1 SPI read tests
│   │   ├── flash_xip/                 # Week 2 XIP tests
│   │   ├── flash_prog/                # Week 4 program/erase tests
│   │   └── flash_uid/                 # Week 5 UID/status tests
│   ├── includes/
│   │   └── includes.rtl.flash         # T02 RTL compilation list
│   ├── rtl/
│   │   ├── flash/                    # T02 RTL modules
│   │   └── soc/                      # Local SoC integration copy for testing only
│   └── gl/                            # Empty until gate-level netlist delivery
└── fpga/flash/                        # Board-specific top, Makefile and reports
```

The exact submission/collection paths are governed by the sprint Submission Format sheet. In particular, the local `verilog/rtl/soc/` copy is for testing and must not be treated as a replacement for the canonical FM Kit source. Keep the `vsd_bus_min` / `vsd_soc_min` integration patch documented for handoff to VSD.

## Weekly implementation plan

| Week | Dates | Main deliverable | Acceptance target |
|---|---|---|---|
| **Week 1** | 28 Dec 2026 – 3 Jan 2027 | SPI master and `0x03` Flash reader; behavioural W25Q32JV test model | Correct known-pattern reads in simulation and on the board after hardware pin access is verified |
| **Week 2** | 4–10 Jan 2027 | 16 KiB AXI4-Lite XIP window and 16-byte prefetch; SoC bus integration | C program runs from Flash in simulation; hit/miss, ordering and backpressure tests pass |
| **Week 3** | 11–17 Jan 2027 | Boot ROM jump to XIP; application image writer/programming utility | After a power cycle, application runs without rebuilding the FPGA bitstream |
| **Week 4** | 18–24 Jan 2027 | Unlock key, status, 4 KiB sector erase and page program registers | Software erases a sector, programs a page and reads the data back |
| **Week 5** | 25–31 Jan 2027 | 64-bit UID, JEDEC ID, status/configuration snapshots, docs and regression | UID readable from C; all Flash tests pass; final tag ready |

Week 0 tool installation, repository setup and baseline FM Kit demonstration are tracked separately from the Week 1–5 architecture work.

## Development and verification rules

### RTL coding rules

- Use **Verilog-2005 only**. Do not use SystemVerilog constructs.
- The top module must be named exactly `shakti003_flash`.
- Every other T02 RTL module name must begin with `shakti003_flash_`.
- Use one module per file; filename must match the module name.
- Use `clk` as the clock, active-low `rst_n` for reset and `clk_en` as a synchronous clock enable.
- Do not create gated clocks.
- Do not instantiate FPGA-specific primitives inside `verilog/rtl/flash/`; place technology-specific wrappers in the FPGA integration layer.
- Keep memory arrays behind the `shakti003_flash_mem` wrapper.
- No `initial` blocks in synthesizable RTL, except permitted memory initialization inside the memory wrapper.
- Preserve the ports and handshake semantics in [`RTL_INTERFACE_SPEC.md`](docs/flash/RTL_INTERFACE_SPEC.md). Discuss interface changes with the integration lead before changing them.

### Verification rules

- Add self-checking testbenches under the appropriate `verilog/dv/` subdirectory.
- Each testbench must print `PASS` or `FAIL` as its final line.
- `make sim` for each test must return a non-zero exit code on failure.
- Verify command/address bit ordering, SPI framing, byte ordering, AXI ready/valid stability, response ordering, reset behaviour, timeouts and error cases.
- Record simulation results and board evidence in `docs/flash/README.md` as each weekly milestone is completed.

### Team workflow

1. Start from the latest `main` branch.
2. Create a focused feature branch, e.g. `feature/spi-master`, `feature/xip-engine` or `feature/flash-command`.
3. Work primarily within the files assigned to your module/work package.
4. Run the relevant simulation and basic lint/compile checks before pushing.
5. Open a pull request into `main`; include test evidence and a concise summary.
6. The integration lead reviews interface compatibility and integration impact before merging.
7. Do not directly develop on `main` or independently change shared interfaces.

See [`docs/flash/TEAM_WORKFLOW.md`](docs/flash/TEAM_WORKFLOW.md) for the team's detailed Git workflow.

## Hardware validation gates

The architecture and simulation work can proceed, but these points must be verified before destructive or full board-level Flash tests:

1. **Flash pin reuse:** the supplied REV1 board guide labels FPGA pins 14–17 as configuration SPI signals. Confirm that the FPGA fabric can control/sample them after configuration and verify the board wiring for the actual board revision.
2. **Programmer/FPGA ownership:** confirm how the onboard USB/FTDI programming path connects to the Flash. Ensure the host programmer and FPGA never drive the shared SPI bus simultaneously.
3. **Flash partition boundary:** verify the actual configuration image and programmer-reserved range before adopting `APP_FLASH_OFFSET = 0x0010_0000`. Never erase or program configuration data or programmer metadata.
4. **Board revision and clock:** record the board revision/serial and confirm the actual clock frequency before final timing constraints.
5. **SoC/PLIC integration:** confirm PLIC source 24 wiring and the IRQ port width/polarity expected by the integrated design.
6. **CPU-side outstanding reads:** verify the actual `mkeclass` masters and modified bus fabric before claiming four outstanding reads end-to-end. The standalone T02 slave must independently pass its four-outstanding-request test.
7. **Subword loads:** coordinate CPU byte/halfword load behaviour with the SoC integration because the sprint-standard peripheral interface does not expose `ARSIZE`.

Do not run physical erase/program tests until the Flash pin ownership and protected partition boundary have been confirmed.

## Source-of-truth documents

| Document | Use |
|---|---|
| [`docs/flash/README.md`](docs/flash/README.md) | Detailed architecture, protocol commands, register map, boot layout, verification plan and Week 1–5 acceptance |
| [`docs/flash/RTL_INTERFACE_SPEC.md`](docs/flash/RTL_INTERFACE_SPEC.md) | Exact module port lists, signal widths, handshakes, reset behaviour and integration contract |
| [`docs/flash/TEAM_WORKFLOW.md`](docs/flash/TEAM_WORKFLOW.md) | Branching, pull requests and team collaboration rules |
| T02 sprint workbook | Frozen sprint scope, address map, weekly milestones and submission format |
| VSDSquadron FPGA Mini user guide / official board repository | Board pins, revision and hardware details; verify against the actual board |

## Project status

- [x] T02 architecture baseline documented.
- [x] RTL module hierarchy and interface contracts documented.
- [x] Verilog-2005 interface skeleton prepared.
- [ ] Week 1 SPI reader implemented and verified.
- [ ] Week 2 XIP and SoC routing implemented and verified.
- [ ] Week 3 Flash boot demonstrated after power cycle.
- [ ] Week 4 software erase/program verified.
- [ ] Week 5 UID/status access and full regression completed.
- [ ] Hardware validation gates closed and final sprint evidence committed.

**The architecture and module interfaces are the agreed starting baseline. Functional implementation and hardware validation remain to be completed.**
