# Pipeline Reference — RV32I 5-Stage Pipeline

## Overview

The processor implements a classic 5-stage in-order pipeline:

```
Stage: ┌──────┐   ┌──────┐   ┌──────┐   ┌──────┐   ┌──────┐
       │  IF  │ → │  ID  │ → │  EX  │ → │ MEM  │ → │  WB  │
       └──────┘   └──────┘   └──────┘   └──────┘   └──────┘
       ifu+imem   cu+rf+ig   alu+fwd    axi-master  rf+csr
                  +csr_read  +haz
```

Pipeline registers between stages:

```
IF →[IF/ID]→ ID →[ID/EX]→ EX →[EX/MEM]→ MEM →[MEM/WB]→ WB
```

---

## Stage 1 — Instruction Fetch (IF)

### Modules Involved
- [`instruction_fetch_unit`](../instruction_fetch_unit.v) — Program Counter
- [`instruction_memory`](../INSTRUCTION_MEMORY.v) — 1 KB ROM

### Inputs

| Signal | Source | Description |
|--------|--------|-------------|
| `clk` | Global | Clock |
| `reset` | Global | Synchronous reset → PC = 0 |
| `stall` | Hazard unit \| AXI stall | Hold PC when set |
| `branch_taken` | EX stage / Trap FSM | Redirect PC |
| `branch_target` | EX stage / Trap FSM | New PC value |

### Operations

1. On each rising edge (no stall, no reset, no branch): `PC ← PC + 4`
2. On `branch_taken`: `PC ← branch_target` (overrides PC+4)
3. On `stall`: PC held unchanged
4. `instruction_code` = `{mem[PC+3], mem[PC+2], mem[PC+1], mem[PC]}` — little-endian assembly

### Outputs

| Signal | Destination | Description |
|--------|-------------|-------------|
| `pc_IF` | IF/ID register | Current PC |
| `instruction_IF` | IF/ID register | Fetched instruction |

### Control Signals

| Signal | Effect |
|--------|--------|
| `combined_pc_stall = stall_pc \| mem_stall` | Freezes the PC |
| `take_override` | Mux: use `pc_next_override` instead of PC+4 |
| `pc_next_override` | Priority mux: trap\_pc > mret\_pc > branch\_target |

### Pipeline Register: IF/ID

```
┌─────────────────────────────┐
│ if_id_reg                   │
├─────────────┬───────────────┤
│ pc_out      │ 32-bit PC     │
│ instr_out   │ 32-bit instr  │
└─────────────┴───────────────┘
Flush  → zeroes both fields (inserts NOP bubble)
Stall  → holds both fields unchanged
```

**Flush sources:** `if_id_flush` (branch or load-use) OR `trap_flush` OR `mret_flush`

---

## Stage 2 — Instruction Decode (ID)

### Modules Involved
- [`control_unit`](../control_unit.v) — Combinational opcode decoder
- [`register_file`](../register_file.v) — 32 × 32-bit register bank
- [`imm_gen`](../imm_gen.v) — Immediate sign-extender
- [`csr_file`](../csr_file.v) — CSR combinational read port

### Inputs

| Signal | Source | Description |
|--------|--------|-------------|
| `instruction_ID` | IF/ID register | Full 32-bit instruction |
| `pc_ID` | IF/ID register | PC of this instruction |
| `write_data_WB` | WB stage | Forwarded write-back data (for RF bypass) |
| `reg_write_WB` | MEM/WB register | Write enable |
| `rd_WB` | MEM/WB register | Destination register address |

### Operations

1. **Decode:** `control_unit` inspects `opcode[6:0]`, `funct3[2:0]`, `funct7[6:0]`, and `instr[31:20]` (CSR address) to produce all control signals.
2. **Register read:** `register_file` reads `rs1 = instr[19:15]` and `rs2 = instr[24:20]` combinationally. Internal WB→ID bypass: if the register currently being written matches the read address, `write_data_WB` is returned immediately.
3. **Immediate generation:** `imm_gen` decodes the instruction format and sign-extends the immediate to 32 bits.
4. **CSR read:** `csr_file` combinationally reads the CSR at address `instr[31:20]` (`csr_raddr`) and outputs `csr_rdata_ID`. This is the "old value" that will be written to `rd` in WB for CSR instructions.

