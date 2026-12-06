# Architecture Reference — RV32I 5-Stage Pipelined RISC-V Processor

## 1. Overall Architecture

The design is split into two hierarchical layers:

| Layer | Module | Responsibility |
|-------|--------|---------------|
| **SoC** | `top_soc` | Integrates CPU core, AXI-Lite bus fabric, and peripheral slaves |
| **CPU Core** | `top_riscv` | Implements the 5-stage pipeline, forwarding, hazard control, CSR datapath, and trap FSM |

---

## 2. High-Level Block Diagram (ASCII)

```
┌─────────────────────────────────────────────────────────────────────────┐
│                            top_soc                                       │
│                                                                          │
│  ┌────────────────────────────────────────────────────────────────────┐  │
│  │                        top_riscv  (CPU Core)                       │  │
│  │                                                                    │  │
│  │  ┌──────┐  ┌──────┐  ┌──────┐  ┌──────┐  ┌──────┐               │  │
│  │  │  IF  │→ │  ID  │→ │  EX  │→ │ MEM  │→ │  WB  │               │  │
│  │  └──────┘  └──────┘  └──────┘  └──────┘  └──────┘               │  │
│  │    │         │  │       │ │       │           │                    │  │
│  │   IFU      CU  RF     ALU Fwd   AXI          RF/CSR              │  │
│  │            IG  CSR    HAZ                                         │  │
│  │                                                                    │  │
│  │  ← ← ← ← ← Forwarding paths ← ← ← ← ← ← ← ←                    │  │
│  │                    Trap FSM (flush + redirect)                     │  │
│  └────────────────────────────┬───────────────────────────────────────┘  │
│                               │  mem_addr / mem_wr_data / mem_sw / lb    │
│                               ▼                                          │
│                     ┌──────────────────┐                                 │
│                     │  axi_lite_master │   (6-state FSM)                 │
│                     └────────┬─────────┘                                 │
│                              │  AXI-Lite bus                             │
│                     ┌────────▼─────────────────────────────────────┐     │
│                     │        axi_lite_interconnect                  │     │
│                     │  addr[31:16] decode → slave select            │     │
│                     └────┬──────────────┬──────────────┬────────────┘     │
│                          │ 0x0000_xxxx  │ 0x0001_xxxx  │ 0x0002_xxxx     │
│                     ┌────▼────┐   ┌────▼────┐   ┌─────▼────┐            │
│                     │  SRAM   │   │  UART   │   │   GPIO   │            │
│                     │  1 KB   │   │  TX 8N1 │   │  8-bit   │            │
│                     └─────────┘   └────┬────┘   └────┬─────┘            │
│                                        │              │                   │
│                                    uart_tx_pin    gpio_out / gpio_in      │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 3. Top-Level Module Descriptions

### `top_soc`
**File:** [`top_soc.v`](../top_soc.v)

The SoC integration shell. It instantiates:
- `top_riscv` (CPU core)
- `axi_lite_master` (CPU-to-AXI bridge)
- `axi_lite_interconnect` (address decode and routing)
- `axi_lite_sram` (data memory slave)
- `uart_tx` (UART transmit-only slave)
- `gpio` (8-bit GPIO slave)

**Ports:**
| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | input | 1 | System clock |
| `reset` | input | 1 | Synchronous active-high reset |
| `uart_tx_pin` | output | 1 | Serial TX line |
| `gpio_out` | output | 8 | GPIO output register |
| `gpio_in` | input | 8 | GPIO input pins |
| `ext_irq` | input | 1 | External interrupt (wired to 0 in testbench) |

### `top_riscv`
**File:** [`top_riscv.v`](../top_riscv.v)

The CPU pipeline core. Connects all pipeline stages and implements the control path, forwarding network, trap FSM, and CSR datapath.

**Ports:**
| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | input | 1 | System clock |
| `reset` | input | 1 | Synchronous active-high reset |
| `mem_addr` | output | 32 | Memory address to AXI master |
| `mem_wr_data` | output | 32 | Write data to AXI master |
| `mem_sw` | output | 1 | Store enable |
| `mem_lb` | output | 1 | Load enable (lb = load-bus) |
| `mem_rd_data` | input | 32 | Read data from AXI master |
| `mem_stall` | input | 1 | AXI backpressure stall |
| `ext_irq` | input | 1 | External interrupt input |

---

## 4. Data Path

### Integer Data Path

```
                          ┌────────────┐
                          │ instr_mem  │◄── PC (from IFU)
                          └────────────┘
                                │ instruction[31:0]
                         ┌──────▼──────┐
                         │  IF/ID Reg  │
                         └──────┬──────┘
              ┌──────────────────┼──────────────────────┐
              │                  │                       │
         ┌────▼────┐       ┌─────▼─────┐          ┌────▼────┐
         │  Ctrl   │       │  Reg File │          │ ImmGen  │
         │  Unit   │       │  (32×32)  │          │         │
         └────┬────┘       └─────┬─────┘          └────┬────┘
              │           rs1,rs2│                      │ imm
         ┌────▼────────────────────────────────────────▼────┐
         │                  ID/EX Register                   │
         └────────────────────────┬──────────────────────────┘
                     ┌────────────┼────────────┐
                     │            │            │
              ┌──────▼──────┐  ┌──▼──┐  (fwd mux)
              │     ALU     │  │     │  EX/MEM.alu_result
              └──────┬──────┘  │     │  MEM/WB.write_data
                     │         └─────┘
              ┌──────▼────────────────┐
              │      EX/MEM Reg       │
              └──────┬────────────────┘
                     │ alu_result → mem_addr
                     │ read_data2 → mem_wr_data
                     │                  ▲
                     │              AXI Master
              ┌──────▼────────────────┐
              │      MEM/WB Reg       │
              └──────┬────────────────┘
                     │
              ┌──────▼──────────────────────────┐
              │  WB mux: mem_data / csr_rdata /  │
              │           alu_result             │
              └──────┬──────────────────────────┘
                     │ write_data_WB → Reg File[rd]
