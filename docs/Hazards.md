# Hazard Handling Reference

## Overview

The pipeline implements three categories of hazard resolution:

| Hazard Type | Resolution | Penalty |
|-------------|------------|---------|
| RAW (register–after–write) — EX→EX | Forwarding | 0 cycles |
| RAW (register–after–write) — MEM→EX | Forwarding | 0 cycles |
| RAW (load–use) | Stall + forwarding | 1 cycle |
| Control (branch/jump) | Flush 2 instructions | 2 cycles |
| Control (trap) | Flush all 4 stages | 4+ cycles |
| Structural (AXI latency) | Global pipeline stall | 4 cycles (typical) |

---

## 1. Data Hazards and Forwarding

### Problem

When an instruction in EX needs a register value that has not yet been written back by a preceding instruction, the pipeline would normally stall or read stale data.

### Solution: EX→EX and MEM→EX Forwarding

The `forwarding_unit` module computes two 2-bit forwarding selects (`forward_a` for rs1, `forward_b` for rs2) that control muxes in the EX stage.

**Priority:** EX/MEM forwarding takes priority over MEM/WB forwarding.

```
forward_a encoding:
  2'b00 → use read_data1_EX (from register file, no hazard)
  2'b01 → use alu_result_MEM (forward from EX/MEM register — EX→EX)
  2'b10 → use write_data_WB  (forward from MEM/WB register — MEM→EX)

forward_b: same encoding for rs2
```

**Forwarding conditions (for rs1 / forward_a):**

```verilog
// EX→EX: instruction immediately before needs its result
if (ex_mem_reg_write && (ex_mem_rd != 0) && (ex_mem_rd == id_ex_rs1))
    forward_a = 2'b01;
// MEM→EX: instruction two places before needs its result
else if (mem_wb_reg_write && (mem_wb_rd != 0) && (mem_wb_rd == id_ex_rs1))
    forward_a = 2'b10;
```

**Guard:** `rd != 0` prevents forwarding from instructions writing to x0 (which is always zero).

### Diagram: EX→EX Forwarding

```
Cycle:   1    2    3    4    5
         ──────────────────────
ADD:     IF   ID   EX   MEM  WB
                    └─────┐
SUB:          IF   ID  →EX  MEM  WB
                        ↑
                   forward_a = 2'b01
                   src1 = alu_result_MEM (ADD result)
```

### Diagram: MEM→EX Forwarding

```
Cycle:   1    2    3    4    5    6
         ─────────────────────────────
ADD:     IF   ID   EX   MEM  WB
                              └──────┐
NOP:          IF   ID   EX   MEM   WB
AND:               IF   ID  →EX   MEM  WB
                             ↑
                        forward_a = 2'b10
                        src1 = write_data_WB (ADD result)
```

---

## 2. Load-Use Hazard

### Problem

A `LW` instruction writes its result to a register only after the MEM stage. The instruction immediately following the `LW` — if it reads the loaded register — cannot be forwarded to in EX because the data is not yet available.

```
Cycle:   1    2    3    4    5
LW:      IF   ID   EX   MEM  WB   ← data available at end of cycle 4 (MEM)
ADD:          IF   ID   EX   ← ADD needs data at cycle 3 (start of EX) — TOO EARLY
```

### Solution: One-Cycle Stall

The `hazard_detection` module detects this condition and:
1. Stalls the PC (`pc_stall = 1`) — prevents the PC from advancing
2. Stalls the IF/ID register (`if_id_stall = 1`) — prevents the fetched instruction from advancing
3. Flushes the ID/EX register (`id_ex_flush = 1`) — inserts a NOP bubble into EX

```verilog
if (id_ex_lb && ((id_ex_rd == if_id_rs1) || (id_ex_rd == if_id_rs2))) begin
    pc_stall    = 1;
    if_id_stall = 1;
    id_ex_flush = 1;
end
```

### Timing Diagram

```
Cycle:   1    2    3    4    5    6    7
         ──────────────────────────────────────────
LW:      IF   ID   EX  [MEM MEM MEM MEM] WB
                    ↑ lb=1 detected in EX
ADD:          IF   ID  [STALL] ID   EX   MEM  WB
                        ↑ stall inserted
```

Note: AXI adds additional MEM stall cycles on top of the 1-cycle load-use stall. Forwarding from MEM/WB occurs after the stall resolves.

---

## 3. Branch Hazards

### Problem

Branch outcome (taken/not-taken) and target address are resolved at the **end of the EX stage**. By that time, two instructions that should not have been fetched (at IF and ID stages) are already in the pipeline.

