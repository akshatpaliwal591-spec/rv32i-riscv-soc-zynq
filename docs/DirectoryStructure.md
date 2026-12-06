# Directory Structure Reference

## Root Directory: `Proccesor/`

```
c:\Users\paliw\Desktop\RiscV\Proccesor\
│
├── [RTL Source Files — CPU Core]
│   ├── instruction_fetch_unit.v
│   ├── INSTRUCTION_MEMORY.v
│   ├── pipeline_regs.v
│   ├── control_unit.v
│   ├── register_file.v
│   ├── imm_gen.v
│   ├── alu.v
│   ├── forwarding_unit.v
│   ├── hazard_detection.v
│   ├── csr_file.v
│   └── top_riscv.v
│
├── [RTL Source Files — SoC / Peripherals]
│   ├── axi_lite_master.v
│   ├── axi_lite_interconnect.v
│   ├── axi_lite_sram.v
│   ├── uart_tx.v
│   ├── gpio.v
│   └── top_soc.v
│
├── [Legacy / Unused RTL]
│   ├── data_memory.v        ← superseded by axi_lite_sram.v
│   ├── data_path.v          ← early prototype; not in build
│   └── top_tb.v             ← old top-level testbench; superseded by tb_top.sv
│
├── [Testbench]
│   └── testbench/
│       └── tb_top.sv
│
├── [Test Program]
│   └── instruction.hex
│
├── [Build & Run]
│   └── compile_and_run.bat
│
├── [Simulation Artifacts]
│   ├── simv                 ← compiled simulation binary (iverilog output)
│   ├── simv_test            ← alternative simulation binary (older build)
│   └── processor_sim.vcd   ← waveform file (GTKWave compatible)
│
├── [Documentation]
│   ├── README.md
│   └── docs/
│       ├── Architecture.md
│       ├── Pipeline.md
│       ├── Modules.md
│       ├── Hazards.md
│       ├── InstructionSet.md
│       ├── Verification.md
│       ├── DirectoryStructure.md   ← this file
│       ├── Performance.md
│       └── FutureWork.md
│
├── [Change Logs by Phase]
│   ├── phase2_changes/
│   ├── phase3_changes/
│   ├── phase4_changes/
│   └── phase5_changes/
│       ├── CHANGELOG.md
│       └── walkthrough.md
│
├── [Optional / Development Tools]
│   ├── programs/            ← GCC cross-compile workspace (optional C programs)
│   ├── tools/               ← auxiliary scripts
│   ├── gen_hex.py           ← Python script to assist hand-assembly of instruction.hex
│   └── fork                 ← utility / fork script (purpose: auxiliary tooling)
```

---

## File-by-File Description

### RTL Source — CPU Core

| File | Module | Lines | Description |
|------|--------|-------|-------------|
| `instruction_fetch_unit.v` | `instruction_fetch_unit` | 23 | Program Counter register. Stall/branch/reset control. |
| `INSTRUCTION_MEMORY.v` | `instruction_memory` | 25 | 1 KB byte-addressable ROM. Loads `instruction.hex` via `$readmemh`. Little-endian assembly. |
| `pipeline_regs.v` | `if_id_reg`, `id_ex_reg`, `ex_mem_reg`, `mem_wb_reg` | 326 | All four pipeline registers in one file. Each has flush/stall control and complete field sets. |
| `control_unit.v` | `control_unit` | 170 | Combinational opcode decoder. Produces all control signals. Phase 5: adds Zicsr/MRET/ECALL decode. |
| `register_file.v` | `register_file` | 37 | 32 × 32-bit integer register file. x0 hardwired to 0. Includes WB→ID combinational bypass. |
| `imm_gen.v` | `imm_gen` | 36 | Sign-extends immediate for all 5 RISC-V format types (I, S, B, U, J). |
| `alu.v` | `alu` | 149 | 32-bit ALU. Implements ~24 operations via a 6-bit custom opcode. Includes both register and immediate variants. |
| `forwarding_unit.v` | `forwarding_unit` | 37 | Combinational forwarding selector. Generates 2-bit `forward_a` and `forward_b` for EX mux. |
| `hazard_detection.v` | `hazard_detection` | 41 | Detects load-use stalls and branch/jump taken. Drives PC stall and pipeline flushes. |
| `csr_file.v` | `csr_file` | 178 | Machine-mode CSR register file. Dual-port (ID read, WB write). Trap FSM interface. mcycle counter. Timer IRQ. |
| `top_riscv.v` | `top_riscv` | 509 | CPU core top. Wires all pipeline stages. Implements trap FSM and PC mux priority. |

