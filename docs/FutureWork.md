# Future Work

This document outlines realistic improvements to the processor, organized by effort and impact. Each suggestion identifies what is missing in the current implementation and what would need to change.

> **Status update (Phase 6):** JALR, AUIPC, BLTU/BGEU and sub-word loads/stores (`mem_wstrb`) are now implemented in `top_riscv.v` / `control_unit.v`, so items 1.1-1.4 below are done. Phase 6 also fixed shift/compare/branch bugs in `alu.v` and CSR hazards (see `phase6_changes/CHANGELOG.md`) and made the SoC an FPGA IP core (`riscv_soc_axi.v`). Next FPGA-related items: expose the CPU bus as an `M_AXI` master port, move IMEM to block RAM, and map IMEM into the data space so `.rodata` works.

> **Status update (Phase 7):** these items are done:
> - Interrupts: CLINT (MSI/MTI) and PLIC (MEI), with a precise trap path decided in EX.
> - EBREAK, WFI and illegal-instruction traps.
> - UART RX with FIFOs, GPIO edge IRQs, timer, PWM, SPI and I2C.
> - A parameterised AXI4-Lite crossbar and a 16 KB SRAM.
>
> All of it is verified by `run_soc_tests.bat`; see `phase7_changes/CHANGELOG.md`. Next, from the SoC roadmap:
> - Real code: GCC toolchain, UART bootloader, FreeRTOS port, and Zephyr as a stretch goal.
> - ISA: RV32M, then RV32C, then a custom instruction with benchmarks.
> - Verification: riscv-tests and riscv-arch-test, cocotb, riscv-formal.
> - Numbers: CoreMark/MHz, Fmax and LUT/FF counts measured on the board.
>
> Still open from Phase 7: misaligned-access and bus-error traps, and illegal-CSR traps.

> **Status update (Phase 8):** C programs run. IMEM is 16 KB and also visible on the data bus at `0x0800_0000`, so `.rodata` works (the Phase 6 item above). `sw/` has crt0, a linker script, a small libc with printf, C interrupt handlers, and a UART bootloader with CRC-32. See `phase8_changes/CHANGELOG.md`. Next:
> - FreeRTOS port (needs a context-switch trap entry in assembly, plus `mtime`/`mtimecmp` from the CLINT).
> - RV32M: removes the libgcc multiply/divide calls and is a prerequisite for meaningful CoreMark numbers.
> - IMEM in block RAM (registered fetch) to grow past 16 KB.
> - Make the UART pins external in the block design, so printf and the bootloader reach a PC.

---

## Priority 1 — Complete the Existing ISA (Near-Term)

### 1.1 JALR — Indirect Jump
**What is missing:** The `JALR` opcode (`1100111`) is decoded by `imm_gen` (as I-type) but the `control_unit` does not emit any control signals for it. Programs compiled with GCC use `jalr ra, 0(ra)` for function returns.

**Required changes:**
- Add a `jalr` case to `control_unit.v` (similar to `jump`, but branch target = rs1 + imm, not PC + imm)
- In `top_riscv.v`, compute `branch_target_EX = alu_src1 + imm_val_EX` for JALR
- Add `jalr` to the hazard detection forwarding paths (rs1 of JALR must be forwarded)

**Effort:** Medium (2–3 days). Required to run any GCC-compiled C code.

---

### 1.2 Sub-Word Memory Access (LB, LH, LBU, LHU, SB, SH)
**What is missing:** The AXI master drives `wstrb = 4'b1111` always and reads a full 32-bit word on every load. The control unit accepts the load/store opcode group (`funct3` is decoded for ALU address only), but sub-word sign extension and byte enable are absent.

**Required changes:**
- Pass `funct3` through pipeline registers to the WB stage (for load sign extension)
- In WB: implement a byte/halfword extractor (sign or zero extend based on `funct3`)
- In AXI master: set `wstrb` from the address alignment and `funct3` of the store instruction
- In SRAM: apply `wstrb` as a byte-enable mask

**Effort:** Medium (1 week). Required for correct `char`, `short`, `uint8_t` access in C.

---

### 1.3 AUIPC — Add Upper Immediate to PC
**What is missing:** `AUIPC` opcode (`0010111`) is in `imm_gen` but the control unit does not decode it. Position-independent code requires AUIPC for computing addresses relative to the instruction address.

**Required changes:**
- Add an `auipc` case to `control_unit.v` (set `reg_write=1`, `alu_control` for ADD)
- In `top_riscv.v`, EX stage: when `auipc`, set `alu_src1 = pc_EX` instead of forwarded rs1

**Effort:** Small (1–2 days).

---