### Outputs

All outputs are registered into the **ID/EX pipeline register** at the next clock edge.

| Signal | Width | Description |
|--------|-------|-------------|
| `alu_control_ID` | 6 | ALU operation encoding |
| `reg_write_ID` | 1 | |
| `mem_to_reg_ID` | 1 | |
| `lb_ID` | 1 | Load enable |
| `sw_ID` | 1 | Store enable |
| `jump_ID` | 1 | |
| `lui_control_ID` | 1 | |
| `beq/bneq/blt/bgeq_ID` | 1 each | Branch controls |
| `csr_en_ID` | 1 | CSR active |
| `csr_op_ID` | 2 | WRITE/SET/CLEAR |
| `csr_addr_ID` | 12 | `instr[31:20]` |
| `csr_use_imm_ID` | 1 | Use `rs1` field as 5-bit zimm |
| `csr_rdata_ID` | 32 | Old CSR value |
| `mret_en_ID` | 1 | MRET |
| `ecall_en_ID` | 1 | ECALL |
| `read_data1/2_ID` | 32 | Register file reads |
| `imm_val_ID` | 32 | Sign-extended immediate |
| `rs1/rs2/rd_ID` | 5 | Register specifiers |
| `pc_ID` | 32 | PC pass-through |

### Control Signals

| Signal | Value | Meaning |
|--------|-------|---------|
| `reg_write` | 1 | R-type, I-type, LW, LUI, JAL, CSR |
| `mem_to_reg` | 1 | LW: WB mux selects memory data |
| `lb` | 1 | LW: triggers AXI read transaction |
| `sw` | 1 | SW: triggers AXI write transaction |
| `lui_control` | 1 | EX mux: bypass ALU result, use immediate |
| `jump` | 1 | JAL: rd = PC+4; branch to PC+imm |

### Register File Internal Bypass

The register file implements a combinational WB→ID forward:

```verilog
assign read_data1 = (read_reg_num1 == 5'b0)                    ? 32'b0 :
                    (reg_write && read_reg_num1 == write_reg_num) ? write_data :
                    reg_mem[read_reg_num1];
```

This prevents a read-after-write hazard that would otherwise occur in the ID stage when the WB stage is writing to the same register.

---

## Stage 3 — Execute (EX)

### Modules Involved
- [`alu`](../alu.v) — 32-bit arithmetic/logic unit
- [`forwarding_unit`](../forwarding_unit.v) — Data forwarding mux control
- [`hazard_detection`](../hazard_detection.v) — Load-use and branch hazard detection

### Inputs

All from the **ID/EX pipeline register**, plus forwarding paths from EX/MEM and MEM/WB.

### Operations

1. **Forwarding mux (rs1 / src1):**
   ```
   forward_a == 2'b01 → src1 = alu_result_MEM   (EX→EX forward)
   forward_a == 2'b10 → src1 = write_data_WB     (MEM→EX forward)
   else               → src1 = read_data1_EX      (from register file)
   ```

2. **Forwarding mux (rs2 / src2):**  Same logic for `forward_b`.

3. **CSR write value computation:**
   ```
   csr_src_EX  = csr_use_imm_EX ? {27'b0, rs1_EX} : alu_src1 (forwarded)
   csr_wdata_EX:
     WRITE (01) = csr_src_EX
     SET   (10) = csr_rdata_EX | csr_src_EX
     CLEAR (11) = csr_rdata_EX & ~csr_src_EX
   ```

4. **ALU operation:** see [`docs/InstructionSet.md`](InstructionSet.md) for full encoding table.

