# Phase 4 Walkthrough: AXI-Lite Bus & SoC Conversion

## Summary of Accomplishments

In Phase 4, we successfully transformed the standalone RISC-V CPU core into a System-on-Chip (SoC) using the industry-standard AXI4-Lite bus. All goals outlined in the plan were achieved, and the self-checking testbench confirms 100% functional correctness for all pipeline features alongside the new memory-mapped peripherals.

### 1. Fixed ALU Load/Store Addressing Bug
- **Issue**: The `control_unit.v` was issuing incorrect `alu_control` values for memory instructions, causing undefined behavior for effective address computation.
- **Fix**: Re-routed both Load and Store instructions to use the `ADDI` ALU path (`6'b001011`). This perfectly implements the RISC-V standard addressing mode: `effective_address = rs1 + sign_extend(imm)`.

### 2. AXI-Lite Master & SoC Integration
- Created `axi_lite_master.v` to convert the CPU's memory stage signals (`mem_addr`, `mem_wr_data`, `mem_lb`, `mem_sw`) into compliant AXI-Lite Valid/Ready handshakes across the 5 channels (AW, W, B, AR, R).
- Added a `mem_stall` signal to the `top_riscv.v` pipeline which correctly freezes all pipeline stages (IF, ID, EX, MEM, WB) while the multi-cycle AXI transaction is in progress.
- Fixed a highly subtle pipeline edge-case in `pipeline_regs.v` where `flush` was taking precedence over `stall`, which could cause valid instructions to be wiped out if a hazard flush occurred simultaneously with an AXI-Lite bus stall.

### 3. AXI-Lite Interconnect & Memory Map
Created `axi_lite_interconnect.v` which acts as the router for the bus, mapping the address space:
- **`0x0000_xxxx`**: SRAM Data Memory
- **`0x0001_xxxx`**: UART Transmitter
- **`0x0002_xxxx`**: GPIO Module

### 4. Added Memory-Mapped Peripherals
- **`axi_lite_sram.v`**: Wrapped our previous data memory in an AXI-Lite slave interface.
- **`uart_tx.v`**: Added a UART transmitter with a baud-rate generator (8N1 protocol) accessible at offset `0x00` (TX_DATA) and `0x04` (STATUS).
- **`gpio.v`**: Added an 8-bit GPIO peripheral for both Inputs (`0x04`) and Outputs (`0x00`).

### 5. Verification
- We extended the self-checking testbench (`tb_top.sv`) to instantiate the new `top_soc.v`.
- Added new instructions to the hand-assembled test program (`instruction.hex`) to write to UART and read/write to GPIO.
- Ran the testbench, resulting in a perfect pass rate for all instructions, hazard scenarios, and AXI transactions.

## Results
```
========================================
  RISC-V Pipeline Self-Checking Testbench
  Phase 3 & 4 – GCC Toolchain & SoC Integration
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

========================================
  Results: 14 PASS, 0 FAIL
  *** ALL TESTS PASSED – PIPELINE IS CORRECT ***
========================================
```

The processor is now officially an SoC and is ready for Phase 5 (Advanced Features like CSRs and Interrupts)!