### 1.4 BLTU / BGEU — Unsigned Branches
**What is missing:** `funct3 = 110` (BLTU) and `funct3 = 111` (BGEU) are not decoded in the control unit. Only BEQ/BNE/BLT/BGE are implemented.

**Required changes:**
- Add `bltu_control` and `bgeu_control` outputs to `control_unit.v`
- Add corresponding ALU opcodes for unsigned comparisons (already have SLTU, can reuse)
- Wire new controls through the pipeline registers

**Effort:** Small (1 day).

---

## Priority 2 — Performance (Medium-Term)

### 2.1 Static Branch Predictor / Predict-Not-Taken
**Current behaviour:** Always flush 2 instructions on every branch (whether taken or not). This wastes 2 cycles per branch instruction, even for branches that are not taken.

**Suggested improvement:** Predict-not-taken.
- If the branch is not taken: no flush needed (instructions in IF/ID are correct).
- If the branch is taken: flush IF/ID as today.
- Expected improvement: 50% reduction in branch penalties for code with ~50% taken branches.

**Required changes:**
- Modify `hazard_detection.v` to flush only when `branch_taken = 1`, not when branch is in EX (current code already does this — verify that `if_id_flush` only fires when the branch is resolved as taken).
- **Current implementation note:** The current `hazard_detection` flushes on `branch_taken || jump_taken`, meaning it only flushes when taken. This is already predict-not-taken behaviour for branches. JAL always flushes (correct, since JAL is always taken).

**Effort:** Potentially no change needed — verify current behaviour against predict-not-taken definition.

---

### 2.2 Instruction Cache (L1 I-Cache)
**Current behaviour:** Instruction memory is a 1 KB combinational ROM with zero-cycle access. It is not connected to the AXI bus and cannot be extended.

**Suggested improvement:** Replace `instruction_memory` with a small direct-mapped instruction cache (e.g., 4 KB, 4-way set-associative) backed by AXI-connected external flash or SDRAM.

**Required changes:**
- New `icache.v` module: tag + data arrays, hit/miss detection
- On cache miss: fetch line from AXI-connected program memory (new peripheral slave)
- Add cache stall signal to `combined_pc_stall`

**Effort:** Large (2–4 weeks).

---

### 2.3 Data Cache (L1 D-Cache)
**Current behaviour:** Every LW/SW incurs ~4 cycles of AXI latency. This is the dominant CPI contributor (see [Performance.md](Performance.md)).

**Suggested improvement:** Add a write-through or write-back data cache between the CPU pipeline and the AXI master. A 4 KB, 4-way set-associative cache with a ~90% hit rate would reduce effective memory latency from 4 cycles to ~0.4 cycles average.

**Required changes:**
- New `dcache.v` module: tag + data arrays, LRU replacement
- AXI master handles cache-miss refill and write-back only
- Modify `mem_stall` to reflect cache hit/miss status

**Effort:** Large (2–4 weeks).

---

### 2.4 Pipeline Bypass for Memory-Mapped Operations
**Current behaviour:** All LW/SW go through the AXI master regardless of address. Even a load from the SRAM at address 0x00000000 takes 4+ cycles.

**Alternative:** Keep a small tightly-coupled data memory (TCM) accessible in 1 cycle for addresses in a configured range, with the AXI path used only for peripheral addresses. This preserves single-cycle SRAM access while still supporting AXI peripherals.

**Effort:** Medium (1 week).

---

## Priority 3 — Privilege and Security (Medium-Term)

### 3.1 Complete RISC-V Trap Infrastructure
**What is missing:**
- The timer IRQ path is implemented in `csr_file.v` but not end-to-end verified (no test that actually redirects execution to `mtvec`).
- ECALL sets `mcause = 11` (M-mode ECALL) but the cause codes for timer interrupt (0x80000007 = MTIP) need verification against the RISC-V specification.
- EBREAK is treated identically to ECALL.

