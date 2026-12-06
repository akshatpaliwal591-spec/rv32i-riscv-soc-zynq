# Module Reference

> Auto-generated from source code. Every RTL module is documented below.

---

## Table of Contents

| Module | File | Role |
|--------|------|------|
| [`instruction_fetch_unit`](#instruction_fetch_unit) | `instruction_fetch_unit.v` | Program Counter |
| [`instruction_memory`](#instruction_memory) | `INSTRUCTION_MEMORY.v` | 1 KB Instruction ROM |
| [`if_id_reg`](#if_id_reg) | `pipeline_regs.v` | IF/ID Pipeline Register |
| [`control_unit`](#control_unit) | `control_unit.v` | Instruction Decoder |
| [`register_file`](#register_file) | `register_file.v` | 32×32 Integer Register File |
| [`imm_gen`](#imm_gen) | `imm_gen.v` | Immediate Generator |
| [`csr_file`](#csr_file) | `csr_file.v` | M-mode CSR Register File |
| [`id_ex_reg`](#id_ex_reg) | `pipeline_regs.v` | ID/EX Pipeline Register |
| [`alu`](#alu) | `alu.v` | 32-bit ALU |
| [`forwarding_unit`](#forwarding_unit) | `forwarding_unit.v` | Data Forwarding Control |
| [`hazard_detection`](#hazard_detection) | `hazard_detection.v` | Hazard Detection Unit |
| [`ex_mem_reg`](#ex_mem_reg) | `pipeline_regs.v` | EX/MEM Pipeline Register |
| [`mem_wb_reg`](#mem_wb_reg) | `pipeline_regs.v` | MEM/WB Pipeline Register |
| [`axi_lite_master`](#axi_lite_master) | `axi_lite_master.v` | CPU–AXI Bridge |
| [`axi_lite_interconnect`](#axi_lite_interconnect) | `axi_lite_interconnect.v` | AXI-Lite Address Decoder |
| [`axi_lite_sram`](#axi_lite_sram) | `axi_lite_sram.v` | 1 KB SRAM Data Memory |
| [`uart_tx`](#uart_tx) | `uart_tx.v` | UART 8N1 Transmitter |
| [`gpio`](#gpio) | `gpio.v` | 8-bit GPIO Peripheral |
| [`top_riscv`](#top_riscv) | `top_riscv.v` | CPU Core (pipeline interconnect + trap FSM) |
| [`top_soc`](#top_soc) | `top_soc.v` | SoC Integration Shell |

---

## instruction_fetch_unit

**File:** [`instruction_fetch_unit.v`](../instruction_fetch_unit.v)  
**Stage:** IF

### Purpose
Implements the Program Counter (PC) register. Advances sequentially by 4 each clock cycle or redirects to a branch/trap target.

### Inputs

| Port | Width | Description |
|------|-------|-------------|
| `clk` | 1 | System clock (positive-edge triggered) |
| `reset` | 1 | Synchronous reset: PC ← 0 |
| `stall` | 1 | Hold PC unchanged when asserted |
| `branch_taken` | 1 | Load `branch_target` into PC |
| `branch_target` | 32 | New PC value (branch/jump/trap/MRET destination) |

### Outputs

| Port | Width | Description |
|------|-------|-------------|
| `pc` | 32 | Current program counter |

### Internal Logic

```
if (reset)         pc ← 0
else if (branch_taken) pc ← branch_target
else if (!stall)   pc ← pc + 4
// else: hold pc
```

### Timing Considerations
- PC updates on positive clock edge.
- `branch_taken` takes priority over `stall`.
- The `branch_target` mux in `top_riscv` implements the priority: trap > MRET > branch/jump > PC+4.

### Design Decisions
- Reset to `32'h0000_0000`, matching the instruction memory layout.
- Branch resolution in EX stage means `branch_taken` is combinationally derived in the same cycle the branch executes. The 2-cycle flush penalty is inherent.

---

## instruction_memory

**File:** [`INSTRUCTION_MEMORY.v`](../INSTRUCTION_MEMORY.v)  
**Stage:** IF

### Purpose
1 KB byte-addressable instruction ROM. Loaded from `instruction.hex` at simulation start using `$readmemh`.

### Inputs

| Port | Width | Description |
|------|-------|-------------|
| `clk` | 1 | Present in port list but unused (asynchronous read) |
| `pc` | 32 | Byte address of the instruction to fetch |
| `reset` | 1 | Present in port list but unused |

### Outputs

| Port | Width | Description |
|------|-------|-------------|
| `instruction_code` | 32 | Little-endian assembled instruction word |

### Internal Logic
```verilog
assign instruction_code = {memory[pc+3], memory[pc+2], memory[pc+1], memory[pc]};
```
Memory is organized as 1024 × 8-bit bytes. Four consecutive bytes starting at `pc` are assembled into a 32-bit little-endian word.

### Timing Considerations
- Combinational (asynchronous) read: no pipeline wait state for instruction fetch.
- `clk` and `reset` ports exist but are unused — an artifact of the original module template.

### Design Decisions
- **Harvard architecture:** Instruction memory is physically separate from the AXI-connected data SRAM. There is no unified memory bus.
- The 1024-byte limit constrains the maximum program size to 256 instructions (1024 / 4 = 256). The simulation test program currently uses 22 instructions.

---

## if_id_reg

**File:** [`pipeline_regs.v`](../pipeline_regs.v)  
**Stage:** IF → ID boundary

### Purpose
Latches the PC and fetched instruction at the IF/ID boundary.

### Inputs / Outputs

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | in | 1 | Clock |
| `rst` | in | 1 | Synchronous reset |
| `flush` | in | 1 | Zero all outputs (insert NOP) |
| `stall` | in | 1 | Hold all outputs |
| `pc_in / pc_out` | in/out | 32 | PC |
| `instr_in / instr_out` | in/out | 32 | Instruction |

### Internal Logic
Priority: `rst` > `~stall && flush` > `~stall` (normal advance).

### Interaction
- `flush` is OR'd with `trap_flush` and `mret_flush` in `top_riscv`.
- `stall` is OR'd with `mem_stall` (AXI backpressure).

---

## control_unit

**File:** [`control_unit.v`](../control_unit.v)  
**Stage:** ID

### Purpose
Pure combinational decoder. Translates instruction fields into all pipeline control signals.

### Inputs

| Port | Width | Source |
|------|-------|--------|
| `reset` | 1 | Global |
| `opcode` | 7 | `instruction_ID[6:0]` |
| `funct3` | 3 | `instruction_ID[14:12]` |
| `funct7` | 7 | `instruction_ID[31:25]` |
| `csr_addr_field` | 12 | `instruction_ID[31:20]` (for SYSTEM decode) |

### Outputs (all registered into ID/EX)

| Port | Width | Description |
|------|-------|-------------|
| `alu_control` | 6 | ALU operation selector |
| `reg_write` | 1 | Integer register write enable |
| `mem_to_reg` | 1 | WB mux: select memory data |
| `lb` | 1 | Load enable (triggers AXI read) |
| `sw` | 1 | Store enable (triggers AXI write) |
| `lui_control` | 1 | EX mux: bypass ALU, use immediate |
| `jump` | 1 | JAL: rd = PC+4 |
| `beq_control` | 1 | Branch if equal |
| `bneq_control` | 1 | Branch if not equal |
| `bgeq_control` | 1 | Branch if ≥ |
| `blt_control` | 1 | Branch if < |
| `csr_en` | 1 | Zicsr instruction active |
| `csr_op` | 2 | CSR operation (01=WRITE, 10=SET, 11=CLEAR) |
| `csr_use_imm` | 1 | Use `rs1` field as 5-bit zimm |
| `mret_en` | 1 | MRET instruction |
| `ecall_en` | 1 | ECALL instruction |

### Internal Logic
Single `always @(*)` block with defaults all at zero, followed by a `case(opcode)`. See [`docs/InstructionSet.md`](InstructionSet.md) for full decoding table.

### Design Decisions
- All defaults are NOP (zero), so any unrecognised opcode silently executes as a NOP rather than causing a simulation error.
- `reset` input causes all signals to remain at default zeros, but the logic is effectively an `else` branch that is currently empty (reset is already captured by the default case).

---

## register_file

**File:** [`register_file.v`](../register_file.v)  
**Stage:** ID (read) / WB (write)

### Purpose
32 × 32-bit general-purpose integer register file. x0 is hardwired to 0. Includes a combinational WB→ID bypass to avoid a structural read-after-write hazard.

### Inputs

| Port | Width | Description |
|------|-------|-------------|
| `clk` | 1 | |
| `rst` | 1 | Zero all registers |
| `reg_write` | 1 | Write enable |
| `read_reg_num1/2` | 5 | Source register addresses (rs1, rs2) |
| `write_reg_num` | 5 | Destination register address (rd) |
| `write_data` | 32 | Data to write |

### Outputs

| Port | Width | Description |
|------|-------|-------------|
| `read_data1/2` | 32 | Register values for rs1, rs2 |

### Internal Logic
- **Write:** Registered on positive edge. Guard: `write_reg_num != 5'b0`.
- **Read:** Combinational with WB bypass:
  ```
  read_data = (addr == 0) ? 0 :
              (reg_write && addr == write_reg_num) ? write_data :
              reg_mem[addr]
  ```

### Timing Considerations
- Write is synchronous (on clock edge).
- Read is asynchronous (combinational).
- The WB bypass removes the need for an additional pipeline cycle or forwarding path for the RF write-to-read case.

---

## imm_gen

**File:** [`imm_gen.v`](../imm_gen.v)  
**Stage:** ID

### Purpose
Sign-extends the instruction's immediate field to 32 bits. Supports all five RISC-V immediate encoding formats.

### Inputs / Outputs

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `instr` | in | 32 | Full instruction word |
| `imm_val` | out | 32 | Sign-extended immediate |

### Format Decoding

| Opcode | Format | Bits Used | Usage |
|--------|--------|-----------|-------|
| `0010011`, `0000011`, `1100111` | I-type | `instr[31:20]` | ADDI, LOAD, JALR |
| `0100011` | S-type | `instr[31:25] \| instr[11:7]` | STORE |
| `1100011` | B-type | `instr[31,7,30:25,11:8]`, bit[0]=0 | BRANCH |
| `0110111`, `0010111` | U-type | `instr[31:12]`, lower 12 bits = 0 | LUI, AUIPC |
| `1101111` | J-type | `instr[31,19:12,20,30:21]`, bit[0]=0 | JAL |

> **Note:** AUIPC (`0x0010111`) is included in the decoder for `imm_gen` but the control unit does not decode that opcode, so it effectively produces a NOP.

---

## csr_file

**File:** [`csr_file.v`](../csr_file.v)  
**Stage:** ID (read), WB (write)

### Purpose
Implements the Machine-mode CSR register file. Provides atomic read-before-write semantics for Zicsr instructions, handles trap injection (ECALL, timer interrupt) and MRET, and runs a 64-bit free-running cycle counter.

### Ports

**Read port (combinational — ID stage):**
| Port | Width | Description |
|------|-------|-------------|
| `csr_raddr` | 12 | Read address (`instruction_ID[31:20]`) |
| `csr_rdata` | 32 | Old CSR value (forwarded to pipeline for rd WB) |

**Write port (registered — WB stage):**
| Port | Width | Description |
|------|-------|-------------|
| `csr_waddr` | 12 | Write address (`csr_addr_WB`) |
| `csr_wdata` | 32 | New CSR value (computed in EX stage) |
| `csr_en` | 1 | Write enable |

**Trap injection (from top_riscv trap FSM):**
| Port | Width | Description |
|------|-------|-------------|
| `trap_en` | 1 | 1-cycle pulse: save context, disable interrupts |
| `trap_epc` | 32 | PC of trapping instruction |
| `trap_cause` | 32 | Trap cause code (RISC-V format) |

**MRET:**
| Port | Width | Description |
|------|-------|-------------|
| `mret_en` | 1 | 1-cycle pulse: restore MIE, enable MRET |
| `mepc_out` | 32 | Exception return address (direct register output) |

**Interrupt outputs:**
| Port | Width | Description |
|------|-------|-------------|
| `timer_irq` | 1 | Timer interrupt request (combinational) |
| `mstatus_mie` | 1 | Current value of mstatus.MIE |
| `mie_mtie` | 1 | Current value of mie.MTIE |
| `ext_irq` | 1 | External IRQ input (passed through to `mip`; not yet wired to interrupt logic) |
| `mtvec_out` | 32 | Trap vector address (direct register output for trap redirect) |

### Stored Registers

| Register | Width | Reset | Notes |
|----------|-------|-------|-------|
| `mstatus_reg` | 32 | 0 | bit[3]=MIE, bit[7]=MPIE |
| `mie_reg` | 32 | 0 | bit[7]=MTIE |
| `mtvec_reg` | 32 | 0 | Direct-mode trap handler address |
| `mscratch_reg` | 32 | 0 | Scratch for trap handler |
| `mepc_reg` | 32 | 0 | Exception program counter |
| `mcause_reg` | 32 | 0 | bit[31]=interrupt, [30:0]=cause |
| `mtimecmp_reg` | 32 | 0 | Timer compare threshold |
| `mcycle_reg` | 32 | 0 | Cycle counter low word |
| `mcycleh_reg` | 32 | 0 | Cycle counter high word |

### Internal Logic

**Write priority (synchronous):**
```
trap_en  → mepc ← trap_epc; mcause ← trap_cause; mstatus.MPIE←MIE; MIE←0
mret_en  → mstatus.MIE ← MPIE; mstatus.MPIE ← 1
csr_en   → CSR[csr_waddr] ← csr_wdata
```

**Timer IRQ (combinational):**
```
timer_irq = (mcycle_reg >= mtimecmp_reg) && (mtimecmp_reg != 0)
             && mie_reg[7] && mstatus_reg[3]
```

**mcycle counter:** Increments every clock cycle unconditionally (even during stall). Wraps from `0xFFFF_FFFF` to `0x0000_0000` with a carry-out to `mcycleh_reg`.

### Design Decisions
- **Two-port architecture:** `csr_raddr` is driven by the ID stage; `csr_waddr` by the WB stage. This separation is critical — if a single address port were used, a non-CSR instruction in WB would corrupt the ID-stage read by presenting the wrong CSR address.
- **mtimecmp (0x321):** This is a custom non-standard CSR address used as a software-programmable timer threshold. It is not the standard RISC-V CLINT interface.

---

## id_ex_reg

**File:** [`pipeline_regs.v`](../pipeline_regs.v)  
**Stage:** ID → EX boundary

### Purpose
Latches all decoded control signals, register data, immediate, PC, and CSR fields at the ID/EX boundary.

### Key Behaviour
- **Flush:** Zeroes all fields (NOP bubble) — triggered on branch taken, trap, or MRET.
- **Stall:** Holds all fields unchanged — triggered on load-use or AXI stall.

---

## alu

**File:** [`alu.v`](../alu.v)  
**Stage:** EX

### Purpose
Performs all 32-bit arithmetic, logical, shift, and comparison operations required by RV32I.

### Inputs

| Port | Width | Description |
|------|-------|-------------|
| `src1` | 32 | First operand (forwarded rs1) |
| `src2` | 32 | Second operand (forwarded rs2 or branch comparand) |
| `alu_control` | 6 | Operation selector |
| `imm_val_r` | 32 | Immediate value (for I-type operations) |
| `shamt` | 5 | `rs2_EX[4:0]` (used for SLLI immediate amount) |

### Outputs

| Port | Width | Description |
|------|-------|-------------|
| `result` | 32 | Computation result |

### Internal Logic
Single `always @(*)` case statement on `alu_control`. See [`docs/InstructionSet.md`](InstructionSet.md) for the full opcode table.

### Design Decisions
- The ALU uses a 6-bit control code rather than the standard 4-bit ALUOp used in many textbook implementations. This allows all operations to be directly encoded without a secondary decoder.
- Immediate operations take their second operand from `imm_val_r`, not `src2`. This means the forwarding mux on `src2` (for `read_data2`) is not used for I-type ALU instructions.
- **Known bug:** `XORI` (control unit maps it to `6'b001111`) is implemented in the ALU as `src1 << imm_val_r` (left shift), not XOR-immediate. XORI is unexercised in simulation.

---

## forwarding_unit

**File:** [`forwarding_unit.v`](../forwarding_unit.v)  
**Stage:** EX (combinational)

### Purpose
Detects RAW data hazards that can be resolved by forwarding and generates the forwarding mux select signals.

### Inputs

| Port | Width | Description |
|------|-------|-------------|
| `id_ex_rs1` | 5 | rs1 of instruction currently in EX |
| `id_ex_rs2` | 5 | rs2 of instruction currently in EX |
| `ex_mem_rd` | 5 | rd of instruction in MEM |
| `ex_mem_reg_write` | 1 | MEM instruction writes a register |
| `mem_wb_rd` | 5 | rd of instruction in WB |
| `mem_wb_reg_write` | 1 | WB instruction writes a register |

### Outputs

| Port | Width | Encoding |
|------|-------|---------|
| `forward_a` | 2 | `00`=RF, `01`=EX/MEM, `10`=MEM/WB |
| `forward_b` | 2 | Same |

### Internal Logic
Combinational priority mux: EX/MEM forwarding takes priority over MEM/WB when both would match.

---

## hazard_detection

**File:** [`hazard_detection.v`](../hazard_detection.v)  
**Stage:** ID/EX boundary (combinational)

### Purpose
Detects two hazard conditions:
1. **Load-use RAW:** A load instruction in EX followed immediately by a dependent instruction in ID.
2. **Control hazard:** Branch or jump taken (always flush).

### Inputs

| Port | Width | Description |
|------|-------|-------------|
| `if_id_rs1/rs2` | 5 | Source registers of instruction in ID |
| `id_ex_rd` | 5 | Destination register of instruction in EX |
| `id_ex_lb` | 1 | Load enable of instruction in EX |
| `branch_taken` | 1 | Branch resolved as taken |
| `jump_taken` | 1 | JAL instruction (always taken) |

### Outputs

| Port | Description |
|------|-------------|
| `pc_stall` | Hold PC |
| `if_id_stall` | Hold IF/ID register |
| `if_id_flush` | Flush IF/ID register |
| `id_ex_flush` | Flush ID/EX register (insert NOP) |

### Internal Logic
```
Branch taken → if_id_flush=1, id_ex_flush=1
Load-use     → pc_stall=1, if_id_stall=1, id_ex_flush=1
```
These are mutually exclusive in the `else if` chain.

---

## ex_mem_reg

**File:** [`pipeline_regs.v`](../pipeline_regs.v)  
**Stage:** EX → MEM boundary

### Purpose
Latches ALU result, store data, destination register, and all control signals at the EX/MEM boundary. Does **not** have a flush input (EX/MEM is flushed by the global stall preventing advance rather than explicit flush). Phase 5 CSR signals are included.

---

## mem_wb_reg

**File:** [`pipeline_regs.v`](../pipeline_regs.v)  
**Stage:** MEM → WB boundary

### Purpose
Latches memory read data, ALU result, destination register, and all WB control signals at the MEM/WB boundary. Phase 5 CSR signals (wdata, rdata, addr, mret_en) are included for the WB-stage CSR write.

---

## axi_lite_master

**File:** [`axi_lite_master.v`](../axi_lite_master.v)

### Purpose
Translates the CPU's simple load/store signals (`mem_addr`, `mem_sw`, `mem_lb`) into AXI-Lite 4 bus transactions. Acts as the AXI master on the SoC bus.

### Internal State Machine

```
States: IDLE → WR_ADDR_DATA → WR_RESP → DONE → IDLE
        IDLE → RD_ADDR      → RD_DATA  → DONE → IDLE
```

| State | Description |
|-------|-------------|
| IDLE | Waiting for `mem_sw` or `mem_lb` |
| WR_ADDR_DATA | Drive AW + W simultaneously; track independent handshakes |
| WR_RESP | Wait for write response (`bvalid`) |
| RD_ADDR | Drive AR channel |
| RD_DATA | Wait for read data (`rvalid`), latch into `latched_rdata` |
| DONE | Expose read data for one cycle; transition to IDLE |

### Stall Logic
```
mem_stall = (mem_sw || mem_lb) && (state != DONE)
```
The pipeline is frozen globally while a transaction is in progress.

### Design Decisions
- `wstrb = 4'b1111` always — only full 32-bit word writes are supported.
- AW and W channels are driven simultaneously to simplify the master; `aw_done` and `w_done` flags track independent handshake completion.
- The `DONE` state is a single-cycle "data valid" window during which `mem_rd_data` carries valid read data.

---

## axi_lite_interconnect

**File:** [`axi_lite_interconnect.v`](../axi_lite_interconnect.v)

### Purpose
Combinational 1-master / 3-slave AXI-Lite address decoder and signal router.

### Address Map

| bits[31:16] of address | Slave | Peripheral |
|------------------------|-------|-----------|
| `16'h0000` | Slave 0 (`m0`) | SRAM |
| `16'h0001` | Slave 1 (`m1`) | UART TX |
| `16'h0002` | Slave 2 (`m2`) | GPIO |

> **Note:** Bits[15:0] are passed through unchanged; each peripheral interprets its own offset bits.

### Design Decisions
- No arbitration (single master, no starvation issues).
- Write response `bvalid` is OR'd from all slaves; assumes only one slave responds per transaction (enforced by the address decode).
- All slave ports receive the full address (not offset-stripped); peripherals internally use `addr[7:0]` for register offset decoding.

---

## axi_lite_sram

**File:** [`axi_lite_sram.v`](../axi_lite_sram.v)

### Purpose
256-word (1 KB) synchronous SRAM data memory. AXI-Lite slave.

### Internal Storage
```
reg [31:0] ram [0:255]
```
Word-addressed: `ram[addr[9:2]]`.

### Write Logic
Triggered when both AW and W handshakes complete. Write response (`bvalid`) is generated immediately. `wstrb` is accepted in the interface but not used for byte-enables — the full 32-bit word is always written.

### Read Logic
Triggered on AR handshake. Data is returned in the same clock cycle that `arready` is asserted; `rvalid` follows one cycle later.

### Design Decisions
- `wstrb` is ignored — only full-word writes are supported. This is consistent with the AXI master always driving `wstrb = 4'b1111`.

---

## uart_tx

**File:** [`uart_tx.v`](../uart_tx.v)  
**Parameter:** `CLKS_PER_BIT = 5208` (default for 50 MHz / 9600 baud); instantiated with `10` in testbench for speed.

### Purpose
UART 8N1 serial transmitter. AXI-Lite slave with two register offsets:

| Offset | Access | Register | Description |
|--------|--------|----------|-------------|
| `0x00` | Write | TX_DATA | Write an 8-bit character to transmit |
| `0x04` | Read | STATUS | bit[0] = `tx_busy` |

### UART State Machine

```
IDLE → START → DATA (bits 0–7) → STOP → IDLE
```

- **IDLE:** `tx_pin = 1` (line idle high)
- **START:** `tx_pin = 0` for `CLKS_PER_BIT` clocks
- **DATA:** Transmit `tx_shift_reg[bit_idx]` LSB-first for `CLKS_PER_BIT` clocks each
- **STOP:** `tx_pin = 1` for `CLKS_PER_BIT` clocks

### Design Decisions
- Transmit-only; no RX path.
- A write to `TX_DATA` while `tx_busy = 1` is silently dropped.
- `tx_shift_reg` is exposed as a testbench probe for verification (`dut.uart.tx_shift_reg`).

---

## gpio

**File:** [`gpio.v`](../gpio.v)

### Purpose
8-bit GPIO peripheral. AXI-Lite slave. Supports output drive and input sampling.

| Offset | Access | Register | Description |
|--------|--------|----------|-------------|
| `0x00` | Write | GPIO_OUT | Sets `gpio_out[7:0]` |
| `0x00` | Read | GPIO_OUT | Returns current output value |
| `0x04` | Read | GPIO_IN | Returns `gpio_in[7:0]` (external pins) |

### Design Decisions
- `gpio_out` is a registered output, updated on the AXI write handshake.
- `gpio_in` is sampled combinationally at read time (no synchronizer — potential metastability in real hardware, acceptable for simulation).

---

## top_riscv

**File:** [`top_riscv.v`](../top_riscv.v)

### Purpose
CPU core top-level. Instantiates and interconnects all pipeline stages, forwarding/hazard units, CSR file, and trap FSM. Also implements the PC mux priority logic.

### PC Mux Priority
```
pc_next_override = trap_flush  ? mtvec_out_wire   :   // highest priority
                   mret_flush  ? mepc_out_wire    :
                   branch_taken_EX ? branch_target_EX :
                   32'b0           // (stall case; IFU holds PC)
```

### Trap FSM
```
trap_pending = timer_irq | ecall_in_EX
trap_flush   = trap_pending & ~mem_stall   // one-cycle pulse
trap_cause   = timer_irq ? 32'h8000_0007 : 32'h0000_000B
trap_epc     = pc_EX
mret_flush   = mret_en_WB & ~mem_stall
```

All four pipeline registers are flushed when `trap_flush` or `mret_flush` fires, by OR-ing them into the existing flush inputs.

---

## top_soc

**File:** [`top_soc.v`](../top_soc.v)

### Purpose
SoC integration module. Wires together `top_riscv`, `axi_lite_master`, `axi_lite_interconnect`, `axi_lite_sram`, `uart_tx`, and `gpio`.

### Design Decisions
- `uart_tx` is instantiated with `CLKS_PER_BIT = 10` (not the 50 MHz / 9600 baud default). This is appropriate for simulation but would need to be changed for real hardware.
- `ext_irq` is a top-level input that flows through to the CPU; the testbench ties it to `1'b0`.
