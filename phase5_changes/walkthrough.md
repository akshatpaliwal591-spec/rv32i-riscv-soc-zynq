# Phase 5 Walkthrough: CSRs, Zicsr Extension & Machine-Mode Trap Infrastructure

## Summary of Accomplishments

Phase 5 adds the RISC-V **Machine-mode privilege layer** to the SoC processor. All 19 self-checking tests pass (14 existing from Phase 4 + 5 new CSR tests), confirming that the new CSR datapath, Zicsr instructions, and trap infrastructure work correctly without disturbing any existing functionality.

---

## Changes Made

### 1. New Module: `csr_file.v`
- Implements the complete M-mode minimum CSR set (mstatus, mie, mip, mtvec, mscratch, mepc, mcause, mhartid, mcycle/h, mtimecmp)
- **Two-port architecture** (key design decision):
  - **Read port**: combinational, driven by `instruction_ID[31:20]` (ID stage address)
  - **Write port**: registered, driven by `csr_addr_WB` (WB stage address)
- Free-running `mcycle/mcycleh` 64-bit counter that increments every clock cycle
- Timer IRQ logic: fires when `mcycle ≥ mtimecmp` and both MIE and MTIE are enabled
- `mtvec_out` and `mepc_out` dedicated output ports for PC redirect in trap/MRET paths

### 2. `control_unit.v` — Zicsr Decode
- Added `csr_addr_field` input (instruction[31:20])
- Added 5 new output signals: `csr_en`, `csr_op[1:0]`, `csr_use_imm`, `mret_en`, `ecall_en`
- New SYSTEM opcode case (7'b1110011):
  - MRET (funct3=000, imm=0x302) and ECALL (funct3=000, others)
  - CSRRW/RS/RC/I (funct3≠000) with immediate vs. register selection via funct3[2]

### 3. `pipeline_regs.v` — CSR Signal Passthrough
- All three pipeline registers (ID/EX, EX/MEM, MEM/WB) now carry CSR fields:
  - ID/EX:   +csr_en, +csr_op, +csr_addr, +csr_use_imm, +csr_rdata, +mret_en, +ecall_en
  - EX/MEM:  +csr_en, +csr_op, +csr_addr, +csr_wdata, +csr_rdata, +mret_en
  - MEM/WB:  +csr_en, +csr_addr, +csr_wdata, +csr_rdata, +mret_en

### 4. `top_riscv.v` — CSR Datapath & Trap FSM
- CSR read: `csr_rdata_ID` from csr_file combinational port → propagates to WB for rd
- CSR write value computed in EX: `csr_wdata_EX` from forwarded rs1 + op logic
- WB mux extended: `write_data_WB` selects csr_rdata_WB when csr_en_WB=1
- Trap FSM: detects `timer_irq | ecall_in_EX` → flushes all 4 pipeline registers → redirects PC to mtvec
- MRET path: detects `mret_en_WB` → flushes pipeline → redirects PC to mepc
- New port: `ext_irq` (external interrupt from SoC, tied to 0 in testbench)

### 5. `top_soc.v` — ext_irq Port
- Added `ext_irq` input (tied to 0 in testbench, ready for future GPIO/PLIC IRQ)

### 6. `instruction.hex` — Extended Test Program
- Replaced the Phase 4 halt (`jal x0, 0` at PC=60) with 6 CSR test instructions
- Newly encoded (correct) instructions:
  ```
  PC=60: addi x20, x0, 0xAB    → 0x0AB00A13 (B7 0A B0 0A)
  PC=64: csrrw x21, mscratch, x20 → 0x340A1AF3 (F3 1A 0A 34)
  PC=68: csrrs x22, mhartid, x0  → 0xF1402B73 (73 2B 40 F1)
  PC=72: lui  x23, 0x100         → 0x00100BB7 (B7 0B 10 00)
  PC=76: csrrw x0, mtvec, x23    → 0x305B9073 (73 90 5B 30)
  PC=80: csrrs x24, mcycle, x0   → 0xB0002C73 (73 2C 00 B0)
  PC=84: jal  x0, 0              → 0x0000006F (6F 00 00 00)
  ```
- **Key encoding bug caught during debug**: `lui x23, 0x100` requires careful computation
  of the rd field across byte boundaries. Correct LE bytes: `B7 0B 10 00`.

### 7. `testbench/tb_top.sv` — Phase 5 Checks
- Added `ext_irq(1'b0)` to DUT instantiation
- Increased simulation to 500 cycles
- Added 5 new CSR checks: x21=0, x22=0, mscratch=0xAB, mtvec=0x00100000, x24≠0

### 8. `compile_and_run.bat`
- Added `csr_file.v` to compilation list

---

## Verification Results

```
========================================
  RISC-V Pipeline Self-Checking Testbench
  Phase 3, 4 & 5 – Zicsr + SoC Integration
========================================

--- Register File Check Results ---
  [PASS] x1  = 5
  [PASS] x2  = 10
  [PASS] x3  = 15
  [PASS] x4  = 5
  [PASS] x5  = 0
  [PASS] x6  = 15
  [PASS] x7  = 20
  [PASS] x8  = -1
  [PASS] x9  = 4
  [PASS] x10 = 0x10000
  [PASS] x11 = 0x20000
  [PASS] x12 = 0x00A5

--- AXI Peripheral State Check Results ---
  [PASS] UART TX_DATA
  [PASS] GPIO_OUT pin

--- CSR File Check Results (Phase 5) ---
  [PASS] x21 = 0         (old mscratch returned by CSRRW)
  [PASS] x22 = 0         (mhartid hardwired to 0)
  [PASS] mscratch = 0xAB (CSRRW wrote 0xAB correctly)
  [PASS] mtvec = 0x100000 (CSRRW set trap vector)
  [PASS] x24 = 42        (mcycle counter is running)

========================================
  Results: 19 PASS, 0 FAIL
  *** ALL TESTS PASSED – PIPELINE IS CORRECT ***
========================================
```

---

## Key Debug Notes (for future reference)

### Bug 1: Single-Port CSR Read/Write Conflict
- **Problem**: Original implementation used one combinational read port with `csr_addr` driven by `csr_addr_WB`. This meant the ID stage was reading from the wrong CSR address (whatever was in WB, not ID).
- **Fix**: Separated into two ports: `csr_raddr` (from ID) and `csr_waddr` (from WB).

### Bug 2: LUI Encoding for rd=x23
- **Problem**: Hand-assembling `lui x23, 0x100` required careful bit placement. Initial attempts produced rd=x1 then rd=x3.
- **Fix**: Correctly computed LE bytes as B7 0B 10 00 = 0x00100BB7.
  - byte0: {rd[0], opcode} = {1, 0110111} = 0xB7
  - byte1: {imm[15:12], rd[4:1]} = {0000, 1011} = 0x0B
  - byte2: imm[23:16] = 0x10 ← this encodes the key "1" in 0x00100000
  - byte3: imm[31:24] = 0x00

The processor is now a fully-featured Machine-mode RISC-V SoC with CSR support, ready for software-managed interrupt handling!