```

### CSR Data Path (Phase 5)

```
ID stage:  csr_addr_ID = instr_ID[31:20]
           csr_rdata_ID ← csr_file (combinational read port)

EX stage:  csr_src_EX   = csr_use_imm ? {27'b0, rs1_EX} : forwarded_rs1
           csr_wdata_EX = WRITE → csr_src_EX
                          SET   → csr_rdata_EX | csr_src_EX
                          CLEAR → csr_rdata_EX & ~csr_src_EX

WB stage:  csr_file write: CSR[csr_addr_WB] ← csr_wdata_WB   (synchronous)
           Reg File write: rd              ← csr_rdata_WB    (old value)
```

---

## 5. Control Path

The `control_unit` module is a pure combinational decoder. It inspects `opcode`, `funct3`, `funct7`, and (for SYSTEM instructions) `csr_addr_field = instruction[31:20]` to produce:

| Signal | Width | Meaning |
|--------|-------|---------|
| `alu_control` | 6 | Selects ALU operation |
| `reg_write` | 1 | Enable register file write |
| `mem_to_reg` | 1 | MEM/WB mux: select memory data |
| `sw` | 1 | Store word enable |
| `lb` | 1 | Load (bus) enable |
| `lui_control` | 1 | EX mux: bypass ALU, use imm directly |
| `jump` | 1 | JAL: rd = PC+4; branch target = PC+imm |
| `beq_control` | 1 | Branch if equal |
| `bneq_control` | 1 | Branch if not equal |
| `blt_control` | 1 | Branch if less than |
| `bgeq_control` | 1 | Branch if greater or equal |
| `csr_en` | 1 | CSR instruction active (Phase 5) |
| `csr_op` | 2 | 01=WRITE, 10=SET, 11=CLEAR (Phase 5) |
| `csr_use_imm` | 1 | Use zimm (rs1 field) instead of rs1 (Phase 5) |
| `mret_en` | 1 | MRET instruction (Phase 5) |
| `ecall_en` | 1 | ECALL instruction (Phase 5) |

All control signals default to zero (NOP) and are driven in a single `always @(*)` block.

---

## 6. Pipeline Register Organization

The design uses four pipeline registers, each implemented in [`pipeline_regs.v`](../pipeline_regs.v).

### IF/ID Register (`if_id_reg`)
| Field | Width | Notes |
|-------|-------|-------|
| `pc_out` | 32 | Program counter of fetched instruction |
| `instr_out` | 32 | Fetched instruction word |

Control: `flush` zeroes both fields (branch taken, trap, MRET). `stall` holds the register.

### ID/EX Register (`id_ex_reg`)
| Field | Width | Notes |
|-------|-------|-------|
| `alu_control_out` | 6 | ALU operation |
| `reg_write_out` | 1 | |
| `mem_to_reg_out` | 1 | |
| `lb_out` | 1 | Load enable |
| `sw_out` | 1 | Store enable |
| `jump_out` | 1 | |
| `lui_control_out` | 1 | |
| `beq/bneq/bgeq/blt_control_out` | 1 each | |
| `csr_en_out` | 1 | Phase 5 |
| `csr_op_out` | 2 | Phase 5 |
| `csr_addr_out` | 12 | Phase 5 |
| `csr_use_imm_out` | 1 | Phase 5 |
| `csr_rdata_out` | 32 | Old CSR value (for rd WB) — Phase 5 |
| `mret_en_out` | 1 | Phase 5 |
| `ecall_en_out` | 1 | Phase 5 |
| `pc_out` | 32 | PC of this instruction |
| `read_data1/2_out` | 32 each | Register file reads |
| `imm_val_out` | 32 | Sign-extended immediate |
| `rs1/rs2/rd_out` | 5 each | Register specifiers |

### EX/MEM Register (`ex_mem_reg`)
| Field | Width | Notes |
|-------|-------|-------|
| `reg_write_out` | 1 | |
| `mem_to_reg_out` | 1 | |
| `lb_out` | 1 | |
| `sw_out` | 1 | |
| `csr_en/op/addr/wdata/rdata_out` | varies | Phase 5 |
| `mret_en_out` | 1 | Phase 5 |
| `alu_result_out` | 32 | Also serves as memory address |
| `read_data2_out` | 32 | Store data |
| `rd_out` | 5 | |

### MEM/WB Register (`mem_wb_reg`)
| Field | Width | Notes |
|-------|-------|-------|
| `reg_write_out` | 1 | |
| `mem_to_reg_out` | 1 | |
| `csr_en/addr/wdata/rdata_out` | varies | Phase 5 |
| `mret_en_out` | 1 | Phase 5 |
| `mem_data_out` | 32 | Data loaded from memory |
| `alu_result_out` | 32 | ALU result (non-load path) |
| `rd_out` | 5 | |

---

## 7. Clock and Reset

- **Clock:** All flip-flops are positive-edge triggered.
- **Reset:** Synchronous, active-high. On `reset = 1`:
  - All pipeline registers are zeroed (NOP bubble).
  - PC is reset to `32'h0000_0000`.
  - Register file is zeroed.
  - All CSR registers are zeroed.
  - AXI master FSM returns to IDLE.

---

## 8. Instruction Flow — Example: `add x3, x1, x2`

```
Cycle 1 — IF:   PC=0x08; instruction_memory outputs 0x002081B3
Cycle 2 — ID:   opcode=0110011, funct3=000, funct7=0000000
                 → alu_control=6'b000001 (ADD), reg_write=1
                 → rs1=x1, rs2=x2, rd=x3
                 → Register file reads: read_data1=5, read_data2=10
Cycle 3 — EX:   ALU: src1=5, src2=10, op=ADD → result=15
                 branch_taken_EX = 0 (no branch)
Cycle 4 — MEM:  lb=0, sw=0 → no memory operation; pass-through
Cycle 5 — WB:   mem_to_reg=0, csr_en=0 → write_data_WB = 15
                 reg_write_WB=1, rd=x3 → reg_mem[3] = 15
```

---

## 9. Memory Organization

### Instruction Memory
- **Size:** 1024 bytes (1 KB)
- **Organization:** Byte-addressable, 8-bit cells; `instruction_code` assembled as `{mem[PC+3], mem[PC+2], mem[PC+1], mem[PC]}` (little-endian)
- **Access:** Combinational (asynchronous read, no wait states)
- **Load:** `$readmemh("instruction.hex", memory)` at simulation start
- **Note:** Not connected to the AXI bus; instruction and data memories are physically separate (Harvard architecture)

### Data Memory (SRAM — AXI slave)
- **Size:** 1024 bytes (256 × 32-bit words)
- **Base Address:** `0x0000_0000`
- **Organization:** Word-addressed, `ram[addr[9:2]]`; `wstrb` is always `4'b1111` (full-word only)
- **Access Latency:** 3–4 AXI clock cycles (see AXI master FSM)

### Peripheral Memory Map

| Address Range | Peripheral | Registers |
|---------------|------------|-----------|
| `0x0000_0000` – `0x0000_03FF` | SRAM | — |
| `0x0001_0000` | UART TX | `+0x00`: TX_DATA (write 8-bit character) |
| `0x0001_0004` | UART TX | `+0x04`: STATUS (read bit[0] = tx_busy) |
| `0x0002_0000` | GPIO | `+0x00`: GPIO_OUT (write 8-bit output) |
| `0x0002_0004` | GPIO | `+0x04`: GPIO_IN  (read 8-bit input) |

> **Note:** The interconnect in the source code uses `addr[31:16] == 16'h0001` for UART and `16'h0002` for GPIO. The test program uses `lui x10, 0x10` (= `0x10000`) and `lui x11, 0x20` (= `0x20000`), which means the actual decoded base addresses are `0x0001_0000` and `0x0002_0000` respectively.

---

## 10. Interface Between Modules

```
instruction_fetch_unit
    .pc ──────────────────────────────► instruction_memory.pc
    .branch_taken ◄─────────────────── top_riscv (take_override)
    .branch_target ◄────────────────── top_riscv (pc_next_override)
    .stall ◄────────────────────────── combined_pc_stall

instruction_memory.instruction_code ─► if_id_reg.instr_in

control_unit ◄─── instruction_ID (opcode, funct3, funct7, instr[31:20])
control_unit ───► id_ex_reg (all control signals)

register_file
    .read_reg_num1/2 ◄──── rs1_ID, rs2_ID (from instruction_ID)
    .write_reg_num ◄─────── rd_WB
    .write_data ◄─────────── write_data_WB (WB mux output)
    .reg_write ◄──────────── reg_write_WB

imm_gen ◄─── instruction_ID
        ───► id_ex_reg.imm_val_in

csr_file
    .csr_raddr ◄──── csr_addr_ID (instr_ID[31:20])  ← ID stage READ
    .csr_rdata ───► csr_rdata_ID → id_ex_reg → ... → mem_wb_reg.csr_rdata_out
    .csr_waddr ◄──── csr_addr_WB                     ← WB stage WRITE
    .csr_wdata ◄──── csr_wdata_WB
    .csr_en    ◄──── csr_en_WB
    .trap_en   ◄──── trap_flush (from trap FSM in top_riscv)
    .mret_en   ◄──── mret_flush
    .mtvec_out ───► trap_pc (PC redirect on trap)
    .mepc_out  ───► mret_pc (PC redirect on MRET)
    .timer_irq ───► trap_pending (contributes to trap_flush)

forwarding_unit ◄── rs1_EX, rs2_EX, rd_MEM, reg_write_MEM, rd_WB, reg_write_WB
               ───► forward_a, forward_b (2-bit mux selects for ALU inputs)

hazard_detection ◄── rs1_ID, rs2_ID, rd_EX, lb_EX, branch_taken_EX
                ───► pc_stall, if_id_stall, if_id_flush, id_ex_flush

alu ◄─── src1 (forwarded rs1), src2 (forwarded rs2), alu_control, imm_val, shamt
    ───► result ─► ex_result_final → ex_mem_reg

axi_lite_master ◄── mem_addr, mem_wr_data, mem_sw, mem_lb
               ───► mem_rd_data, mem_stall
               ↔── AXI-Lite channels ↔ axi_lite_interconnect

axi_lite_interconnect ↔─ 3× slaves (SRAM, UART, GPIO)
```
