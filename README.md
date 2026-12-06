# RV32I 5-Stage Pipelined RISC-V Processor

[![Simulation](https://img.shields.io/badge/simulation-core%2021%2F21%20%7C%20AXI%20IP%2017%2F17-brightgreen)]()
[![ISA](https://img.shields.io/badge/ISA-RV32I%20%2B%20Zicsr-blue)]()
[![Simulator](https://img.shields.io/badge/simulator-Icarus%20Verilog-lightgrey)]()

A fully functional, self-verified, 5-stage pipelined RISC-V processor implementing the RV32I base integer instruction set and the Zicsr extension, integrated into a memory-mapped SoC with AXI-Lite peripherals.

**Phase 6:** the SoC is packaged-ready as an FPGA IP core (`riscv_soc_axi`) with an AXI4-Lite control port for the Zynq UltraScale+ PS. See [`phase6_changes/CHANGELOG.md`](phase6_changes/CHANGELOG.md) and the step-by-step board guide [`docs/RISCV_IP_Core_Zynq_UltraScalePlus_Guide.pdf`](docs/RISCV_IP_Core_Zynq_UltraScalePlus_Guide.pdf).

---

## Features

| Category | Detail |
|----------|--------|
| **ISA** | RV32I (base) + Zicsr (CSR read/write extension) |
| **Pipeline Depth** | 5 stages: IF → ID → EX → MEM → WB |
| **Hazard Handling** | Full EX→EX and MEM→EX data forwarding; load-use stall (1 cycle); branch flush (2 cycles) |
| **Register File** | 32 × 32-bit general-purpose registers; x0 hardwired to 0; internal WB→ID bypass |
| **CSR Register File** | 11 M-mode CSRs (mstatus, mie, mtvec, mscratch, mepc, mcause, mip, mcycle, mcycleh, mhartid, mtimecmp) |
| **Trap Handling** | ECALL exception; Machine timer interrupt; pipeline-flush trap FSM; MRET return |
| **Memory Bus** | AXI-Lite 4 (32-bit address and data) |
| **Peripherals** | 1 KB SRAM data memory, UART TX (8N1, `UART_CLKS_PER_BIT` parameter), 8-bit GPIO (output + input), TOHOST mailbox; unmapped addresses answered by a DECERR default slave |
| **Instruction Memory** | Separate 4 KB word-wide LUTRAM, preloaded from `instruction.hex` (one 32-bit word per line) and writable at run time over AXI |
| **Verification** | Core testbench 21/21; AXI IP testbench 17/17 running a 12-test self-checking RV32I program (`programs/selftest`) |
| **FPGA IP** | `riscv_soc_axi.v`: AXI4-Lite slave (load/run/status), `done_irq`, single clock `aclk`, active-low `aresetn` |
| **Simulator** | Icarus Verilog (`iverilog` / `vvp`) |

---

## Supported RV32I Instructions

### R-Type (Register–Register)
| Mnemonic | Operation |
|----------|-----------|
| ADD | rd = rs1 + rs2 |
| SUB | rd = rs1 − rs2 |
| SLL | rd = rs1 << rs2[4:0] |
| SLT | rd = (rs1 < rs2) ? 1 : 0 (signed) |
| SLTU | rd = (rs1 < rs2) ? 1 : 0 (unsigned) |
| XOR | rd = rs1 ^ rs2 |
| SRL | rd = rs1 >> rs2[4:0] (logical) |
| SRA | rd = rs1 >>> rs2[4:0] (arithmetic) |
| OR | rd = rs1 \| rs2 |
| AND | rd = rs1 & rs2 |

### I-Type (Immediate ALU)
| Mnemonic | Operation |
|----------|-----------|
| ADDI | rd = rs1 + imm |
| SLLI | rd = rs1 << imm[4:0] |
| SLTI | rd = (rs1 < imm) ? 1 : 0 (signed) |
| SLTIU | rd = (rs1 < imm) ? 1 : 0 (unsigned) |
| XORI | rd = rs1 ^ imm |
| SRLI | rd = rs1 >> imm[4:0] (logical) |
| SRAI | rd = rs1 >>> imm[4:0] (arithmetic) |
| ORI | rd = rs1 \| imm |
| ANDI | rd = rs1 & imm |

### Load / Store
| Mnemonic | Operation |
|----------|-----------|
| LW | rd = mem[rs1 + imm] (32-bit word; address sent via AXI) |
| SW | mem[rs1 + imm] = rs2 (32-bit word; address sent via AXI) |

> **Note:** Only 32-bit word-aligned LW/SW are fully exercised. The opcode decoder accepts the full load/store opcode group (`0000011` / `0100011`), but `funct3` sub-field decoding (LB, LH, LBU, LHU, SB, SH) is not implemented in the AXI master's byte-enable logic (`wstrb` is always `4'b1111`).

### Branch
| Mnemonic | Operation |
|----------|-----------|
| BEQ | if (rs1 == rs2) PC += imm |
| BNE | if (rs1 != rs2) PC += imm |
| BLT | if (rs1 < rs2) PC += imm (signed) |
| BGE | if (rs1 >= rs2) PC += imm (signed) |

### Upper Immediate
| Mnemonic | Operation |
|----------|-----------|
| LUI | rd = imm << 12 |

### Jump
| Mnemonic | Operation |
|----------|-----------|
| JAL | rd = PC + 4; PC = PC + imm |

### Zicsr — CSR Instructions
| Mnemonic | Operation |
|----------|-----------|
| CSRRW | rd = CSR; CSR = rs1 |
| CSRRS | rd = CSR; CSR \|= rs1 |
| CSRRC | rd = CSR; CSR &= ~rs1 |
| CSRRWI | rd = CSR; CSR = zimm (5-bit unsigned) |
| CSRRSI | rd = CSR; CSR \|= zimm |
| CSRRCI | rd = CSR; CSR &= ~zimm |

### Privileged
| Mnemonic | Operation |
|----------|-----------|
| ECALL | Trigger M-mode exception (cause = 11) |
| MRET | Return from trap handler; restore MIE from MPIE; PC = mepc |

---

## Pipeline Stages

```
Cycle →    1     2     3     4     5     6     7
           IF    ID    EX   MEM    WB
                 IF    ID    EX   MEM    WB
                       IF    ID    EX   MEM    WB
```

| Stage | Module(s) | Key Operations |
|-------|-----------|----------------|
| **IF** | `instruction_fetch_unit`, `instruction_memory` | PC advance / branch redirect; fetch 32-bit instruction |
| **ID** | `control_unit`, `register_file`, `imm_gen`, `csr_file` | Decode; register read; immediate generation; CSR read |
| **EX** | `alu`, `forwarding_unit`, `hazard_detection` | ALU execute; branch resolve; CSR write value compute |
| **MEM** | `axi_lite_master` (external) | Memory load/store via AXI-Lite |
| **WB** | `register_file`, `csr_file` | Write result back to register file and/or CSR file |

---

## Directory Structure

```
Proccesor/
├── alu.v                      # 32-bit ALU (all RV32I arithmetic/logic/compare)
├── control_unit.v             # Main decoder: opcode → all control signals
├── csr_file.v                 # M-mode CSR register file (Zicsr + trap support)
├── forwarding_unit.v          # EX/MEM→EX data forwarding logic
├── gpio.v                     # 8-bit GPIO peripheral (AXI-Lite slave)
├── hazard_detection.v         # Load-use stall and branch flush logic
├── imm_gen.v                  # Sign-extending immediate generator (all 5 types)
├── INSTRUCTION_MEMORY.v       # 4 KB loadable instruction memory (Phase 6)
├── mailbox.v                  # TOHOST mailbox slave at 0x0003_0000 (Phase 6)
├── riscv_soc_axi.v            # IP-core top: AXI4-Lite wrapper for Zynq (Phase 6)
├── instruction_fetch_unit.v   # Program counter register with stall/branch control
├── pipeline_regs.v            # All 4 pipeline registers (IF/ID, ID/EX, EX/MEM, MEM/WB)
├── register_file.v            # 32×32 integer register file with WB→ID bypass
├── top_riscv.v                # CPU core top: datapath + control interconnect + trap FSM
├── top_soc.v                  # SoC top: CPU + AXI master + interconnect + peripherals
├── axi_lite_master.v          # CPU→AXI bridge (6-state FSM)
├── axi_lite_interconnect.v    # 1-master / 3-slave AXI-Lite address decoder
├── axi_lite_sram.v            # 1 KB data SRAM (AXI-Lite slave)
├── uart_tx.v                  # UART 8N1 transmitter (AXI-Lite slave, param baud)
├── instruction.hex            # Hand-assembled test program (byte-per-line hex)
├── compile_and_run.bat        # One-click Icarus Verilog compile + simulate script
├── testbench/
│   ├── tb_top.sv              # Core self-checking testbench (21 checks)
│   └── tb_axi_wrapper.sv      # IP testbench: plays the Zynq PS over AXI (17 checks)
├── run_axi_wrapper_tb.bat     # Build + run the IP testbench (Phase 6)
├── fpga/vitis/                # Vitis bare-metal test app for the Cortex-A53 (Phase 6)
├── programs/                  # GCC cross-compile workspace (optional C programs)
├── tools/                     # rvasm.py (mini assembler), hex2header.py, hex_convert.py, bytes2words.py
├── phase2_changes/            # Phase 2 change log
├── phase3_changes/            # Phase 3 change log
├── phase4_changes/            # Phase 4 change log
├── phase5_changes/            # Phase 5 change log + walkthrough
│   ├── CHANGELOG.md
│   └── walkthrough.md
├── docs/                      # Engineering documentation (this folder)
├── processor_sim.vcd          # Last simulation waveform (GTKWave compatible)
└── data_memory.v              # Legacy data memory (superseded by axi_lite_sram.v)
```

---

## Build Instructions

### Prerequisites

- [Icarus Verilog](http://iverilog.icarus.com/) ≥ 11.0 (must be on `PATH`)
- [GTKWave](http://gtkwave.sourceforge.net/) (optional, for waveform viewing)

### Windows (one command)

```bat
cd c:\Users\paliw\Desktop\RiscV\Proccesor
compile_and_run.bat
```

### Manual (cross-platform)

```bash
# Step 1 – Compile
iverilog -gsystem-verilog -s tb_top -o simv \
    testbench/tb_top.sv \
    alu.v control_unit.v pipeline_regs.v forwarding_unit.v \
    hazard_detection.v register_file.v csr_file.v imm_gen.v \
    instruction_fetch_unit.v INSTRUCTION_MEMORY.v \
    axi_lite_master.v axi_lite_interconnect.v axi_lite_sram.v \
    uart_tx.v gpio.v mailbox.v top_riscv.v top_soc.v

# Step 2 – Simulate
vvp simv

# Step 3 – View waveform (optional)
gtkwave processor_sim.vcd
```

### IP-core (AXI wrapper) simulation – Phase 6

```bat
run_axi_wrapper_tb.bat
```

Assembles `programs/selftest/selftest.S`, then loads it over AXI exactly like the
Zynq PS does, runs it, checks PASS / fail detection, and reloads a second program
without re-synthesis.

### FPGA flow (Vivado, Phase 6)

See [`fpga/vivado/README.md`](fpga/vivado/README.md). With Vivado on PATH:

```bat
fpga\vivado\run_all.bat board=zcu104 jobs=8
```

This runs the synthesis check, packages the IP, and builds the Zynq UltraScale+ block design, bitstream and `fpga/build/riscv_zynq_<board>.xsa` for Vitis.

### Writing test programs without GCC

```bat
python tools\rvasm.py my_test.S my_test.hex --listing
python tools\hex2header.py my_test.hex fpga\vitis\program.h
```

---

## Simulation Instructions

The simulation automatically:
1. Asserts reset for 3 clock cycles
2. Loads `instruction.hex` into the instruction memory ROM
3. Runs for 500 clock cycles (≈ 50 MHz equivalent in real time)
4. Checks 21 assertions against the register file, CSR file, peripheral state and the Phase 6 mailbox
5. Prints `PASS` / `FAIL` per test and a summary

---

## Example Output

```
========================================
  RISC-V Pipeline Self-Checking Testbench
  Phase 3, 4 & 5 – Zicsr + SoC Integration
========================================

[INFO] Reset de-asserted. Running program...

--- Register File Check Results ---
  [PASS] x1  = 5          (addi x1,x0,5)    : got 0x00000005
  [PASS] x2  = 10         (addi x2,x0,10)   : got 0x0000000a
  [PASS] x3  = 15         (add  x3,x1,x2)   : got 0x0000000f
  [PASS] x4  = 5          (sub  x4,x2,x1)   : got 0x00000005
  [PASS] x5  = 0          (addi x5,x0,0)    : got 0x00000000
  [PASS] x6  = 15         (lw   x6,0(x5))   : got 0x0000000f
  [PASS] x7  = 20         (add  x7,x6,x1)   : got 0x00000014
  [PASS] x8  = -1         (addi x8,x0,-1)   : got 0xffffffff
  [PASS] x9  = 4          (add  x9,x8,x1)   : got 0x00000004
  [PASS] x10 = 0x10000    (lui  x10,0x10)   : got 0x00010000
  [PASS] x11 = 0x20000    (lui  x11,0x20)   : got 0x00020000
  [PASS] x12 = 0x00A5     (lw   x12,4(x11)) : got 0x000000a5

--- AXI Peripheral State Check Results ---
  [PASS] UART TX_DATA     (sw   x3,0(x10))  : got 0x0000000f
  [PASS] GPIO_OUT pin     (sw   x1,0(x11))  : got 0x00000005

--- CSR File Check Results (Phase 5) ---
  [PASS] x21 = 0         (old mscratch before csrrw): got 0x00000000
  [PASS] x22 = 0         (mhartid, hardwired)        : got 0x00000000
  [PASS] mscratch = 0xAB (csrrw wrote 0xAB)          : got 0x000000ab
  [PASS] mtvec = 0x100000 (csrrw set trap vector)    : got 0x00100000
  [PASS] x24 = 42 (mcycle running)

========================================
  Results: 19 PASS, 0 FAIL
  *** ALL TESTS PASSED – PIPELINE IS CORRECT ***
========================================
```

---

## Future Improvements

See [`docs/FutureWork.md`](docs/FutureWork.md) for a detailed prioritized roadmap. Key items:

- **JALR** — indirect jumps (needed for compiled C function calls)
- **Sub-word memory** — LB, LH, LBU, LHU, SB, SH with AXI `wstrb` byte-enables
- **RV32M** — hardware multiply/divide (MUL, MULH, DIV, REM)
- **Branch predictor** — reduce the 2-cycle branch penalty
- **Instruction cache** — decouple from the ROM; support external program memory
- **UART RX** — complete the UART to bidirectional serial
- **GCC toolchain integration** — compile and run C programs directly on the SoC