**Required changes:**
- Add an end-to-end trap test: set `mtimecmp`, wait, verify jump to `mtvec`, verify `mepc` saved correctly
- Implement distinct EBREAK handling (separate cause code)
- Verify `mcause` encoding against [RISC-V Privileged Specification §3.1.16](https://github.com/riscv/riscv-isa-manual)

**Effort:** Small–Medium (3–5 days for test only; longer for spec-correct cause codes).

---

### 3.2 Supervisor Mode (S-mode)
**What is missing:** The current implementation only supports M-mode (Machine mode). No U-mode (User mode) or S-mode (Supervisor mode) exists.

**Required changes:**
- Add `sstatus`, `stvec`, `sepc`, `scause`, `sscratch`, `sip`, `sie` to `csr_file.v`
- Add privilege-level register (2-bit) that transitions on trap/SRET
- Implement memory protection (PMP — Physical Memory Protection) or virtual memory (MMU with page tables — very large effort)

**Effort:** Large (weeks to months). Required to run an operating system.

---

## Priority 4 — ISA Extensions (Long-Term)

### 4.1 RV32M — Multiply and Divide
**What is missing:** No hardware multiplier or divider. `MUL`, `MULH`, `MULHSU`, `MULHU`, `DIV`, `DIVU`, `REM`, `REMU` all use opcode `0110011` with `funct7 = 0000001`.

**Required changes:**
- Add `funct7 = 0000001` case to R-type decode in `control_unit.v`
- Implement a multiplier (2-stage pipelined 32×32→64-bit multiply is typical)
- Implement a divider (iterative or non-restoring; typically 32+ cycle latency, requiring a stall mechanism)
- Extend pipeline registers to carry multiply/divide result

**Effort:** Medium–Large (2–4 weeks for full M extension).

---

### 4.2 RV32A — Atomic Extension
**What is missing:** `LR.W` / `SC.W` / `AMO*` instructions for atomic memory operations (required for multi-threaded code and OS primitives).

**Required changes:**
- Significant AXI master changes (exclusive access / reservation tracking)
- Or: use the existing single-core nature and implement atomics as load+compute+store with interrupt-disabled critical sections

**Effort:** Large. Lower priority for single-hart design.

---

### 4.3 RV32F / RV32D — Floating-Point
**What is missing:** No FPU. Floating-point operations require IEEE 754 execution units.

**Effort:** Very large (months). Typically implemented as a separate functional unit with dedicated pipeline stages.

---

## Priority 5 — SoC Extensions (Long-Term)

### 5.1 UART RX — Bidirectional Serial
**What is missing:** `uart_tx.v` is TX-only. No RX sampler, shift register, or status register exists.

**Required changes:**
- Add UART RX state machine to `uart_tx.v` (or create `uart_rx.v`)
- Add `RX_DATA` register at offset `0x08` and `RX_VALID` status at `0x0C`
- Connect `uart_rx_pin` as a SoC input

**Effort:** Small–Medium (3–5 days).

---

### 5.2 PLIC — Platform-Level Interrupt Controller
**What is missing:** The `ext_irq` input is present but wired to 0 in the testbench. There is no interrupt priority encoder, enable register, or claim/complete register file (PLIC).

**Required changes:**
- Implement a basic PLIC with priority registers and claim/complete semantics
- Map PLIC to an AXI address region
- Connect peripheral interrupt lines (e.g., UART TX-done, GPIO edge detect) to PLIC inputs
- Wire PLIC MEI output to `ext_irq`

**Effort:** Medium (1–2 weeks).

---

### 5.3 Systolic Array Integration
**What is missing:** No matrix-multiply accelerator. A systolic array could be integrated as an AXI-mapped accelerator slave, accepting operand matrices and returning results.

**Required changes:**
- Design or instantiate a systolic array (e.g., 4×4 INT8 MAC array)
- Map as an AXI-Lite slave at a new address region
- Write driver software using existing SW/LW to feed data and read results
- Optional: add CSR-mapped interrupts to signal completion

**Effort:** Large. Requires co-design of hardware and software stack.

---

### 5.4 DMA Controller
**What is missing:** All data transfers are CPU-directed (PIO — Programmed I/O). A DMA controller would allow bulk memory-to-peripheral transfers without CPU involvement.

**Required changes:**
- New AXI-Lite master (the DMA) alongside the existing CPU AXI master — requires arbitration
- Upgrade `axi_lite_interconnect` to a 2-master / N-slave fabric (or add an AXI arbiter)

**Effort:** Large.

---

## Summary

| Improvement | Priority | Effort | Impact |
|-------------|----------|--------|--------|
| JALR | 1 | Medium | Enables GCC-compiled C code |
| Sub-word memory (LB/SB/etc.) | 1 | Medium | Correct `char`/`short` access |
| AUIPC | 1 | Small | Position-independent code |
| BLTU / BGEU | 1 | Small | Correct unsigned comparisons |
| Static branch predictor | 2 | Very small | Verify current behaviour |
| L1 D-Cache | 2 | Large | 10× throughput improvement |
| L1 I-Cache | 2 | Large | Enables external program memory |
| Trap verification test | 3 | Small | Confidence in CSR correctness |
| RV32M (multiply/divide) | 4 | Medium | Required for most real programs |
| UART RX | 5 | Small | Bidirectional serial |
| PLIC | 5 | Medium | Proper interrupt management |
| S-mode + MMU | 3 | Very large | Linux capable |
| RV32F/D | 4 | Very large | Floating-point |
| Systolic array | 5 | Large | ML acceleration |