### RTL Source — SoC / Peripherals

| File | Module | Lines | Description |
|------|--------|-------|-------------|
| `axi_lite_master.v` | `axi_lite_master` | 147 | CPU→AXI-Lite bridge. 6-state FSM. Drives AW+W simultaneously. Latches read data. |
| `axi_lite_interconnect.v` | `axi_lite_interconnect` | 133 | Combinational 1-master / 3-slave AXI-Lite address decoder. Decodes bits[31:16] of address. |
| `axi_lite_sram.v` | `axi_lite_sram` | 108 | 256-word (1 KB) synchronous SRAM. AXI-Lite slave. Ignores `wstrb` (full-word only). |
| `uart_tx.v` | `uart_tx` | 189 | UART 8N1 TX-only peripheral. AXI-Lite slave. Parameter `CLKS_PER_BIT` sets baud rate. |
| `gpio.v` | `gpio` | 116 | 8-bit GPIO. AXI-Lite slave. Output at offset 0x00, input at offset 0x04. |
| `top_soc.v` | `top_soc` | 160 | SoC shell. Instantiates all modules and connects them with named wire bundles. |

### Test Program

| File | Description |
|------|-------------|
| `instruction.hex` | Hand-assembled RISC-V binary. Byte-per-line hex format, little-endian. 22 instructions (88 bytes). Comments above the hex data document each instruction. |

### Build and Testbench

| File | Description |
|------|-------------|
| `compile_and_run.bat` | Windows batch script. Compiles with `iverilog -gsystem-verilog`, then executes with `vvp`. |
| `testbench/tb_top.sv` | Self-checking SystemVerilog testbench. 19 assertions. VCD dump. 500-cycle simulation. |

### Legacy / Unused Files

| File | Status | Notes |
|------|--------|-------|
| `data_memory.v` | **Superseded** | Original single-cycle data memory. Replaced by `axi_lite_sram.v` when AXI bus was added. |
| `data_path.v` | **Superseded** | Early prototype datapath, not included in the build command. |
| `top_tb.v` | **Superseded** | Old Verilog testbench. Replaced by `testbench/tb_top.sv`. |

### Simulation Outputs

| File | Description |
|------|-------------|
| `processor_sim.vcd` | Value Change Dump waveform from most recent simulation run. Open with GTKWave. Approximately 367 KB for a 500-cycle run. |
| `simv` | Compiled simulation binary (Icarus VVP format). |
| `simv_test` | Alternative binary from an older build (kept for reference). |

### Development Tools

| File/Dir | Description |
|----------|-------------|
| `gen_hex.py` | Python helper for hand-assembling `instruction.hex`. Assists with byte ordering and comment generation. |
| `programs/` | Optional GCC cross-compile workspace. Contains compile scripts for targeting the processor with C programs. |
| `tools/` | Auxiliary scripts for simulation or debugging. |
| `fork` | Small utility script (purpose: process forking for parallel compilation; context-specific). |

### Change History

| Directory | Contents |
|-----------|----------|
| `phase2_changes/` | Logs from Phase 2 (basic pipeline, forwarding, hazards) |
| `phase3_changes/` | Logs from Phase 3 (self-checking testbench, instruction encoding validation) |
| `phase4_changes/` | Logs from Phase 4 (AXI-Lite SoC: UART, GPIO, SRAM) |
| `phase5_changes/` | Logs from Phase 5 (CSR file, Zicsr extension, Trap FSM). Includes `CHANGELOG.md` and `walkthrough.md`. |