5. **Branch / Jump resolution:**
   ```
   branch_taken_EX = beq | bneq | bge | blt | jump_EX
   branch_target_EX = pc_EX + imm_val_EX
   ```
   For JAL: `ex_result_final = pc_EX + 4` (return address stored to rd).
   For LUI: `ex_result_final = imm_val_EX` (ALU bypassed).

6. **Trap detection:**
   ```
   trap_pending = timer_irq | ecall_in_EX
   trap_flush   = trap_pending & ~mem_stall
   ```

### Outputs to EX/MEM Register

| Signal | Width | Description |
|--------|-------|-------------|
| `alu_result_MEM` | 32 | ALU result / effective address |
| `write_data_MEM` | 32 | rs2 forwarded value (store data) |
| `rd_MEM` | 5 | Destination register |
| `reg_write_MEM` | 1 | |
| `mem_to_reg_MEM` | 1 | |
| `lb_MEM / sw_MEM` | 1 | Memory operation enables |
| `csr_en/op/addr/wdata/rdata_MEM` | varies | CSR pass-through |
| `mret_en_MEM` | 1 | |

### Branch Resolution Timing Diagram

```
Cycle:    1     2     3     4     5
Instr A:  IF    ID    EX ←— branch_taken resolved here
Instr B:  IF    ID   (flushed by if_id_flush)
Instr C:        IF   (flushed by id_ex_flush implies NOP bubble in EX)
Target:               IF    ID    EX    ...
```

**Branch penalty: 2 cycles** (instructions in IF and ID are flushed).

---

## Stage 4 — Memory Access (MEM)

### Modules Involved
- [`axi_lite_master`](../axi_lite_master.v) — CPU-to-AXI bridge (external to pipeline)

### Operations

The MEM stage is "transparent" inside the pipeline — it passes `alu_result_MEM` directly to the AXI master as `mem_addr`, and `write_data_MEM` as `mem_wr_data`. The pipeline registers `mem_sw` and `mem_lb` as control signals.

- If `mem_sw = 1`: AXI write transaction initiated (IDLE → WR\_ADDR\_DATA → WR\_RESP → DONE)
- If `mem_lb = 1`: AXI read transaction initiated (IDLE → RD\_ADDR → RD\_DATA → DONE)
- Otherwise: no transaction, `mem_stall = 0`

While a transaction is in progress, `mem_stall = 1`, freezing all pipeline registers except EX/MEM (which does not have an independent stall override). This is a **global pipeline stall**.

### AXI Master State Machine

```
         mem_sw──►WR_ADDR_DATA──►WR_RESP──►DONE──►IDLE
IDLE─◄──                                              │
         mem_lb──►RD_ADDR──────►RD_DATA───►DONE──►IDLE
```

States:
| State | Duration | Action |
|-------|----------|--------|
| `IDLE` (0) | 1 cycle | Detect transaction type |
| `WR_ADDR_DATA` (1) | Until AW+W accepted | Drive `awvalid`, `wvalid`, `awaddr`, `wdata`, `wstrb=4'b1111` |
| `WR_RESP` (2) | Until `bvalid` | Assert `bready`, wait for slave response |
| `RD_ADDR` (3) | Until `arready` | Drive `arvalid`, `araddr` |
| `RD_DATA` (4) | Until `rvalid` | Assert `rready`, latch `rdata` |
| `DONE` (5) | 1 cycle | Release `mem_rd_data`, return to IDLE |

**Minimum latency:** Write = 4 cycles; Read = 4 cycles (with no-wait-state slave).

### Inputs

| Signal | Source | Description |
|--------|--------|-------------|
| `alu_result_MEM` | EX/MEM register | Memory address |
| `write_data_MEM` | EX/MEM register | Data to write |
| `sw_MEM` | EX/MEM register | Store enable |
| `lb_MEM` | EX/MEM register | Load enable |
| `mem_rd_data` | AXI master | Data returned from slave |
| `mem_stall` | AXI master | Backpressure signal |

### Outputs to MEM/WB Register

