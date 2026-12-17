# T02 – Team Workflow and Responsibilities

**Project:** SHAKTI Processor – Program Flash, Boot and Unique ID  
**Repository:** `shakti003-t02-flash`  
**Repository URL:** https://github.com/vidushi314/shakti003-t02-flash

---

## 1. Project Overview

Team T02 is responsible for developing the Program Flash, Boot and Unique ID subsystem for the SHAKTI processor.

The team will follow a modular development approach, with individual members responsible for assigned modules and a common integration process.

## 2. Team Responsibilities

### Team Lead – Architecture and Integration

- Design the overall subsystem architecture.
- Define module-level input/output interfaces.
- Establish communication protocols and integration requirements.
- Distribute RTL implementation tasks among team members.
- Review submitted RTL implementations.
- Integrate individual modules into the complete subsystem.
- Coordinate verification and FPGA integration.
- Maintain technical documentation.

### Team Members – RTL Development and Verification

- Implement assigned RTL modules according to approved interfaces.
- Develop and maintain relevant testbenches.
- Verify functionality before submitting code.
- Document implementation decisions.
- Submit changes through GitHub Pull Requests.
- Coordinate interface changes with the team lead.

## 3. Repository Organization

| Directory | Purpose |
|---|---|
| `verilog/rtl/flash/` | Flash subsystem RTL |
| `verilog/rtl/soc/` | Local SoC copy for integration testing |
| `verilog/dv/` | Design verification and testbenches |
| `verilog/includes/` | RTL compilation file list |
| `verilog/gl/` | Gate-level synthesis outputs |
| `fpga/flash/` | FPGA integration files |
| `fw/flash/` | Firmware testing |
| `docs/flash/` | Technical documentation |

## 4. Git Collaboration Workflow

All members will work on the common T02 repository.

### Repository Setup

Clone the repository:

```bash
git clone git@github.com:vidushi314/shakti003-t02-flash.git
```

Navigate into the repository:

```bash
cd shakti003-t02-flash
```

### Branch Management

- `main` is reserved for reviewed and integrated code.
- Direct development on `main` is not permitted.
- Each member must create a separate feature branch for their assigned task.

Example:

```bash
git checkout main
git pull origin main
git checkout -b feature/module-name
```

### Development and Submission

After completing assigned work:

```bash
git status
git add <files>
git commit -m "Describe the implemented feature"
git push -u origin feature/module-name
```

Create a Pull Request on GitHub targeting `main`.

The team lead will review the implementation before merging.

### Synchronizing Changes

Before starting new work:

```bash
git checkout main
git pull origin main
```

Update the feature branch:

```bash
git checkout feature/module-name
git merge main
```

Resolve any conflicts before continuing.

## 5. Interface Management

- Module interfaces must be finalized before implementation begins.
- Input/output port definitions must follow the approved architecture.
- Changes to shared interfaces require discussion and approval from the team lead.
- Modules should be independently testable.
- Integration testing must be performed after combining modules.

## 6. Development Sequence

The team will follow an architecture-first, implementation-second approach.

1. System architecture.
2. Module decomposition.
3. Interface definition.
4. Individual RTL implementation.
5. Module-level verification.
6. Subsystem integration.
7. System-level verification.
8. FPGA implementation and validation.

## 7. Code Quality and Collaboration Rules

- Use consistent Verilog coding conventions.
- Avoid modifying files outside assigned responsibilities.
- Maintain meaningful comments and documentation.
- Verify functionality before submitting Pull Requests.
- Keep the `main` branch stable and integration-ready.
- Communicate changes that could affect other modules.

## 8. Final Integration Responsibility

The team lead is responsible for ensuring that individually developed modules integrate correctly into the complete T02 subsystem.

All members are expected to coordinate during integration and verification.