```
Cycle:   1    2    3    4    5
BEQ:     IF   ID   EX ← resolved here
         +1:       IF   ID  [must flush]
         +2:            IF  [must flush]
target:                  IF   ID   EX   ...
```

### Solution: Flush on Branch Taken

When `branch_taken_EX = 1` (or `jump_EX = 1`):
- `if_id_flush = 1` — clears the IF/ID register (replaces the instruction at +1 with a NOP)
- `id_ex_flush = 1` — clears the ID/EX register (replaces the instruction at +2 with a NOP)

The `hazard_detection` module drives both flushes:

```verilog
if (branch_taken || jump_taken) begin
    if_id_flush = 1;
    id_ex_flush = 1;
end
```

**Branch penalty: 2 wasted cycles** (always-flush, no prediction).

### Timing Diagram: Branch Taken

```
Cycle:   1    2    3    4    5    6
         ────────────────────────────────
BEQ:     IF   ID   EX   MEM  WB
                   └─ branch_taken=1, flush IF and ID
         +1:       IF  [flushed→NOP]
         +2:            IF [flushed→NOP]
target:                       IF   ID   EX   ...
```

---

## 4. Trap Flush

### Problem

On an ECALL or timer interrupt (detected in EX), the pipeline must be redirected to `mtvec`. All instructions that entered the pipeline after the trapping instruction are invalid.

### Solution: 4-Stage Flush

```
trap_flush = (timer_irq | ecall_in_EX) & ~mem_stall
```

When `trap_flush` fires:
- IF/ID register is flushed
- ID/EX register is flushed (via `combined_id_ex_flush`)
- EX/MEM register is flushed (trapped instruction itself is squashed)
- MEM/WB register is flushed (any older instruction that happened to be in MEM)
- PC overrides to `mtvec`

> **Note:** The implementation flushes all four pipeline registers simultaneously for one cycle. The trapping instruction at EX is squashed (not written back). The EPC points to `pc_EX` (the address of the trapping instruction or the next instruction for interrupts).

---

## 5. AXI Structural Stall

### Problem

The AXI-Lite master takes multiple clock cycles to complete a memory transaction (read or write). The pipeline must freeze while waiting.

### Solution: Global Stall via `mem_stall`

```
mem_stall = (mem_sw || mem_lb) && (state != DONE)
```

While `mem_stall = 1`:
- PC does not advance (`combined_pc_stall = stall_pc | mem_stall`)
- IF/ID register holds (`combined_if_id_stall = if_id_stall | mem_stall`)
- ID/EX register holds (stall input)
- EX/MEM register holds (stall input)
- MEM/WB register holds (stall input)

The stall is released exactly when the AXI master enters the `DONE` state. The `DONE` state transitions back to `IDLE` in one clock, so `mem_stall` deasserts for one cycle, allowing the pipeline to advance by one stage.

### Stall Timing

```
Cycle:   1    2    3    4    5    6    7    8
         ──────────────────────────────────────
LW:      IF   ID   EX  [──── AXI stall (4 cycles) ────] WB
              +1:  IF  [hold hold hold hold hold] ID  EX ...
```

---

## 6. Forwarding Priority Interaction

When a load-use stall occurs and then the load result is needed one instruction later, MEM→EX forwarding handles the second case with zero additional penalty:

```
Cycle:   1    2    3    4    5    6    7    8    9
LW:      IF   ID   EX  [AXI stall]   MEM  WB
              ADD:  IF   ID  [STALL]  ID   EX←fwd MEM  WB
                              ↑ load-use stall   ↑ MEM→EX forward
```

---

## 7. Hazard Summary Table

```
Instruction pair          Hazard type          Resolution          Penalty
─────────────────────────────────────────────────────────────────────────────
ADD x3, x1, x2           RAW (EX→EX)          Forwarding          0 cycles
SUB x4, x3, x1

ADD x3, x1, x2           RAW (MEM→EX)         Forwarding          0 cycles
NOP
AND x5, x3, x4

LW  x6, 0(x5)            Load-Use RAW          Stall + fwd         1 cycle
ADD x7, x6, x1

BEQ x1, x2, target       Control (branch)      2-way flush         2 cycles
  (branch taken)

ECALL                     Control (trap)        4-way flush         4+ cycles

SW  x3, 0(x5)            Structural (AXI)      Global stall        4 cycles
─────────────────────────────────────────────────────────────────────────────
```