| Signal | Width | Description |
|--------|-------|-------------|
| `mem_data_out_WB` | 32 | Loaded data (from AXI) |
| `alu_result_WB` | 32 | Pass-through ALU result (for non-load path) |
| `reg_write_WB` | 1 | |
| `mem_to_reg_WB` | 1 | |
| `rd_WB` | 5 | |
| `csr_en/addr/wdata/rdata_WB` | varies | Phase 5 CSR |
| `mret_en_WB` | 1 | Phase 5 |

---

## Stage 5 — Write-Back (WB)

### Modules Involved
- [`register_file`](../register_file.v) — Write port
- [`csr_file`](../csr_file.v) — Write port (Phase 5)

### Operations

1. **WB mux** selects data to write to the integer register file:
   ```
   write_data_WB = mem_to_reg_WB ? mem_data_out_WB :   // Load result
                   csr_en_WB     ? csr_rdata_WB    :   // Old CSR value (Zicsr)
                                   alu_result_WB;       // ALU result (R/I/LUI/JAL)
   ```

2. **Register file write:** `reg_mem[rd_WB] ← write_data_WB` if `reg_write_WB = 1` and `rd_WB ≠ 0`.

3. **CSR file write** (Phase 5): `CSR[csr_waddr_WB] ← csr_wdata_WB` if `csr_en_WB = 1`, subject to priority:
   - `trap_flush` overrides all — saves mepc, mcause, clears MIE
   - `mret_flush` overrides CSR instruction — restores MIE from MPIE
   - `csr_en_WB` performs normal instruction write

4. **MRET detection:** When `mret_en_WB = 1`, `mret_flush` pulses, flushing all pipeline registers and redirecting PC to `mepc`.

### Inputs

| Signal | Source | Description |
|--------|--------|-------------|
| `mem_data_out_WB` | MEM/WB register | Loaded data from memory |
| `alu_result_WB` | MEM/WB register | ALU result |
| `csr_rdata_WB` | MEM/WB register | Old CSR value (for rd) |
| `csr_wdata_WB` | MEM/WB register | New CSR value (to write) |
| `csr_addr_WB` | MEM/WB register | CSR address |
| `csr_en_WB` | MEM/WB register | CSR write enable |
| `mret_en_WB` | MEM/WB register | MRET trigger |
| `reg_write_WB` | MEM/WB register | Integer RF write enable |
| `mem_to_reg_WB` | MEM/WB register | Load path select |
| `rd_WB` | MEM/WB register | Destination register |

---

## Complete Timing Diagram — `lw x6, 0(x5)` followed by `add x7, x6, x1`

```
Cycle:     1    2    3    4    5    6    7    8
           ─────────────────────────────────────────
LW:        IF   ID   EX   MEM  MEM  MEM  MEM  WB
                          ─── AXI stall (4 cycles) ───

ADD:        ·   IF   ID   STALL────────────────── ID   EX   MEM  WB
                     ↑ load-use stall detected      ↑ resumed
                     (id_ex_flush inserts NOP)
```

**Load-use stall:** 1 additional cycle inserted between LW (EX) and the dependent instruction (ID).
**AXI stall:** The memory transaction adds 4 cycles to the effective LW latency; all pipeline stages are frozen during this time.

---

## Trap Handling Flow

```
Normal execution:
Cycle N:    ECALL in EX stage
            → trap_flush = 1 (one pulse)
            → IF/ID, ID/EX, EX/MEM, MEM/WB all flushed (NOPs inserted)
            → PC ← mtvec

Cycle N+1:  First instruction of trap handler at PC = mtvec is fetched
            CSR file has mepc = pc_EX (address of ECALL), mcause = 0xB (ECALL)
            MIE cleared (interrupts disabled during handler)

...handler runs...

MRET:
Cycle M:    MRET in WB stage
            → mret_flush = 1 (one pulse)
            → All pipeline stages flushed
            → PC ← mepc
            → MIE restored from MPIE
```
